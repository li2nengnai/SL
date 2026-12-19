import fs from 'node:fs';
import path from 'node:path';
import {fileURLToPath,pathToFileURL} from 'node:url';
import {readSmall} from './sl-bridge-service.mjs';
import {assertProtectedWindows,assertOfficialTailscale} from './sl-bridge-win-guard.mjs';
import {approvedSources,createPair,sameSourcePair,validatedConfig,verifiedCurrentPhone} from './sl-bridge-preflight.mjs';
export {createPair};

async function main(){
  if(process.platform!=='win32'||process.argv.length!==5||process.argv[2]!=='--make-public-pair'||
    !path.isAbsolute(process.argv[3]))throw new Error('SL_PAIR_NEEDS_CONFIG_AND_APPROVED_DIGEST');
  const input=path.resolve(process.argv[3]), directory=path.dirname(input), self=fileURLToPath(import.meta.url);
  if(path.dirname(self).toLowerCase()!==directory.toLowerCase())throw new Error('SL_EXPECTED_LOCAL_STAGING');
  const local=n=>path.join(directory,n);
  const docs=[self,local('sl-bridge-preflight.mjs'),local('sl-bridge-private-run.mjs'),local('sl-bridge-service.mjs'),
    local('sl-bridge-win-guard.mjs'),input,local('server-chain.pem')];
  await assertProtectedWindows(docs);
  approvedSources(directory,process.argv[4]);
  const cfg=validatedConfig(readSmall(input,4096));
  await assertOfficialTailscale(cfg.tsExecutable);
  await assertProtectedWindows(docs,cfg.host);
  if(!await verifiedCurrentPhone(cfg))throw new Error('SL_CONFIRMED_IPHONE_MISMATCH');
  const pair=sameSourcePair(cfg,readSmall(local('server-chain.pem'),8192));
  const publicFile=local('SL-pair.json'), receipt=local('SL-pair-receipt.json');
  if(fs.existsSync(publicFile)||fs.existsSync(receipt))throw new Error('SL_EXISTING_PAIR_REQUIRES_OWNER_REVIEW');
  // A partial write is harmless: one missing input makes the runner fail closed.
  fs.writeFileSync(receipt,pair.receipt,{flag:'wx'});
  fs.writeFileSync(publicFile,pair.bytes,{flag:'wx'});
  console.log('仅在这台电脑核对配对码：'+pair.code);
  console.log('仅将 SL-pair.json 送到自己的手机；本机回执和密钥保留在电脑。');
}
if(process.argv[1]&&pathToFileURL(process.argv[1]).href===import.meta.url)
  main().catch(e=>{console.error(/^SL_[A-Z_]+$/.test(e.message)?e.message:'SL_PAIR_NOT_CREATED');process.exitCode=1;});