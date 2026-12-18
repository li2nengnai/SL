import {fileURLToPath} from 'node:url';
import {dirname,join,isAbsolute,resolve} from 'node:path';
import {realpathSync,lstatSync} from 'node:fs';
import {assertProtectedWindows,assertOfficialTailscale} from './sl-bridge-win-guard.mjs';

async function main(){
  if(process.platform!=='win32'||process.argv.length!==5||process.argv[2]!=='--start-private-window'||
     !isAbsolute(process.argv[3]))throw new Error('SL_PRIVATE_WINDOW_NEEDS_CONFIG_AND_APPROVED_DIGEST');
  const file=resolve(process.argv[3]), directory=dirname(file), runner=fileURLToPath(import.meta.url);
  if(realpathSync(file).toLowerCase()!==file.toLowerCase()||lstatSync(directory).isSymbolicLink()||
     dirname(runner).toLowerCase()!==directory.toLowerCase())throw new Error('SL_EXPECTED_LOCAL_STAGING');
  const local=n=>{
    const p=join(directory,n);
    if(realpathSync(p).toLowerCase()!==p.toLowerCase()||!lstatSync(p).isFile())throw new Error('SL_PROTECTED_FILE_MISSING');
    return p;
  };
  const files=[file,runner,local('sl-bridge-service.mjs'),local('sl-bridge-win-guard.mjs'),local('sl-bridge-preflight.mjs'),
    local('sl-bridge-pair.mjs'),local('server-chain.pem'),local('server-key.pem'),local('current-release.json'),
    local('SL-pair.json'),local('SL-pair-receipt.json')];
  await assertProtectedWindows(files);
  const {createBridge,exact,readSmall,publicKey,verifiedBundle}=await import('./sl-bridge-service.mjs');
  const {approvedSources,requireExistingPair,validatedConfig,verifiedCurrentPhone}=await import('./sl-bridge-preflight.mjs');
  approvedSources(directory,process.argv[4]);
  const config=validatedConfig(readSmall(file,4096));
  await assertOfficialTailscale(config.tsExecutable);
  await assertProtectedWindows(files,config.host);
  const cert=readSmall(local('server-chain.pem'),8192);
  requireExistingPair({config,chain:cert,pair:readSmall(local('SL-pair.json'),4096),receipt:readSmall(local('SL-pair-receipt.json'),1024)});
  const peer=()=>verifiedCurrentPhone(config);
  if(!await peer())throw new Error('SL_CONFIRMED_IPHONE_MISMATCH');
  const publicSigner=publicKey(config.signingKey);
  const getRelease=()=>{
    const row=exact(readSmall(local('current-release.json'),4096));
    if(Object.keys(row).join(',')!=='layout,mode,revision,signed')throw new Error('SL_RELEASE_MISMATCH');
    return {rule:{layout:row.layout,mode:row.mode,revision:row.revision},signed:Buffer.from(row.signed,'base64')};
  };
  const prepared=getRelease();
  verifiedBundle(prepared.rule,prepared.signed,publicSigner);
  const service=createBridge({host:config.host,port:config.port,allowed:config.phone,remoteMatches:peer,
    cert,key:readSmall(local('server-key.pem'),4096),getRelease,publicSigner,lifetimeMs:900000});
  process.once('SIGINT',service.close);process.once('SIGTERM',service.close);
  await service.listening();
  service.listener.on('error',service.close);
  console.log('SL private TLS preview ready (15 minutes)');
}
main().catch(e=>{console.error(/^SL_[A-Z_]+$/.test(e.message)?e.message:'SL_PRIVATE_WINDOW_NOT_OPENED');process.exitCode=1;});