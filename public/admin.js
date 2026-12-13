'use strict';
const $=id=>document.getElementById(id);let csrf=null, busy=false;
const login=$('login'),dash=$('dashboard'),feedback=$('admin-feedback');
const DEFAULT_PROMPT="enter a word to say how you're feeling when you're entering this space";
const promptInput=$('prompt-input');let savedPrompt=null, promptDirty=false;
function promptMessage(text,error=false){$('prompt-feedback').textContent=text;$('prompt-feedback').classList.toggle('error',error);}
function syncPrompt(data){savedPrompt=data.prompt;if(!promptDirty){promptInput.value=savedPrompt;}}
promptInput.addEventListener('input',()=>{promptDirty=promptInput.value!==savedPrompt;promptMessage('');});
function message(text,error=false){feedback.textContent=text;feedback.classList.toggle('error',error);}
async function api(path,body){const options={cache:'no-store'};if(body!==undefined){options.method='POST';options.headers={'Content-Type':'application/json'};if(csrf)options.headers['X-CSRF-Token']=csrf;options.body=JSON.stringify(body);}const response=await fetch('/api/admin/'+path,options);const data=await response.json();if(!response.ok){const error=new Error(data.error||'Something went wrong.');error.status=response.status;throw error;}return data;}
function showLogin(){csrf=null;promptDirty=false;savedPrompt=null;promptMessage('');$('loading').hidden=true;$('retry').hidden=true;dash.hidden=true;login.hidden=false;$('confirm').hidden=true;$('reset').hidden=false;}
function showDashboard(data){csrf=data.csrf||csrf;$('loading').hidden=true;$('retry').hidden=true;login.hidden=true;dash.hidden=false;counts(data);syncPrompt(data);}
function counts(data){$('total').textContent=data.total;$('unique').textContent=data.words.length;}
async function check(){if(busy)return;try{const data=await api('status');if(!busy)showDashboard(data);}catch(e){if(busy)return;if(e.status===401){showLogin();}else if(dash.hidden){$('loading').hidden=true;$('retry').hidden=false;message('Could not connect. Please try again.',true);}}}
function toggleConfirm(open){$('confirm').hidden=!open;$('reset').hidden=open;if(open)$('cancel').focus();else $('reset').focus();}
login.addEventListener('submit',async e=>{e.preventDefault();if(busy)return;busy=true;const button=login.querySelector('button');button.disabled=true;message('');try{showDashboard(await api('login',{password:$('password').value}));$('password').value='';}catch(e){message(e.message,true);}finally{busy=false;button.disabled=false;}});
async function savePrompt(value){
  if(busy)return;
  busy=true;$('save-prompt').disabled=true;$('default-prompt').disabled=true;promptInput.disabled=true;promptMessage('');
  try{const data=await api('prompt',{prompt:value});promptDirty=false;syncPrompt(data);counts(data);promptMessage('Prompt updated.');}
  catch(e){if(e.status===401){showLogin();message(e.message,true);}else{promptMessage(e.message,true);}}
  finally{busy=false;$('save-prompt').disabled=false;$('default-prompt').disabled=false;promptInput.disabled=false;}
}
$('prompt-form').addEventListener('submit',e=>{e.preventDefault();savePrompt(promptInput.value);});
$('default-prompt').addEventListener('click',()=>savePrompt(DEFAULT_PROMPT));
$('reset').addEventListener('click',()=>toggleConfirm(true));$('cancel').addEventListener('click',()=>toggleConfirm(false));
$('confirm-reset').addEventListener('click',async()=>{if(busy)return;busy=true;$('confirm-reset').disabled=true;$('cancel').disabled=true;try{counts(await api('reset',{}));toggleConfirm(false);message('Word cloud cleared.');}catch(e){if(e.status===401)showLogin();message(e.message,true);}finally{busy=false;$('confirm-reset').disabled=false;$('cancel').disabled=false;}});
$('logout').addEventListener('click',async()=>{if(busy)return;busy=true;try{await api('logout',{});showLogin();message('Signed out.');}catch(e){if(e.status===401)showLogin();message(e.message,true);}finally{busy=false;}});
$('retry').addEventListener('click',()=>{message('');check();});check();setInterval(()=>{if(!dash.hidden&&!document.hidden)check();},3000);
