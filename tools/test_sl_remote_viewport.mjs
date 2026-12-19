import test from 'node:test'
import assert from 'node:assert/strict'
import vm from 'node:vm'
import { readFileSync } from 'node:fs'

const html = readFileSync(new URL('./sl_remote.html', import.meta.url), 'utf8')
const script = Array.from(html.matchAll(/<script>([\s\S]*?)<\/script>/g))
assert.equal(script.length,1)
const legacyTransport = "new WebSocket('ws://'+location.host+'/live')"
assert.equal(script[0][1].split(legacyTransport).length,2)
const almost = (actual,expected,e=0.005) => assert.ok(Math.abs(actual-expected) < e,[actual,expected].join(' != '))
class ClassSet {
  constructor(onChange=()=>{}) { this.values=new Set(); this.onChange=onChange }
  toggle(key,on) {
    if(on) this.values.add(key)
    else this.values.delete(key)
    this.onChange(key,on)
  }
}
function node() {
  return { disabled:false,hidden:false,textContent:'',style:{setProperty(){}},
    handlers:{},attrs:{},captures:new Set(),
    setPointerCapture(id){this.captures.add(id)},
    hasPointerCapture(id){return this.captures.has(id)},
    releasePointerCapture(id){this.captures.delete(id)},
    addEventListener(name,action){this.handlers[name]=action},
    setAttribute(name,value){this.attrs[name]=value},
    getAttribute(name){return this.attrs[name]},
    getBoundingClientRect(){return {left:14,top:58}}
  }
}
function setup({width=365,normalHeight=218,bigHeight=575}={}) {
  const el=Object.fromEntries(['view','stage','screen','notice','power','expand','reset','zoomLevel','zoomUp','zoomDown',
    'pointer','keys','left','right','keyboard','done','quality','hint','mode','status','pad'].map(k=>[k,node()]))
  const sent=[], drawn=[]
  el.view.clientWidth=width
  el.view.clientHeight=normalHeight
  const main={classList:new ClassSet((key,state)=>{if(key==='expanded')el.view.clientHeight=state?bigHeight:normalHeight})}
  el.view.closest=()=>main
  el.stage.hidden=true
  el.stage.getBoundingClientRect=()=>({left:14+Number.parseFloat(el.stage.style.left),top:58+Number.parseFloat(el.stage.style.top)})
  el.screen.width=300
  el.screen.height=150
  el.screen.getContext=()=>({drawImage(...args){drawn.push(args)}})
  el.quality.value='auto'
  const input={focus(){},blur(){},value:''}, form={}
  const document={hidden:false,body:{classList:new ClassSet(),style:{setProperty(){}}},
    getElementById:id=>el[id],querySelector:q=>q==='input'?input:form,querySelectorAll:()=>[]}
  let observing, dummySocket
  class LocalSocket {
    constructor(address) { assert.equal(address,'ws://test.invalid/live'); this.readyState=1; dummySocket=this }
    send(value){sent.push(JSON.parse(value))}
    close(){}
  }
  const globals=vm.createContext({
    document,window:{},location:{host:'test.invalid'},WebSocket:LocalSocket,performance:{now:()=>20},
    setInterval(){},setTimeout(){},clearTimeout(){},
    ResizeObserver: class { constructor(action){observing=action} observe(root){assert.equal(root,el.view)} },
    createImageBitmap:async arg=>({width:arg.w,height:arg.h,close(){}})
  })
  vm.runInContext(script[0][1],globals)
  const get=code=>vm.runInContext(code,globals)
  const fire=(type,touches,changedTouches=[],timeStamp=0)=>el.view.handlers[type]({touches,changedTouches,timeStamp})
  const touch=(id,x,y)=>({identifier:id,clientX:x+14,clientY:y+58})
  const permission=control=>dummySocket.onmessage({data:JSON.stringify({
    control,cursor:[.5,.5],route:'合成',quality:'auto'
  })})
  const picture=(w,h)=>dummySocket.onmessage({data:{size:3,slice(){return {w,h}}}})
  const listen=async(control=true,w=1440,h=810)=>{
    await permission(control)
    await picture(w,h)
    assert.equal(el.stage.hidden,false)
  }
  const pad=(stage,{id=23,x=200,y=250,time=0}={})=>el.pad['onpointer'+stage]({
    isPrimary:true,pointerId:id,clientX:x,clientY:y,timeStamp:time,target:el.pad
  })
  return {el,sent,drawn,get,fire,touch,listen,permission,picture,pad,layout:()=>observing(),
    frame:()=>get('({...viewport})'), feeds:()=>sent.filter(([id])=>id==='tap'||id==='context')}
}

test('fit aspect and preserve dimensions for landscape and 4:3 input',async()=>{
  for(const [w,h] of [[1440,810],[1280,960]]) {
    const s=setup({width:347,normalHeight:227})
    await s.listen(false,w,h)
    const f=s.frame()
    almost(f.width/f.height,w/h)
    assert.ok(f.width<=347+1e-4&&f.height<=227+1e-4)
    almost(f.x,(347-f.width)/2)
    almost(f.y,(227-f.height)/2)
    assert.equal(s.drawn.length,1)
  }
})

test('large view uses available viewport, not fixed 2×; reset fits without closing it',async()=>{
  for(const [width,bigHeight] of [[365,575],[347,458],[470,330]]) {
    const s=setup({width,bigHeight})
    await s.listen(false)
    const normal=s.frame()
    s.el.expand.onclick()
    assert.equal(s.el.expand.getAttribute('aria-pressed'),'true')
    assert.ok(s.frame().h>normal.h)
    assert.notEqual(s.frame().zoom,2)
    assert.ok(s.frame().zoom>1)
    assert.ok(s.frame().height>normal.height)
    s.el.reset.onclick()
    assert.equal(s.frame().zoom,1)
    assert.equal(s.el.expand.getAttribute('aria-pressed'),'true')
    s.el.expand.onclick()
    assert.equal(s.frame().zoom,1)
    assert.equal(s.frame().h,normal.h)
  }
})

test('steps expose bounded percentage and restore normal zoom after big view',async()=>{
  const s=setup()
  await s.listen(false)
  assert.equal(s.el.zoomDown.disabled,true)
  s.el.zoomUp.onclick()
  const before=s.frame().zoom
  s.el.expand.onclick()
  for(let i=0;i<15;i++) s.el.zoomUp.onclick()
  assert.equal(s.frame().zoom,5)
  assert.equal(s.el.zoomUp.disabled,true)
  s.el.expand.onclick()
  almost(s.frame().zoom,before)
  s.el.reset.onclick()
  assert.equal(s.el.zoomLevel.textContent,'1×')
})

test('pinch stays anchored, remaining-finger pan cannot click the PC',async()=>{
  const s=setup()
  await s.listen(true)
  s.el.expand.onclick()
  const x=160,y=275
  const prior=s.frame()
  const initial=[s.touch(1,x-35,y),s.touch(2,x+35,y)]
  s.fire('touchstart',initial)
  s.fire('touchmove',[s.touch(2,x+75,y),s.touch(1,x-75,y)])
  const now=s.frame()
  const oldU=(x-prior.x)/prior.width, newU=(x-now.x)/now.width
  const oldV=(y-prior.y)/prior.height, newV=(y-now.y)/now.height
  almost(newU,oldU)
  almost(newV,oldV)
  const remains=s.touch(1,x-75,y)
  s.fire('touchend',[remains],[s.touch(2,x+75,y)],150)
  s.fire('touchmove',[s.touch(1,x-50,y+27)])
  assert.ok(s.frame().x>now.x&&s.frame().y>now.y)
  s.fire('touchend',[],[s.touch(1,x-50,y+27)],200)
  assert.deepEqual(s.feeds(),[])
})

test('move then back, cancel and rotate are never clicks; a deliberate point remains accurate',async()=>{
  const s=setup()
  await s.listen(true)
  s.el.expand.onclick()
  const a=s.touch(8,160,250), b=s.touch(8,184,269)
  s.fire('touchstart',[a]); s.fire('touchmove',[b]); s.fire('touchmove',[a]); s.fire('touchend',[],[a],300)
  s.fire('touchstart',[a]); s.fire('touchcancel',[]); s.fire('touchend',[],[a],300)
  s.fire('touchstart',[a]); s.el.view.clientWidth=393; s.layout(); s.fire('touchend',[],[a],450)
  assert.deepEqual(s.feeds(),[])
  const f=s.frame()
  s.fire('touchstart',[a],[],500); s.fire('touchend',[],[a],550)
  assert.equal(s.feeds().length,1)
  const [event,u,v]=s.feeds()[0]
  assert.equal(event,'tap')
  almost(u,(160-f.x)/f.width)
  almost(v,(250-f.y)/f.height)
})

test('view-only does not send input, disconnected controls reset; ACK still only after drawing',async()=>{
  const s=setup()
  assert.match(html,/<button[^>]*id="expand"[^>]*disabled/)
  await s.listen(false)
  const a=s.touch(8,180,105)
  s.fire('touchstart',[a],[],20); s.fire('touchend',[],[a],50)
  assert.deepEqual(s.feeds(),[])
  assert.equal(s.drawn.length,1); assert.deepEqual(s.sent,[['ack']])
  s.el.expand.onclick()
  s.get('disconnect()')
  assert.equal(s.el.expand.getAttribute('aria-pressed'),'false')
  assert.equal(s.el.zoomLevel.textContent,'1×')
  assert.equal(s.el.expand.disabled,true)
})

test('frame geometry change cannot release an old screen contact or a captured trackpad contact',async()=>{
  const s=setup()
  await s.listen(true,1440,810)
  const a=s.touch(8,280,126)
  s.fire('touchstart',[a],[],20); s.pad('down',{time:20})
  assert.equal(s.el.pad.hasPointerCapture(23),true)
  await s.picture(1280,960)
  s.fire('touchend',[],[a],60); s.pad('move',{x:221,time:55}); s.pad('up',{time:60})
  assert.deepEqual(s.sent,[['ack'],['ack']])
  assert.equal(s.el.pad.hasPointerCapture(23),false)
  // Another frame of the same dimensions does not invalidate a fresh contact.
  const fresh=s.touch(8,181,108)
  s.fire('touchstart',[fresh],[],100)
  await s.picture(1280,960)
  s.fire('touchend',[],[fresh],150)
  assert.equal(s.feeds().length,1)
})

test('controls enabled during a contact do not promote viewing to clicking',async()=>{
  const s=setup()
  await s.listen(false)
  const a=s.touch(8,180,108)
  s.fire('touchstart',[a],[],20); s.pad('down',{time:21})
  await s.permission(true)
  s.fire('touchend',[],[a],60); s.pad('up',{time:61})
  assert.deepEqual(s.sent,[['ack']])
  s.fire('touchstart',[a],[],100); s.fire('touchend',[],[a],140)
  assert.equal(s.feeds().length,1)
})

test('revoking and re-enabling control clears both old gestures; view-only enlargement still works',async()=>{
  const s=setup()
  await s.listen(true)
  const a=s.touch(8,180,108), b=s.touch(8,200,129)
  s.fire('touchstart',[a],[],20); s.pad('down',{time:21})
  await s.permission(false)
  assert.equal(s.el.pad.hasPointerCapture(23),false)
  await s.permission(true)
  s.fire('touchend',[],[a],60); s.pad('up',{time:61})
  assert.deepEqual(s.sent,[['ack']])
  await s.permission(false)
  s.el.expand.onclick()
  const f=s.frame()
  s.fire('touchstart',[a],[],80); s.fire('touchmove',[b],[],100); s.fire('touchend',[],[b],130)
  assert.ok(s.frame().x>f.x)
  assert.deepEqual(s.sent,[['ack']])
})
