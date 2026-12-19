'use strict'
const $ = id => document.getElementById(id);
const rows = {
  library:['资料库','library','书与笔记，各在其位。', ['知识笔记','四科学习资料','导入与备份']],
  spaces:['空间','spaces','自己决定，把什么放进今天。',['学习空间','创作空间','新建空间']],
  settings:['设置','settings','按你的方式使用 SL。',['外观','辅助功能','学习数据']],
  activities:['功能','tools','把下一步放在手边。',['练习','背词卡','专注计时']],
  recent:['最近','recent','从上次停下的地方继续。',['高等数学','信息技术','知识笔记']],
  item:['桌面组件','component','把常用功能留在看得见的地方。',['放进桌面','编辑标题','返回空间']],
  compose:['随手记','notes','这个预览不存笔记内容。',['空白示例','回到日常','打开资料库']],
  '/':['学习','study','从一个小目标开始。',['逐题练习','速记卡','专注倒计时']],
  '/practice':['练习','practice','从书本到答案。',['开始练习','知识点','回顾答案']],
  '/flashcards':['记忆卡','flashcards','不熟的放在一起，下次先看。',['今日待复习','从最旧的开始','编辑卡组']],
  '/mock-exam':['模考','mock exam','留一段不会被打断的时间。',['选择科目','开始模拟','考后报告']],
  '/history':['记录','history','把学过的留下一行。',['最近练习','模考报告','重做错题']],
  '/wrong-book':['错题本','review','知道错在哪，比做得快更重要。',['按科目分组','打开错题','再做一次']],
  '/knowledge':['知识','knowledge','把知识连接起来。',['知识目录','阅读一页','相关练习']],
  '/plan':['专注计划','focus','给当下留出一段完整的时间。'],
  '/policy':['政策','policy','把报名和考试的线索记在一起。',['备考日历','查看院校','重要事项']],
  '/it-lab':['实验台','lab','小实验，做一次就记住。',['逻辑实验','算法练习','实验记录']],
  '/ai-tools':['工具','tools','把常用操作放在一起。',['整理笔记','提纲草稿','查看工具']],
  '/import-export':['备份','data','数据一直由你保管。',['存一份备份','从备份恢复','导入说明']],
  '/settings':['学习设置','study settings','只针对学习空间。',['学习目标','练习规则','复习提醒']],
  'note':['知识笔记详情','note','知识模块中的独立阅读页。',['阅读正文','展开笔记','继续学习']],
  'exam-report':['模考报告详情','exam report','把一场模考拆成下一步。',['结果概览','查看答案','再练一份']],
  'school':['院校详情','school','一页保留一个院校的信息。',['基本信息','专业列表','返回']],
}
const parts=['context','main','actions'];
const sizeLabels={small:'紧凑',medium:'适中',full:'全宽'};
const sideLabels={left:'靠左',center:'居中',right:'靠右'};
const storageKey='SL-win-preview-sandbox-layout-v1';
let page='home', draft=null, undo=null, selected='context', saved={}, timerEnd=0, duration=1500, sampleDone=0, sampleChoice='', sampleResult='';
try {const item=JSON.parse(localStorage.getItem(storageKey)||'{}'); if(item&&Object.getPrototypeOf(item)===Object.prototype)saved=item;}catch {}
function announce(value){$('speak').textContent=value;}
function fresh(){return {order:[...parts],styles:{}}}
function safe(value){
  const order=Array.isArray(value?.order)?value.order.filter(p=>parts.includes(p)):[],
        verified={order:[...new Set([...order,...parts])],styles:{}};
  for(const p of parts){const s=value?.styles?.[p];if(s&&Object.hasOwn(sizeLabels,s.size)&&Object.hasOwn(sideLabels,s.side))verified.styles[p]={size:s.size,side:s.side};}
  return verified;
}
function current(){return safe(Object.hasOwn(saved,page)?saved[page]:null);}
function snap(){undo=structuredClone(draft);}
function gentle(){return !$('phone').classList.contains('reduce')&&!matchMedia('(prefers-reduced-motion:reduce)').matches}
function change(n){
 const p=draft.order.indexOf(selected), q=Math.max(0,Math.min(2,p+n));
 if(p===q)return;
 const old=new Map([...$('regions').children].map(el=>[el.dataset.part,el.getBoundingClientRect().top]));
 snap();draft.order.splice(p,1);draft.order.splice(q,0,selected);render();
 if(gentle())for(const el of $('regions').children){
  const delta=old.get(el.dataset.part)-el.getBoundingClientRect().top;
  if(delta)el.animate([{transform:'translateY('+delta+'px)'},{transform:'translateY(0)'}],
                      {duration:280,easing:'cubic-bezier(.19,.72,.24,1)'});
 }
 const b=$('pick-'+selected);if(b)b.focus({preventScroll:true});announce('已移动至第 '+(q+1)+' 位');
}
function save(){
  const candidate={...saved,[page]:safe(draft)};
  try {localStorage.setItem(storageKey,JSON.stringify(candidate));saved=candidate;draft=null;announce('已保存本页布局');render();$('begin-edit').focus();}
  catch {announce('浏览器没有保存权限；原布局未改');const note=$('save-status');if(note)note.textContent='浏览器没有保存权限；原布局未改。';}
}
function setPage(value){if(value!=='home'&&!Object.hasOwn(rows,value))return;page=value;draft=null;undo=null;$('route').value=value;render();$('regions').scrollTop=0;announce(value==='home'?'日常首页':rows[value][0]);}
function buttons(connects){
 return connects.map(([title,to])=>'<button type="button" class="native-button" data-go="'+to+'">'+title+'</button>').join('');
}
function renderRegion(part){
 const row=rows[page];
 if(part==='context'){
   if(page==='home')return '<header class="intro home-intro"><p class="tag">12 月 19 日 · 周六</p><h2>日常 <button class="native-button space-chooser" data-go="spaces" aria-label="切换空间">⌄</button></h2></header>';
   return '<header class="intro"><p class="tag">'+row[1]+'</p><h2>'+row[0]+'</h2><p>'+row[2]+'</p></header>';
 }
 if(part==='actions')return page==='home'
   ?'<div class="home-buttons home-primary"><button class="native-button primary" data-go="compose">随手记</button><button class="native-button glass home-library" type="button" data-go="library" aria-label="资料库">▦</button></div>'
   :'<div class="home-buttons">'+buttons([['日常首页','home'],['资料库','library'],['专注','/plan']])+'</div>';
 if(page==='home')return '<div class="home-grid"><button class="native-button glass" data-go="/">学习 <span aria-hidden="true">↗</span></button><button class="native-button glass" data-go="/ai-tools">创作 <span aria-hidden="true">↗</span></button></div>';
 if(page==='/plan')return '<article class="paper"><h3>专注倒计时</h3><p class="number" id="clock">25:00</p><p class="live-note" id="timer-note">计时时间不取决于停留在哪个页面。示例完成 '+sampleDone+' 次。</p><div class="buttons"><button class="native-button primary" id="start" type="button">开始 25 分钟</button><button class="native-button" id="short" type="button">演示 8 秒</button><button class="native-button" id="stop" type="button">停止</button></div></article>';
 if(page==='/practice'){
   return '<article class="paper practice-sample"><p class="tag">模拟练习 · 不保存</p><h3>十进制的 3，写成二进制是多少？</h3><div class="buttons" aria-label="示例选项"><button class="native-button" id="practice-a" aria-pressed="'+(sampleChoice==='a')+'">A · 10</button><button class="native-button" id="practice-b" aria-pressed="'+(sampleChoice==='b')+'">B · 11</button><button class="native-button primary" id="practice-check" '+(sampleChoice?'':'disabled')+'>核对</button></div>'+(sampleResult?'<p class="practice-result" aria-live="polite">'+sampleResult+'</p>':'')+'</article>';
 }
 const nav=page==='library' ?['note','/knowledge','/import-export']:page==='/history'?['exam-report','exam-report','/wrong-book']:page==='/policy'?['school','school','school']:page==='/knowledge'?['note','note','/practice']:page==='/'?['/practice','/flashcards','/plan']:['','',''];
 return '<article class="cards">'+row[3].map((description,i)=>nav[i]?'<button class="row" data-go="'+nav[i]+'">'+description+'<small>打开 ›</small></button>':'<div class="row">'+description+'<small>示例</small></div>').join('')+'</article>';
}
const titles={context:'引导',main:'内容',actions:'快捷入口'};
function title(part){return page==='home'?({context:'页头',main:'桌面',actions:'快捷入口'})[part]:page==='/plan'?({context:'引导',main:'专注计时',actions:'快捷入口'})[part]:titles[part];}
function bind(){
  $('phone').querySelectorAll('[data-go]').forEach(b=>b.addEventListener('click',()=>setPage(b.dataset.go)));
  if($('start'))$('start').onclick=()=>start(1500);
  if($('short'))$('short').onclick=()=>start(8);
  if($('stop'))$('stop').onclick=()=>{timerEnd=0;announce('本次示例已停止');tick();};
  for(const choice of ['a','b'])if($('practice-'+choice))$('practice-'+choice).onclick=()=>{
    sampleChoice=choice;sampleResult='';render();$('practice-'+choice).focus();
  };
  if($('practice-check'))$('practice-check').onclick=()=>{
    sampleResult=sampleChoice==='b'?'答对了：11 = 2 + 1。':'再想想：两位各表示 2 和 1。';
    render();$('practice-check').focus();announce(sampleResult);
  };
}
function editControls(){
 const root=$('editor');root.hidden=!draft;
 if(!draft){root.innerHTML='';return;}
 const style=draft.styles[selected]||{size:'full',side:'center'};
 root.innerHTML='<div class="editor-top"><strong>编排 · '+title(selected)+'</strong><button type="button" class="native-button" id="reset">复原本页</button><button type="button" class="native-button" id="cancel">取消</button><button type="button" class="native-button primary" id="save">保存</button></div><div class="editor-controls"><button type="button" class="native-button" aria-label="向上移动" id="up">↑</button><button type="button" class="native-button" aria-label="向下移动" id="down">↓</button><select aria-label="组件尺寸" id="size">'+Object.entries(sizeLabels).map(([k,v])=>'<option value="'+k+'">'+v+'</option>').join('')+'</select><select aria-label="横向落位" id="side">'+Object.entries(sideLabels).map(([k,v])=>'<option value="'+k+'">'+v+'</option>').join('')+'</select><button type="button" class="native-button" id="undo">撤销</button></div><div id="save-status" class="status-inline" aria-live="polite">拖住组件把手，或用箭头。只改本页布局；大字号保持全宽。</div>';
 $('size').value=style.size;$('side').value=style.side;
 $('size').onchange=e=>{snap();draft.styles[selected]={...style,size:e.target.value};render();$('size').focus();};
 $('side').onchange=e=>{snap();draft.styles[selected]={...style,side:e.target.value};render();$('side').focus();};
 $('up').onclick=()=>change(-1);$('down').onclick=()=>change(1);
 $('up').disabled=draft.order[0]===selected;$('down').disabled=draft.order[2]===selected;
 $('cancel').onclick=()=>{draft=null;announce('已取消，原布局未改');render();$('begin-edit').focus();};
 $('save').onclick=save;
 $('undo').disabled=!undo;$('undo').onclick=()=>{if(!undo)return;draft=undo;undo=null;render();$('pick-'+selected).focus();announce('已撤销上一次布局改动');};
 $('reset').onclick=()=>{snap();draft=fresh();render();$('reset').focus();announce('本页恢复默认；保存后生效');};
}
function render(){
 const phone=$('phone');phone.classList.toggle('home',page==='home');phone.classList.toggle('edit-mode',Boolean(draft));
 $('back').disabled=page==='home';
 $('navname').textContent=page==='home'?'日常空间':rows[page][0];
 $('begin-edit').hidden=Boolean(draft);
 const layout=draft||current();
 $('regions').innerHTML=layout.order.map(part=>{
  const place=layout.styles[part]||{size:'full',side:'center'};
  const live=renderRegion(part);
  const content=draft?'<button type="button" class="editing-card" id="pick-'+part+'" data-pick="'+part+'" aria-pressed="'+(part===selected)+'"><span class="handle" aria-hidden="true">≡</span><b>'+title(part)+'</b><span class="status-inline">'+sizeLabels[place.size]+' · '+sideLabels[place.side]+'</span></button><div class="layout-live" inert aria-hidden="true">'+live+'</div>':live;
  return '<section id="'+part+'-region" data-part="'+part+'" class="region region-'+part+' '+place.size+' align-'+place.side+'">'+content+'</section>';
 }).join('');
 editControls();
 if(draft){
   phone.querySelectorAll('[data-pick]').forEach(b=>{
     let start;
     b.onclick=()=>{if(!draft||selected===b.dataset.pick)return;selected=b.dataset.pick;render();$('pick-'+selected).focus();};
     b.onpointerdown=e=>{if(!e.isPrimary)return;start=e.clientY;b.setPointerCapture(e.pointerId);};
     const drop=()=>{start=undefined;b.style.transform='';b.parentElement.style.zIndex='';};
     b.onpointermove=e=>{
      if(start===undefined||!gentle())return;
      const shift=Math.max(-48,Math.min(48,e.clientY-start));
      b.style.transform='translateY('+shift+'px)';b.parentElement.style.zIndex='2';
     };
     b.onpointercancel=drop;
     b.onlostpointercapture=drop;
     b.onpointerup=e=>{
      if(start===undefined)return;
      const d=e.clientY-start;drop();
      if(Math.abs(d)>=26){selected=b.dataset.pick;change((d<0?-1:1)*(Math.abs(d)>120?2:1));}
     };
   });
 }
 if(!draft)bind();tick();
}
function time(seconds){return String(Math.floor(seconds/60)).padStart(2,'0')+':'+String(seconds%60).padStart(2,'0');}
function start(s){duration=s;timerEnd=Date.now()+s*1000;announce('已开始示例专注');tick();}
function tick(){
 if(timerEnd&&timerEnd<=Date.now()){timerEnd=0;sampleDone++;announce('示例专注已完成');}
 const seconds=timerEnd?Math.max(0,Math.ceil((timerEnd-Date.now())/1000)):duration;
 const label=timerEnd?'◦ 专注 '+time(seconds):'';
 $('island-label').textContent=label;
 $('island').classList.toggle('live',Boolean(timerEnd));
 $('island').setAttribute('aria-label',label?'灵动岛预览：'+label:'灵动岛界面占位');
 if($('clock'))$('clock').textContent=time(seconds);
 if($('timer-note'))$('timer-note').textContent='示例完成 '+sampleDone+' 次。计时可跨页面。';
}
$('route').append(new Option('首页','home'),...Object.entries(rows).map(([k,v])=>new Option(v[0],k)));
$('route').onchange=e=>setPage(e.target.value);
$('device').onchange=e=>{$('phone').classList.toggle('small',e.target.value==='small');$('resolution').textContent=e.target.value==='small'?'375 × 667':'393 × 852';};
for(const [control,mode] of [['night','night'],['large','large'],['motion','reduce'],['opaque','opaque']])$(control).onchange=e=>$('phone').classList.toggle(mode,e.target.checked);
$('back').onclick=()=>setPage('home');
$('begin-edit').onclick=()=>{draft=current();undo=null;selected=draft.order[0];render();$('pick-'+selected).focus();announce('正在编排本页');};
setPage('home');
setInterval(tick,250);
