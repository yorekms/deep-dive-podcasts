'use strict';
const $=s=>document.querySelector(s);
const names={ca1:'What changes when the window moves?',simulation:'Which neurons fire more easily?',inhibition:'How much does each mouse contribute?'};
const examples={
 ca1:['Why did a spike disappear when I moved the start?', 'What do we know about the animals?', 'Do the spikes after the negative step count?'],
 simulation:['Do the KO cells fire more easily?', 'Why can’t I count each current step as independent?', 'How would you analyse the whole curve?'],
 inhibition:['Why are there ten points for fourteen cells?', 'Can you walk me through M262?', 'Did the software detect these events?']
};
const requests={
 ca1:['Plot the automatic and manual PYR1 sweep 5 traces side by side','Plot firing curves for PYR1–4','Graph the rebound counts for PYR5'],
 simulation:['Plot rheobase with individual cells and mouse means','Plot the firing curve across all currents'],
 inhibition:['Plot individual cells grouped by mouse','Plot mean and SD with one dot per mouse']
};
let current='simulation',data=null,busy=false;
function el(tag,cls,text){
 const e=document.createElement(tag); if(cls)e.className=cls; if(text!==undefined)e.textContent=text;return e;
}
function btn(text,fn,cls='suggest'){
 const b=el('button',cls,text); b.type='button';b.onclick=fn;return b;
}
function bubble(text,mine=false){
 const block=el('div','msg'+(mine?' mine':''));
 block.append(el('div','who',mine?'You':'StatWeave'),el('p','',text));
 $('#messages').append(block);return block;
}
function scroll(){const box=$('#messages');box.scrollTop=box.scrollHeight;}
function lock(value){
 busy=value;
 document.querySelectorAll('button').forEach(b=>b.disabled=value);
 $('#text').disabled=value;
}
function display(s){
 data=s;current=s.study;
 $('#messages').replaceChildren();
 document.querySelectorAll('nav button').forEach(b=>b.setAttribute('aria-current',String(b.dataset.study===current)));
 $('#title').textContent=names[current];$('#design').textContent=s.design;$('#source').textContent=s.credit;
 setFiles(s.files);
 const start=bubble('I checked the ClampFlow exports for this exercise. What are you trying to find out? You can ask about the design, a measurement or how to present it.');
 if(!s.turns.length) for(const q of examples[current])start.append(btn(q,()=>send(q)));
 for(const t of s.turns){
  bubble(t.question,true);
  const response=bubble(t.reply);
  if(t.interpretation)response.append(el('div','meta','Qwen + StatWeave  ·  '+t.interpretation.seconds+' s  ·  Verified practice data'));
  if(t.pending.length && t.turn===s.revision){
   const proposal=el('div','proposal');
   proposal.append(btn('Approve and run',()=>send('Confirm and run'),'primary'), btn('Cancel',()=>send('Cancel'),'secondary'));
   response.append(proposal);
  }
 }
 const charts=$('#charts');charts.replaceChildren();
 const entries=Object.entries(s.figures).reverse();
 $('#total').textContent=entries.length?entries.length+' ready':'Review before running';
 for(const [k,formats] of entries){
  const box=el('div','figure'),pic=el('img'),download=el('div','downloads');
  pic.alt=s.captions[k];pic.src=urls[k+'.svg'];
  for(const f of formats){
   const a=el('a','',f.toUpperCase());a.href=urls[k+'.'+f];a.download='StatWeave-'+k+'.'+f;download.append(a);
  }
  box.append(el('h3','',s.captions[k]),pic,download);charts.append(box);
 }
 const empty=el('div','empty');
 if(!entries.length)empty.append(el('p','','Describe a figure in the chat or try a request below. You’ll see a plan before any figure is prepared.'));
 else empty.append(el('p','','Try another view'));
 for(const q of requests[current])empty.append(btn(q,()=>send(q)));
 charts.append(empty);
 scroll();
}

let urls={},sourceFile,engine,model,replay,serial=0;
const types={svg:'image/svg+xml',csv:'text/csv',pdf:'application/pdf',png:'image/png',zip:'application/zip'};
function setFiles(files){
 for(const u of Object.values(urls))URL.revokeObjectURL(u);
 urls={};
 for(const [name,bytes] of Object.entries(files)){
  urls[name]=URL.createObjectURL(new Blob([bytes],{type:types[name.split('.').pop()]}));
 }
}
function call(worker,message,onprogress=()=>{},transfer=[]){
 const id=++serial;
 return new Promise((resolve,reject)=>{
  const cleanup=()=>{worker.onmessage=worker.onerror=null;clearTimeout(timeout)};
  const fail=error=>{cleanup();reject(Error(error))};
  const timeout=setTimeout(()=>fail('The browser took too long. Check your connection and free memory, then try again.'),message.action==='ask'?120000:600000);
  worker.onerror=e=>fail(e.message||'The browser could not start a worker. Try a current desktop Chrome or Edge browser.');
  worker.onmessage=({data:r})=>{
   if(r.id!=null&&r.id!==id)return;
   if(r.progress)return onprogress(r.progress);
   if(r.error)return fail(r.error);
   cleanup();resolve(r);
  };
  worker.postMessage({...message,id},transfer);
 });
}
function choose(file){
 if(!file||busy)return;
 $('#issue').textContent='';
 sourceFile=null;
 $('#filename').textContent=file.name;
 if(file.size!==34061483){
  $('#issue').textContent='Choose the original 34 MB practice kit 2.1 ZIP. Other archives, exported spreadsheets and re-zipped folders do not match.';
 }else sourceFile=file;
 $('#start').disabled=!sourceFile;
}
$('#kit').onchange=e=>choose(e.target.files[0]);
$('#drop').ondragover=e=>{e.preventDefault();$('#drop').classList.add('drag')};
$('#drop').ondragleave=()=>$('#drop').classList.remove('drag');
$('#drop').ondrop=e=>{e.preventDefault();$('#drop').classList.remove('drag');choose(e.dataTransfer.files[0])};
const label=s=>text=>$(s).textContent=text;
$('#start').onclick=async()=>{
 if(!sourceFile||busy)return;
 busy=true;
 $('#kit').disabled=true;$('#start').disabled=true;
 $('#issue').textContent='';$('#loading').hidden=false;
 $('#start').textContent='Preparing the lab…';
 for(const k of ['#rp','#ep','#qp'])label(k)('');
 try{
  const bytes=await sourceFile.arrayBuffer();
  const digest=Array.from(new Uint8Array(await crypto.subtle.digest('SHA-256',bytes)),b=>b.toString(16).padStart(2,'0')).join('');
  if(digest!=='a1152080dc73a74b5169c2e4747f9d2e36f73e6f4a52458eef304c646ec9c873')throw Error('This ZIP has changed. Download the original practice kit again.');
  replay=new Worker('replay.js');
  engine=new Worker('engine.js?v=3');
  const [{files}]=await Promise.all([
   call(replay,{bytes},label('#rp'),[bytes]).then(r=>{replay.terminate();label('#rp')('✓ Replayed 39 recordings and 14 annotation files');return r}),
   call(engine,{action:'init'},label('#ep')).then(()=>label('#ep')('Statistics engine loaded'))
  ]);
  await call(engine,{action:'open',files},label('#ep'),[...new Set(Object.values(files).map(v=>v.buffer))]);
  label('#ep')('✓ Verified the three study designs and measurements');
  model=new Worker('qwen.js',{type:'module'});
  const info=await call(model,{action:'init'},label('#qp'));
  const state=await call(engine,{action:'state',study:current});
  $('.local').textContent=info.model;
  $('#intro').hidden=$('#about').hidden=true;
  $('#app').hidden=$('#save').hidden=false;
  display(state.result);window.scrollTo(0,0);$('#text').focus({preventScroll:true});
 }catch(e){
  for(const worker of [engine,replay,model])worker?.terminate();
  $('#issue').textContent=e.message+' No study opened. If a download failed, check your network or try again in Chrome or Edge.';
  $('#start').disabled=false;$('#kit').disabled=false;$('#start').textContent='Retry setup';
 }finally{busy=false;$('#loading').hidden=true}
};
async function update(action,study,text){
 if(busy)return;
 lock(true);
 const start=Date.now();
 let stage=text?'Checking your question':'Opening study';
 const progress=()=>$('#status').textContent=stage+' · '+Math.floor((Date.now()-start)/1000)+' s';
 progress();const timer=setInterval(progress,1000);
 try{
  const request={study,action,text,revision:data.revision};
  if(action==='save'){
   const {zip}=await call(engine,request);
   const a=el('a');
   a.href=URL.createObjectURL(new Blob([zip],{type:types.zip}));
   a.download='StatWeave-'+study+'.zip';a.click();
   setTimeout(()=>URL.revokeObjectURL(a.href),60000);
  }else{
   let {result}=await call(engine,request);
   if(result.needModel){
    stage='Qwen is reading your question';progress();
    let response;
    try{
     response=await call(model,{study,action:'ask',question:text,context:result.context});
    }catch(error){
     // Record the unsuccessful turn. A stale proposal may not survive
     // a failed interpretation and be accepted by a later "yes".
     const failed=await call(engine,{...request,result:null});
     display(failed.result);
     throw error;
    }
    stage='Checking against your recordings';progress();
    result=(await call(engine,{...request,result:response.result})).result;
   }
   display(result);$('#text').value='';
  }
  $('#status').textContent='';
 }catch(e){
  display(data);
  $('#status').textContent=e.message+' Your previous results are still here. Try a shorter question or save the session.';
 }finally{clearInterval(timer);lock(false);$('#text').focus({preventScroll:true})}
}
function send(text){
 if(busy||!data||!text.trim())return;
 bubble(text,true);scroll();update('ask',current,text);
}
$('#ask').onsubmit=ev=>{ev.preventDefault();send($('#text').value)};
$('#text').onkeydown=ev=>{if(ev.key==='Enter'&&!ev.shiftKey&&!ev.isComposing){ev.preventDefault();send($('#text').value)}};
$('nav').onclick=ev=>{if(ev.target.dataset.study)update('state',ev.target.dataset.study)};
$('#reset').onclick=()=>{if(data&&confirm('Clear this study’s conversation and figures? Save the session ZIP first if you want to keep them.'))update('reset',current)};
$('#save').onclick=()=>update('save',current);

