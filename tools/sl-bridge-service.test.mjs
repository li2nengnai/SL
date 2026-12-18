import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import https from 'node:https';
import tls from 'node:tls';
import os from 'node:os';
import {join} from 'node:path';
import {generateKeyPairSync,createHash} from 'node:crypto';
import {execFile,spawn,spawnSync} from 'node:child_process';
import {promisify} from 'node:util';
import {createPair} from './sl-bridge-pair.mjs';
import {sameSourcePair,requireExistingPair,validatedConfig,approvedSources,sourceDigest} from './sl-bridge-preflight.mjs';
import {fileURLToPath} from 'node:url';
import {canonical, exact, manifest, seal, verifiedBundle, createBridge} from './sl-bridge-service.mjs';

const {privateKey,publicKey}=generateKeyPairSync('ed25519');
const host='127.0.0.1';
function fixture(dir){
  const get=n=>fs.readFileSync(join(dir,n));
  const sha=b=>createHash('sha256').update(b).digest('hex');
  return {get, sha};
}
const rule=(revision,layout,mode)=>({revision,layout,mode});
const sealed=r=>({rule:r,signed:seal(r,privateKey)});
function get(port,fixture,opts={}) {
  return new Promise((done,reject)=>{
    const req=https.request({host,port,agent:false,path:opts.path??'/v1/bridge/update',method:opts.method??'GET',
      localAddress:opts.localAddress,ca:fixture.get(opts.ca??'root.pem'), rejectUnauthorized:true,
      checkServerIdentity:(name,cert)=>tls.checkServerIdentity(name,cert)||
        (fixture.sha(cert.raw)!==(opts.pin??fixture.sha(fixture.get('loopback-leaf.der')))?new Error('pin mismatch'):undefined),
      headers:opts.headers??{},timeout:1500
    },r=>{
      let chunks=[];
      r.on('data',x=>chunks.push(x));
      r.on('end',()=>done({code:r.statusCode,payload:Buffer.concat(chunks),ct:r.headers['content-type']}));
      r.on('error',reject);
    });
    req.on('timeout',()=>req.destroy(new Error('timed out')));
    req.on('error',reject);
    req.end();
  });
}

async function childBackend(dir, port, packet, mode, signer){
  const context={
    module:new URL('./sl-bridge-service.mjs',import.meta.url).href,
    key:join(dir,'loopback-key.pem'),cert:join(dir,'loopback-chain.pem'),
    config:{mode,revision:mode==='A'?10:11,layout:'stack'},signed:packet.toString('base64'),
    signer,port
  };
  const source=`
import fs from 'node:fs';
const c=JSON.parse(process.argv[1]);
const m=await import(c.module);
const s=m.createBridge({host:'127.0.0.1',port:c.port,allowed:'127.0.0.1',remoteMatches:async()=>true,
  cert:fs.readFileSync(c.cert),key:fs.readFileSync(c.key),publicSigner:m.publicKey(c.signer),lifetimeMs:15000,
  getRelease:()=>({rule:c.config,signed:Buffer.from(c.signed,'base64')})});
process.stdin.resume();
process.stdin.on('end',()=>s.close());
console.log(await s.listening());
`;
  const c=spawn(process.execPath,['--input-type=module','-e',source,JSON.stringify(context)],{
    windowsHide:true, stdio:['pipe','pipe','pipe'],
  });
  const exited=new Promise(resolve=>c.once('exit',resolve));
  try{
    const listening=await new Promise((resolve,reject)=>{
      let log='';
      const timer=setTimeout(()=>reject(new Error('child process did not open port')),3000);
      c.once('error',e=>{clearTimeout(timer);reject(e);});
      c.once('exit',()=>{clearTimeout(timer);reject(new Error('child exited before opening'));});
      c.stdout.on('data',chunk=>{
        log+=chunk.toString('utf8');
        const m=log.match(/^([0-9]{1,5})\r?\n/);
        if(m){clearTimeout(timer);resolve(Number(m[1]));}
      });
    });
    return {port:listening,pid:c.pid,close:async()=>{if(c.exitCode===null)c.stdin.end();return await exited;}};
  }catch(e){ c.kill();throw e; }
}
test('Deterministic signed packet rejects byte changes and mismatch with live algorithm',()=>{
  const p=rule(1,'split','A');
  const valid=seal(p,privateKey);
  assert.equal(verifiedBundle(p,valid,publicKey),valid);
  assert.throws(()=>verifiedBundle(rule(1,'split','B'),valid,publicKey));
  const o=exact(valid); const d=Buffer.from(o.signature,'base64');d[0]^=0x80;o.signature=d.toString('base64');
  assert.throws(()=>verifiedBundle(p,canonical(o),publicKey));
  assert.throws(()=>verifiedBundle(p,Buffer.concat([valid,Buffer.from('\n')]),publicKey));
});
test('Private HTTPS on loopback: layout alone, A to B to A, offline preservation, both, failures',async()=>{
  const dir=fs.mkdtempSync(join(fs.realpathSync(os.tmpdir()),'sl-bridge-private-test-'));
  const python=process.env.SL_BRIDGE_PYTHON??'python';
  const helper=fileURLToPath(new URL('./sl-bridge-test-ca.py',import.meta.url));
  const makeOpenSSL=process.env.SL_BRIDGE_TEST_OPENSSL;
  const made=makeOpenSSL
    ? spawnSync('/bin/bash',[fileURLToPath(new URL('./sl-bridge-test-openssl.sh',import.meta.url)),makeOpenSSL,dir],{encoding:'utf8'})
    : spawnSync(python,['-I',helper,dir],{windowsHide:true,encoding:'utf8'});
  let service, wrong, allowed=true;
  try{
    assert.equal(made.status,0,(made.error?.message??'')+made.stderr);
    const f=fixture(dir);
    const signingKey=publicKey.export({format:'der',type:'spki'}).subarray(-32).toString('base64');
    const rootDER=f.get('root.der'), leafDER=f.get('synthetic-tailnet-leaf.der');
    const paired=createPair({host:'100.64.0.5',port:18754,rootDER,leafDER,signingKey});
    assert.equal(paired.code,f.sha(paired.bytes).slice(0,12));
    assert.equal(exact(paired.bytes).leafSHA256,f.sha(leafDER));
    assert.equal(exact(paired.bytes).rootDER,rootDER.toString('base64'));
    assert.throws(()=>createPair({host:'100.64.0.6',port:18754,rootDER,leafDER,signingKey}));
    const bound=validatedConfig(canonical({host:'100.64.0.5',phone:'100.64.0.6',port:23119,
      owner:1,nodeID:'test-iphone',nodeKey:'nodekey:'+'a'.repeat(64),tsExecutable:'E:\\Fixture\\tailscale.exe',signingKey}));
    const chain=f.get('synthetic-tailnet-chain.pem');
    const staged=sameSourcePair(bound,chain);
    const read={config:bound,chain,pair:staged.bytes,receipt:staged.receipt};
    assert.equal(exact(staged.bytes).port,23119); // Not the old default or a second independently supplied port.
    assert.throws(()=>requireExistingPair({...read,config:{...bound,port:23120}}),/ADDRESS_OR_PORT/);
    assert.throws(()=>requireExistingPair({...read,chain:f.get('renewed-tailnet-chain.pem')}),/CERTIFICATE_CHANGED/);
    const other=generateKeyPairSync('ed25519').publicKey.export({format:'der',type:'spki'}).subarray(-32).toString('base64');
    assert.throws(()=>requireExistingPair({...read,config:{...bound,signingKey:other}}),/CONTENT_SIGNER/);
    assert.throws(()=>requireExistingPair({...read,config:{...bound,nodeID:'not-same-node'}}),/NODE_BINDING/);
    assert.throws(()=>requireExistingPair({...read,config:{...bound,phone:'100.64.0.9'}}),/NODE_BINDING/);
    assert.throws(()=>requireExistingPair({...read,receipt:Buffer.from('{"version":1}')}),/NODE_BINDING/);
    assert.equal(requireExistingPair(read).code,staged.code);
    const codeFolder=fileURLToPath(new URL('.',import.meta.url));
    assert.throws(()=>approvedSources(codeFolder,'0'.repeat(64)),/AUDITED_SOURCE/);
    approvedSources(codeFolder,sourceDigest(codeFolder));
    let active=sealed(rule(1,'split','A'));
    function server(port,certificate='loopback'){
      return createBridge({host,port,allowed:host,remoteMatches:async()=>allowed,cert:f.get(certificate+'-chain.pem'),
        key:f.get(certificate+'-key.pem'),getRelease:()=>active,publicSigner:publicKey,lifetimeMs:15000});
    }
    const cache=join(dir,'client-cache.json'), temp=cache+'.next';
    function adopt(received) {
      assert.equal(received.code,200); assert.equal(received.ct,'application/json');
      const envelope=exact(received.payload), body=exact(Buffer.from(envelope.payload,'base64'));
      const validated=verifiedBundle(rule(body.revision,body.layout,body.serviceVersion),received.payload,publicKey);
      const previous=fs.existsSync(cache)?fs.readFileSync(cache):null;
      if(previous){
        const prior=exact(Buffer.from(exact(previous).payload,'base64'));
        if(body.revision<prior.revision||(body.revision===prior.revision&&!validated.equals(previous)))throw new Error('replay/conflict');
        if(validated.equals(previous))return body;
      }
      fs.writeFileSync(temp,validated,{flag:'wx'});fs.renameSync(temp,cache);
      return body;
    }
    service=server(0);
    const port=await service.listening();
    const step=async()=>adopt(await get(port,f));
    const a1=await step();
    if(process.env.SL_BRIDGE_APPLE_HARNESS){
      assert.equal(process.platform,'darwin');
      const neutralPair={host,version:1,port,signingKey,rootDER:rootDER.toString('base64'),leafSHA256:f.sha(f.get('loopback-leaf.der'))};
      const pairFile=join(dir,'mac-pair.json');
      fs.writeFileSync(pairFile,canonical(neutralPair),{flag:'wx'});
      const run=promisify(execFile);
      const answer=await run(process.env.SL_BRIDGE_APPLE_HARNESS,['--mac-tls-loopback',pairFile],{timeout:10000,cwd:dir});
      assert.equal(answer.stdout.trim(),'SL_BRIDGE_NATIVE_MAC_TLS_PASS');
      fs.writeFileSync(pairFile,canonical({...neutralPair,leafSHA256:'0'.repeat(64)}));
      await assert.rejects(()=>run(process.env.SL_BRIDGE_APPLE_HARNESS,['--mac-tls-loopback',pairFile],{timeout:10000,cwd:dir}));
    }
    active=sealed(rule(2,'stack','A'));
    const layout2=await step();
    assert.equal(a1.action,layout2.action); assert.equal(a1.serviceVersion,layout2.serviceVersion);
    assert.notEqual(a1.layout,layout2.layout);
    active=sealed(rule(3,'stack','B'));
    const b3=await step();
    assert.equal(layout2.layout,b3.layout); assert.notEqual(layout2.action,b3.action);
    assert.equal(layout2.minBuild,b3.minBuild);
    const saved=fs.readFileSync(cache);
    await assert.rejects(()=>get(port,f,{ca:'untrusted-root.pem'}));
    await assert.rejects(()=>get(port,f,{pin:'0'.repeat(64)}));
    await assert.rejects(()=>get(port,f,{localAddress:'127.0.0.2',headers:{'x-forwarded-for':host}}));
    assert.equal((await get(port,f,{headers:{Forwarded:'for='+host}})).code,403);
    assert.equal((await get(port,f,{path:'/wrong'})).code,404);
    assert.equal((await get(port,f,{method:'POST'})).code,405);
    allowed=false; await assert.rejects(()=>get(port,f)); allowed=true;
    wrong=server(0,'incorrect-san');
    const wrongPort=await wrong.listening();
    await assert.rejects(()=>get(wrongPort,f,{pin:f.sha(f.get('incorrect-san-leaf.der'))}),{code:'ERR_TLS_CERT_ALTNAME_INVALID'});
    wrong.close();
    const malicious=canonical({...exact(active.signed),signature:Buffer.alloc(64).toString('base64')});
    active={rule:rule(4,'split','A'),signed:malicious};
    assert.equal((await get(port,f)).code,503);
    assert.deepEqual(fs.readFileSync(cache),saved);
    service.close();
    await assert.rejects(()=>get(port,f));
    assert.deepEqual(fs.readFileSync(cache),saved);
    active=sealed(rule(4,'stack','A'));
    service=server(port);
    assert.equal(await service.listening(),port);
    const back=await step();
    assert.equal(back.layout,b3.layout);
    assert.equal(back.action,a1.action);
    active=sealed(rule(5,'split','B'));
    const both=await step();
    assert.notEqual(both.layout,back.layout); assert.notEqual(both.action,back.action);
    const good=fs.readFileSync(cache);
    active=sealed(rule(5,'stack','B'));
    await assert.rejects(step,/replay\/conflict/);
    active=sealed(rule(4,'stack','A'));
    await assert.rejects(step,/replay\/conflict/);
    assert.deepEqual(fs.readFileSync(cache),good);
    service.close();
    let firstChild, secondChild;
    try{
      firstChild=await childBackend(dir,port,seal(rule(10,'stack','A'),privateKey),'A',signingKey);
      const beforeRestart=await step();
      assert.equal(firstChild.port,port);
      assert.equal(await firstChild.close(),0);
      await assert.rejects(()=>get(port,f));
      secondChild=await childBackend(dir,port,seal(rule(11,'stack','B'),privateKey),'B',signingKey);
      const afterRestart=await step();
      assert.equal(secondChild.port,port);
      assert.notEqual(firstChild.pid,secondChild.pid);
      assert.equal(beforeRestart.layout,afterRestart.layout);
      assert.notEqual(beforeRestart.action,afterRestart.action);
      assert.equal(await secondChild.close(),0);
    }finally{
      await firstChild?.close(); await secondChild?.close();
    }
  }finally{
    service?.close();wrong?.close();
    // Only these test-generated files; do not recurse or follow any links.
    if(!fs.lstatSync(dir).isDirectory()||fs.realpathSync(dir)!==dir)throw new Error('test cleanup path changed');
    for(const leaf of fs.readdirSync(dir)){
      const scoped=join(dir,leaf);
      if(!fs.lstatSync(scoped).isFile())throw new Error('unexpected test file');
      fs.unlinkSync(scoped);
    }
    fs.rmdirSync(dir);
  }
});