import {spawn} from 'node:child_process';
import {createHash} from 'node:crypto';
import {mkdirSync, mkdtempSync, readFileSync, writeFileSync} from 'node:fs';
import {dirname, join, resolve} from 'node:path';
import {fileURLToPath, pathToFileURL} from 'node:url';
import assert from 'node:assert/strict';
const here=dirname(fileURLToPath(import.meta.url));
const out=resolve(here,'../../build/experience-preview-qa');
mkdirSync(out,{recursive:true});
const profile=mkdtempSync(join(out,'chrome-'));
const binary=process.env.SL_CHROME||'C:/Program Files/Google/Chrome/Application/chrome.exe';
const browser=spawn(binary,['--headless=new','--remote-debugging-pipe','--no-first-run',
  '--disable-background-networking','--disable-component-update','--disable-default-apps',
  '--disable-sync','--no-proxy-server','--window-size=1278,1100','--user-data-dir='+profile,'about:blank'],
  {stdio:['ignore','ignore','pipe','pipe','pipe'],windowsHide:true});
const events=[],pending=new Map();
let msg='',next=0;
let launchError='';
browser.stderr.on('data',b=>{if(launchError.length<1500)launchError+=b.toString();});
browser.on('error',e=>{launchError=String(e);for(const v of pending.values())v.reject(e);});
browser.stdio[3].on('error',()=>{});
browser.stdio[4].setEncoding('utf-8');
browser.stdio[4].on('data',data=>{
  msg+=data;const lines=msg.split('\0');msg=lines.pop();
  for(const line of lines){
    if(!line)continue;
    const reply=JSON.parse(line);
    if(reply.id){const entry=pending.get(reply.id);if(entry){pending.delete(reply.id);clearTimeout(entry.timer);
      if(reply.error)entry.reject(Error(JSON.stringify(reply.error)));else entry.resolve(reply.result);}}
    else events.push(reply);
  }
});
function send(method,params={},sessionId){
  const id=++next;
  return new Promise((resolve,reject)=>{
    const timer=setTimeout(()=>{pending.delete(id);reject(Error(method+' timed out '+launchError));},10000);
    pending.set(id,{resolve,reject,timer});
    browser.stdio[3].write(JSON.stringify({id,method,params,...(sessionId?{sessionId}:{})})+'\0');
  });
}
const delay=ms=>new Promise(res=>setTimeout(res,ms));
let sid;
const cd=(...args)=>send(args[0],args[1]||{},sid);
async function js(expression){
  const result=await cd('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
  assert(!result.exceptionDetails,JSON.stringify(result.exceptionDetails));
  return result.result.value;
}
async function until(f){
  for(let i=0;i<80;i++){if(await f())return;await delay(100);}
  throw Error('UI state not reached');
}
const results=[];
function checked(name,details={}){results.push({name,...details});console.log('PASS '+name);}
async function click(id){
  const p=await js("(()=>{const n=document.getElementById("+JSON.stringify(id)+");n.scrollIntoView({block:'center'});const r=n.getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()");
  await cd('Input.dispatchMouseEvent',{type:'mousePressed',x:p[0],y:p[1],button:'left',clickCount:1});
  await cd('Input.dispatchMouseEvent',{type:'mouseReleased',x:p[0],y:p[1],button:'left',clickCount:1});
}
async function key(value,code,vk){
  for(const type of ['keyDown','keyUp'])await cd('Input.dispatchKeyEvent',
    {type,key:value,code,windowsVirtualKeyCode:vk,nativeVirtualKeyCode:vk});
}
function select(id,value){return js("(()=>{const n=document.getElementById("+JSON.stringify(id)+");n.value="+JSON.stringify(value)+";n.dispatchEvent(new Event('change',{bubbles:true}));})()")}
const order=()=>js("[...document.querySelectorAll('#regions > section')].map(n=>n.dataset.part).join(',')");
async function shot(name){
  await delay(320);
  const {data}=await cd('Page.captureScreenshot',{format:'png',captureBeyondViewport:false});
  const buf=Buffer.from(data,'base64');
  writeFileSync(join(out,name+'.png'),buf);
  return createHash('sha256').update(buf).digest('hex');
}
const url=pathToFileURL(join(here,'index.html')).href;
try{
  const target=await send('Target.createTarget',{url:'about:blank'});
  ({sessionId:sid}=await send('Target.attachToTarget',{targetId:target.targetId,flatten:true}));
  await cd('Page.enable');await cd('Runtime.enable');await cd('Network.enable');
  await cd('Page.navigate',{url});
  await until(()=>js("document.readyState==='complete'&&!!document.querySelector('#regions .intro')"));
  assert.equal(await js("getComputedStyle(document.getElementById('wall')).display"),'block');
  assert.equal(await js("Promise.all([new Promise(resolve=>{let i=new Image();i.onload=()=>resolve(i.naturalWidth);i.onerror=()=>resolve(0);i.src='../../Media/Still.jpg';}),new Promise(resolve=>setTimeout(()=>resolve(-1),5000))]).then(x=>x[0])")>0,true);
  const geom=()=>js("(()=>{const r=document.getElementById('phone').getBoundingClientRect();return [Math.round(r.width),Math.round(r.height)]})()");
  assert.deepEqual(await geom(),[393,852]);
  checked('true Chrome file URL and 393x852 layout',{screenshot:await shot('01-home-day')});
  await click('night');assert.equal(await js("document.querySelector('.phone.night')!==null"),true);
  const night=await shot('02-home-night');
  await click('night'); await select('route','library');
  const library=await shot('03-library');
  assert.equal(await order(),'context,main,actions');
  await click('begin-edit');
  assert.equal(await js("document.activeElement.id"),'pick-context');
  await key('Tab','Tab',9);
  assert.equal(await js("document.activeElement.id"),'pick-main');
  await key(' ','Space',32);
  assert.equal(await js("document.querySelector('#pick-main').getAttribute('aria-pressed')"),'true');
  await click('up');assert.equal(await order(),'main,context,actions');
  await select('size','medium');await select('side','right');
  await click('undo');assert.equal(await js("document.querySelector('#side').value"),'center');await select('side','right');
  await delay(250);
  const liveBox=await js("(()=>{let m=document.querySelector('#main-region').getBoundingClientRect(),c=document.querySelector('#context-region').getBoundingClientRect();return [m.width,c.width,m.right,c.right,!!document.querySelector('#main-region .layout-live[inert] .cards')]})()");
  assert(liveBox[0]<liveBox[1]-10&&Math.abs(liveBox[2]-liveBox[3])<3&&liveBox[4],JSON.stringify(liveBox));
  const regularTargets=await js("[...document.querySelectorAll('#up,#down')].map(n=>[n.offsetWidth,n.offsetHeight])");
  assert(regularTargets.every(r=>r[0]>=44&&r[1]>=44),JSON.stringify(regularTargets));
  assert(await js("(()=>{const e=document.querySelector('#editor');return e.scrollWidth<=e.clientWidth+1;})()"));
  const edit=await shot('04-library-arrange');
  await click('save');
  assert.equal(await order(),'main,context,actions');
  const placement=await js("document.querySelector('#main-region').classList.contains('medium')&&document.querySelector('#main-region').classList.contains('align-right')");
  assert(placement);
  checked('keyboard alternative, visible module reorder, actual resize/alignment before finish',{screenshots:[night,library,edit],regularTargets,editingWidth:liveBox[0],defaultWidth:liveBox[1]});
  await select('route','/knowledge');assert.equal(await order(),'context,main,actions');
  await click('begin-edit');await click('down');assert.equal(await order(),'main,context,actions');await click('cancel');assert.equal(await order(),'context,main,actions');
  await select('route','library');assert.equal(await order(),'main,context,actions');
  await cd('Page.reload');await until(()=>js("document.readyState==='complete'&&!!document.querySelector('#regions .intro')"));
  await select('route','library');assert.equal(await order(),'main,context,actions');
  await select('route','/knowledge');assert.equal(await order(),'context,main,actions');
  // Native drag equivalent: actual Chrome pointer down/moves/up, not synthetic DOM call.
  await click('begin-edit');
  const [x,y]=await js("(()=>{const r=document.querySelector('#pick-context').getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2];})()");
  await cd('Input.dispatchMouseEvent',{type:'mousePressed',x,y,button:'left',buttons:1,clickCount:1});
  for(const d of [9,21,41,62])await cd('Input.dispatchMouseEvent',{type:'mouseMoved',x,y:y+d,button:'left',buttons:1});
  await cd('Input.dispatchMouseEvent',{type:'mouseReleased',x,y:y+62,button:'left',clickCount:1});
  assert.equal(await order(),'main,context,actions');await delay(310);await click('save');
  await select('route','library');await click('begin-edit');await click('reset');await click('save');
  assert.equal(await order(),'context,main,actions');
  await select('route','/knowledge');assert.equal(await order(),'main,context,actions');
  checked('actual pointer snap, cancel, browser reload persistence, reset isolation across two pages');
  await select('route','home');await select('device','small');await click('large');await click('motion');await click('opaque');
  assert.deepEqual(await geom(),[375,667]);
  assert.equal(await js("getComputedStyle(document.querySelector('.edit')).transitionDuration"),'0s');
  assert.equal(await js("getComputedStyle(document.querySelector('.edit')).backdropFilter"),'none');
  assert(await js("document.querySelector('nav').scrollWidth<=document.querySelector('nav').clientWidth"));
  checked('375x667, larger type and reduced/opaque settings',{screenshot:await shot('05-small-home')});
  await select('route','library');await click('begin-edit');
  const widths=await js("[...document.querySelectorAll('#up,#down')].map(x=>[x.getBoundingClientRect().width,x.getBoundingClientRect().height]);");
  assert(widths.every(r=>r[0]>=44&&r[1]>=44));
  assert(await js("(()=>{const e=document.querySelector('#editor');return e.scrollWidth<=e.clientWidth+1;})()"));
  assert(await js("document.getElementById('save-status').textContent.includes('大字号保持全宽')"));
  const largeEdit=await shot('07-small-arrange');
  await click('cancel');
  await select('route','/practice');await click('practice-b');await click('practice-check');
  assert.match(await js("document.querySelector('.practice-result').textContent"),/答对了/);
  await click('begin-edit');
  assert(await js("document.querySelector('.layout-live[inert] .practice-sample')!==null"));
  await click('cancel');
  assert.match(await js("document.querySelector('.practice-result').textContent"),/答对了/);
  assert(await js("[...document.querySelectorAll('#actions-region button')].some(n=>n.textContent==='日常首页'&&n.dataset.go==='home')"));
  checked('375 large editing actions 44x44 without horizontal overflow; real module visible in edit',{screenshot:largeEdit});
  await select('route','/plan');await click('short');
  await until(()=>js("document.querySelector('#island.live')!==null"));
  const focus=await shot('06-small-focus');
  await select('route','home');assert(await js("document.querySelector('#island.live')!==null"));
  await until(()=>js("!document.querySelector('#island.live')"));
  await select('route','/plan');
  assert.match(await js("document.getElementById('timer-note').textContent"),/1 次/);
  await delay(350);assert.match(await js("document.getElementById('timer-note').textContent"),/1 次/);
  checked('focus demo across pages and expiry count once',{screenshot:focus});
  const available=await js("[...document.querySelectorAll('#route option')].map(o=>o.value)");
  for(const to of available){
    await select('route',to);
    assert.equal(await js("document.querySelectorAll('#regions > section').length"),3);
    assert(await js("document.querySelector('#regions h2')?.textContent.length>0"));
  }
  const remotes=events.filter(e=>e.method==='Network.requestWillBeSent'&&!e.params.request.url.startsWith('file:'));
  assert.equal(remotes.length,0,JSON.stringify(remotes.map(e=>e.params.request.url)));
  const errors=events.filter(e=>e.method==='Runtime.exceptionThrown');
  assert.equal(errors.length,0,JSON.stringify(errors.map(e=>e.params.exceptionDetails.exception?.description||e.params.exceptionDetails.text)));
  checked('all preview routes, no remote requests, no runtime errors',{count:available.length});
  writeFileSync(join(out,'results.json'),JSON.stringify({browser:(await send('Browser.getVersion')).product,results},null,2)+'\n');
} finally {await send('Browser.close').catch(()=>{});browser.kill();}
