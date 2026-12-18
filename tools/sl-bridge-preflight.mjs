import fs from 'node:fs';
import path from 'node:path';
import {createHash,X509Certificate} from 'node:crypto';
import {promisify} from 'node:util';
import {execFile} from 'node:child_process';
import {canonical, exact, publicKey} from './sl-bridge-service.mjs';
import {onTailscaleAdapter} from './sl-bridge-win-guard.mjs';
const exec=promisify(execFile);
const hash=b=>createHash('sha256').update(b).digest('hex');
const expected=['host','nodeID','nodeKey','owner','phone','port','signingKey','tsExecutable'].sort().join(',');
const auditedFiles=['sl-bridge-pair.mjs','sl-bridge-preflight.mjs','sl-bridge-private-run.mjs','sl-bridge-service.mjs','sl-bridge-win-guard.mjs'];

export function isTailnetIP(host) {
  if(typeof host!=='string')return false;
  const segments=host.split('.').map(Number);
  return segments.length===4&&segments.every(n=>Number.isInteger(n)&&n>=0&&n<=255)&&segments.join('.')===host&&
    segments[0]===100&&segments[1]>=64&&segments[1]<=127;
}
export function validatedConfig(data){
  const c=exact(data);
  if(Object.keys(c).sort().join(',')!==expected || !isTailnetIP(c.host) || !isTailnetIP(c.phone) || c.host===c.phone ||
     !Number.isInteger(c.port)||c.port<1024||c.port>65535|| typeof c.tsExecutable!=='string' ||
     !path.win32.isAbsolute(c.tsExecutable)||path.win32.basename(c.tsExecutable).toLowerCase()!=='tailscale.exe' ||
     !/^nodekey:[a-f0-9]{64}$/.test(c.nodeKey) || typeof c.nodeID!=='string' || !/^[a-zA-Z0-9_-]{1,128}$/.test(c.nodeID) ||
     !Number.isSafeInteger(c.owner)||c.owner<1)throw new Error('SL_CONFIG_NOT_VALID');
  publicKey(c.signingKey);
  return c;
}
export function sourceDigest(directory){
  const lines=auditedFiles.map(n=>hash(fs.readFileSync(path.join(directory,n)))+' '+n+'\n');
  return hash(Buffer.from(lines.join('')));
}
export function approvedSources(directory, digest){
  if(!/^[a-f0-9]{64}$/.test(digest)||sourceDigest(directory)!==digest)throw new Error('SL_AUDITED_SOURCE_DIGEST_MISMATCH');
}

export function createPair({host,port,rootDER,leafDER,signingKey}){
  if(!isTailnetIP(host)||!Number.isInteger(port)||port<1024||port>65535)throw new Error('SL_PAIR_IP_OR_PORT_NOT_VALID');
  publicKey(signingKey);
  if(rootDER.length<128||rootDER.length>2500||leafDER.length>2500)throw new Error('SL_CERT_LENGTH_NOT_VALID');
  const ca=new X509Certificate(rootDER), leaf=new X509Certificate(leafDER), now=Date.now();
  if(!ca.ca||leaf.ca||!leaf.checkIssued(ca)||!leaf.verify(ca.publicKey)||leaf.checkIP(host)!==host||
     ![ca,leaf].every(x=>Date.parse(x.validFrom)<now&&Date.parse(x.validTo)>now))throw new Error('SL_CERT_CHAIN_OR_IP_MISMATCH');
  const leafSHA256=hash(leafDER);
  const bytes=canonical({host,leafSHA256,port,rootDER:rootDER.toString('base64'),signingKey,version:1});
  return {bytes,code:hash(bytes).slice(0,12)};
}
export function sameSourcePair(config,chainPEM){
  const text=chainPEM.toString('ascii');
  const certs=text.match(/-----BEGIN CERTIFICATE-----\r?\n[A-Za-z0-9+/=\r\n]+-----END CERTIFICATE-----/g);
  if(certs?.length!==2||text.replace(/\s/g,'')!==certs.join('').replace(/\s/g,''))throw new Error('SL_EXPECTED_EXACT_2_CERT_CHAIN');
  const derived=createPair({host:config.host,port:config.port,signingKey:config.signingKey,
    leafDER:new X509Certificate(certs[0]).raw,rootDER:new X509Certificate(certs[1]).raw});
  const receipt=canonical({deviceBindingSHA256:hash(canonical(config)),pairSHA256:hash(derived.bytes),version:1});
  return {...derived,receipt};
}
export function requireExistingPair({config,chain,pair,receipt}){
  const expected=sameSourcePair(config,chain);
  const old=exact(pair), now=exact(expected.bytes);
  if(old.host!==now.host||old.port!==now.port)throw new Error('SL_PAIR_ADDRESS_OR_PORT_CHANGED');
  if(old.leafSHA256!==now.leafSHA256||old.rootDER!==now.rootDER)throw new Error('SL_PAIR_CERTIFICATE_CHANGED');
  if(old.signingKey!==now.signingKey)throw new Error('SL_PAIR_CONTENT_SIGNER_CHANGED');
  if(!pair.equals(expected.bytes)||!receipt.equals(expected.receipt))throw new Error('SL_PAIR_NODE_BINDING_OR_RECEIPT_CHANGED');
  return expected;
}

export async function verifiedCurrentPhone(c) {
  if(process.platform!=='win32'||!onTailscaleAdapter(c.host))return false;
  const call=(...a)=>exec(c.tsExecutable,a,{timeout:1250,windowsHide:true,encoding:'utf8',maxBuffer:262144,
    env:{SystemRoot:process.env.SystemRoot??'C:\\Windows'}}).then(r=>JSON.parse(r.stdout));
  const [identity,state]=await Promise.all([call('whois','--json',c.phone),call('status','--json')]);
  if(state.BackendState!=='Running'||state.Self?.Online!==true||!(state.Self?.TailscaleIPs??[]).includes(c.host))return false;
  const hits=Object.values(state.Peer??{}).filter(p=>p.TailscaleIPs?.includes(c.phone));
  const n=identity.Node, p=hits[0];
  return hits.length===1 && p.OS==='iOS' && p.InNetworkMap===true && p.Online===true && p.Expired!==true &&
    p.ID===c.nodeID && p.PublicKey===c.nodeKey && p.UserID===c.owner && p.UserID===state.Self.UserID &&
    n?.StableID===c.nodeID && n.Key===c.nodeKey && n.User===c.owner && n.Addresses?.includes(c.phone+'/32') &&
    Date.parse(n.KeyExpiry)>Date.now() && Date.parse(p.KeyExpiry)>Date.now();
}