'use strict';
const $ = id => document.getElementById(id);
const cloud = $('cloud'), form = $('word-form'), input = $('word'), feedback = $('feedback'), submit = $('submit');
const colors = ['#70418b','#ac3d72','#235e85','#39705c','#895129','#6551a1','#a24f49','#3e7081'];
let state = null, requestNumber = 0, lastApplied = 0;
const hash = s => Array.from(s).reduce((h,c) => ((h*31+c.codePointAt(0))>>>0), 7);
function status(ok) { $('live').classList.toggle('connected',ok); $('live').lastElementChild.textContent = ok ? 'Live now' : 'Reconnecting'; }
function message(text,error=false) { feedback.textContent=text; feedback.classList.toggle('error',error); }
function renderCloud() {
  if (!state) return;
  const entries = state.words;
  cloud.classList.remove('flow'); cloud.replaceChildren();
  if (!entries.length) {
    const empty = document.createElement('div'); empty.className='empty';
    const sub=document.createElement('small');sub.textContent='Be the first to add a word.';
    empty.append(sub);cloud.append(empty);return;
  }
  const w=cloud.clientWidth,h=cloud.clientHeight,ctx=document.createElement('canvas').getContext('2d');
  const nodes=entries.map(({word,count})=>{
    const el=document.createElement('span');el.className='cloud-word';el.textContent=word;
    el.title=`${word} · ${count} ${count===1?'response':'responses'}`;el.setAttribute('aria-label',el.title);
    el.style.color=colors[hash(word)%colors.length];cloud.append(el);return {el,word,count};
  });
  const family=getComputedStyle(cloud).fontFamily;
  const base=Math.min(36,Math.max(15,Math.min(w/12,h/7)),Math.max(15,45-entries.length*.35));
  const maxSize=Math.min(112,w*.25,h*.35);
  const raw=count=>Math.min(maxSize,base+Math.log2(count)*Math.max(9,base*.7));
  function place(scale){
    const placed=[]; const pad=8;
    for(let i=0;i<nodes.length;i++){
      const {el,word,count}=nodes[i];let size=Math.max(12,raw(count)*scale);
      ctx.font=`800 ${size}px ${family}`;
      const measured=ctx.measureText(word).width;
      if(measured>w-26)size=Math.max(12,size*(w-26)/measured);
      el.style.fontSize=`${size}px`;const tw=el.offsetWidth+pad,th=el.offsetHeight+pad;
      let found=false; const phase=(hash(word)%360)*Math.PI/180;
      for(let t=0;t<1800;t++){
        const angle=t*.43+phase,r=3.3*Math.sqrt(t)*Math.sqrt(t/13+1);
        const x=w/2+Math.cos(angle)*r-tw/2,y=h/2+Math.sin(angle)*r*.72-th/2;
        if(x<5||y<5||x+tw>w-5||y+th>h-5)continue;
        if(placed.some(b=>x<b.x+b.w&&x+tw>b.x&&y<b.y+b.h&&y+th>b.y))continue;
        placed.push({x,y,w:tw,h:th});el.style.left=`${x+pad/2}px`;el.style.top=`${y+pad/2}px`;found=true;break;
      }
      if(!found)return false;
    }
    return true;
  }
  if(entries.length>100||![1,.85,.7,.55,.42].some(place)){
    cloud.classList.add('flow');for(const {el,count} of nodes){el.style.left='';el.style.top='';el.style.fontSize=`${Math.max(14,Math.min(76,raw(count)*.85))}px`;}
  }
}
function apply(data,number){
  if(number<lastApplied)return;
  lastApplied=number;
  if(state&&data.version===state.version&&data.round===state.round&&data.total===state.total&&data.prompt===state.prompt&&JSON.stringify(data.words)===JSON.stringify(state.words))return;
  if(state&&data.round!==state.round)message('A fresh check-in has begun.');
  const wordsChanged=!state||data.round!==state.round||JSON.stringify(data.words)!==JSON.stringify(state.words);
  state=data; $('prompt').textContent=data.prompt; $('count').textContent=`${data.total} ${data.total===1?'response':'responses'} · ${data.words.length} unique ${data.words.length===1?'word':'words'}`;if(wordsChanged)renderCloud();
}
async function request(path,options={}){
  const res=await fetch(path,{cache:'no-store',...options});const data=await res.json();if(!res.ok)throw new Error(data.error||'Something went wrong.');return data;
}
let polling=false;
async function refresh(){if(polling||document.hidden)return;polling=true;const n=++requestNumber;try{const data=await request('/api/words');apply(data,n);status(true);}catch(e){status(false);}finally{polling=false;}}
form.addEventListener('submit',async e=>{e.preventDefault();const word=input.value.trim();if(!word)return;submit.disabled=true;message('Adding your word…');const n=++requestNumber;try{const data=await request('/api/words',{method:'POST',headers:{'Content-Type':'application/json'},body:JSON.stringify({word})});apply(data,n);status(true);input.value='';message('Word added.');}catch(e){message(e.message,true);}finally{submit.disabled=false;}});
$('fullscreen').addEventListener('click',async()=>{try{if(document.fullscreenElement)await document.exitFullscreen();else await document.querySelector('.cloud-card').requestFullscreen();}catch(e){message('Full screen is unavailable on this device.',true);}});
if(!document.fullscreenEnabled)$('fullscreen').hidden=true;
document.addEventListener('fullscreenchange',()=>{$('fullscreen').textContent=document.fullscreenElement?'⤡':'⤢';$('fullscreen').setAttribute('aria-label',document.fullscreenElement?'Exit full screen':'Expand word cloud');});
new ResizeObserver(()=>renderCloud()).observe(cloud);
document.addEventListener('visibilitychange',()=>{if(!document.hidden)refresh();});
refresh();setInterval(refresh,2000);
