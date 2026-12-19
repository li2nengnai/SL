import fs from 'node:fs';
import net from 'node:net';
import https from 'node:https';
import { createPublicKey, sign, verify } from 'node:crypto';
const context=Buffer.from('SL-bridge-manifest-v1\0');
const uri='/v1/bridge/update';
export const limit=2048;
const sample=Object.freeze({minutes:15, unresolved:4, dueCards:9});
const keyPrefix=Buffer.from('302a300506032b6570032100','hex');

export function canonical(v){
  const fields=Object.keys(v).sort();
  return Buffer.from(JSON.stringify(Object.fromEntries(fields.map(k=>[k,v[k]]))));
}
export function exact(bytes) {
  const x=JSON.parse(bytes);
  if(!x||Array.isArray(x)||typeof x!=='object'||!canonical(x).equals(bytes))throw new Error('not canonical');
  return x;
}
const b64=x=>{
  if(typeof x!=='string')throw new Error('expected bytes');
  const b=Buffer.from(x,'base64');
  if(b.toString('base64')!==x)throw new Error('noncanonical bytes');
  return b;
};
export function publicKey(raw){
  const b=b64(raw);
  if(b.length!==32)throw new Error('invalid Ed25519 key');
  return createPublicKey({key:Buffer.concat([keyPrefix,b]),type:'spki',format:'der'});
}
export function manifest({revision,layout,mode}) {
  if(!Number.isSafeInteger(revision)||revision<1||!['split','stack'].includes(layout)||!['A','B'].includes(mode))
    throw new Error('unexpected release fields');
  const w=mode==='A'?[4,1]:[2,3];
  const options=[
    {action:'wrong-book', reason:'wrong-needs-practice', minutes:8, score:sample.unresolved*w[0]},
    {action:'flashcards', reason:'cards-due-today', minutes:7, score:sample.dueCards*w[1]},
  ].filter(x=>x.minutes<=sample.minutes);
  const best=options.reduce((a,b)=>a.score>=b.score?a:b);
  return {action:best.action,layout,minBuild:6,reason:best.reason,revision,serviceVersion:mode,version:1};
}
export function seal(flat, signer){
  const p=canonical(manifest(flat));
  const s=sign(null,Buffer.concat([context,p]),signer);
  return canonical({payload:p.toString('base64'),signature:s.toString('base64')});
}
export function verifiedBundle(rule,bytes,publicSigner) {
  if(!Buffer.isBuffer(bytes)||bytes.length<1||bytes.length>limit)throw new Error('size mismatch');
  const x=exact(bytes);
  if(Object.keys(x).join(',')!=='payload,signature')throw new Error('envelope fields');
  const p=b64(x.payload), s=b64(x.signature);
  if(s.length!==64||p.length>512||!verify(null,Buffer.concat([context,p]),publicSigner,s))throw new Error('not signed');
  if(!canonical(manifest(rule)).equals(p))throw new Error('packet mismatches live algorithm or layout');
  return bytes;
}
export function readSmall(file, max){
  if(!fs.lstatSync(file).isFile())throw new Error('not a direct file');
  const fd=fs.openSync(file,'r');
  try{
    const size=fs.fstatSync(fd).size;
    if(size<1||size>max)throw new Error('invalid size');
    const result=Buffer.alloc(max+1);
    const read=fs.readSync(fd,result,0,result.length,0);
    if(read!==size)throw new Error('changed during read');
    return result.subarray(0,read);
  }finally{fs.closeSync(fd);}
}

export function createBridge({host,port,allowed,remoteMatches,cert,key,getRelease,publicSigner,lifetimeMs=900000}){
  const clients=new Set();
  let timer, stopping=false, awaiting=0;
  const web=https.createServer({key,cert,minVersion:'TLSv1.2',handshakeTimeout:3000,
    maxHeaderSize:2048,headersTimeout:2500,requestTimeout:2500,keepAliveTimeout:500},(req,res)=>{
    const done=(code)=>res.writeHead(code,{'Connection':'close','Cache-Control':'no-store'}).end();
    if(req.headers.host!==host+':'+listener.address().port ||
       req.headers.origin!==undefined || req.headers['sec-fetch-site']==='cross-site' ||
       ['forwarded','x-forwarded-for','x-real-ip','cookie','authorization'].some(x=>req.headers[x]!==undefined))return done(403);
    if(req.method!=='GET')return done(405);
    if(req.url!==uri)return done(404);
    if(req.headers['transfer-encoding']!==undefined||req.headers['content-length']!==undefined&&req.headers['content-length']!=='0')return done(400);
    const supply=()=>{
      if(stopping||res.destroyed)return;
      try{
        const {rule, signed}=getRelease();
        const bytes=verifiedBundle(rule,signed,publicSigner);
        res.writeHead(200,{'Content-Type':'application/json','Content-Length':bytes.length,'Connection':'close',
          'Cache-Control':'no-store','X-Content-Type-Options':'nosniff','Cross-Origin-Resource-Policy':'same-origin'}).end(bytes);
      }catch{done(503);}
    };
    Promise.resolve().then(remoteMatches).then(ok=>{if(!ok){req.socket.destroy();return;}supply();},()=>req.socket.destroy());
  });
  web.on('upgrade',(_req,s)=>s.destroy());
  web.on('connect',(_req,s)=>s.destroy());
  web.on('clientError',(_e,s)=>s.destroy());
  web.maxRequestsPerSocket=1;
  const listener=net.createServer({pauseOnConnect:true},socket=>{
    if(stopping||awaiting>=4||clients.size>=8||socket.localAddress!==host || socket.remoteAddress!==allowed){
      socket.destroy(); return;
    }
    clients.add(socket);
    socket.once('close',()=>clients.delete(socket));
    socket.on('error',()=>socket.destroy());
    socket.setTimeout(5000,()=>socket.destroy());
    awaiting++;
    Promise.resolve().then(remoteMatches).then(ok=>{
      if(!ok||stopping||socket.destroyed){socket.destroy();return;}
      web.emit('connection',socket);
      socket.resume();
    },()=>socket.destroy()).finally(()=>awaiting--);
  });
  listener.maxConnections=12;
  function close() {
    if(stopping)return;
    stopping=true;
    clearTimeout(timer);
    for(const socket of clients)socket.destroy();
    if(listener.listening)listener.close();
  }
  return {listener,close,listening:()=>new Promise((resolve,reject)=>{
    listener.once('error',reject);
    listener.listen({host,port,exclusive:true},()=>{
      if(lifetimeMs>0)timer=setTimeout(close,lifetimeMs);
      resolve(listener.address().port);
    });
  })};
}