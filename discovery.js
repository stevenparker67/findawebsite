(() => {
'use strict';
const labels = {"google":"Google","bing":"Bing","facebook":"Facebook","instagram":"Instagram","linkedin":"LinkedIn","tiktok":"TikTok","x":"X","youtube":"YouTube","whatsapp":"WhatsApp","chatgpt":"ChatGPT","github":"GitHub","email":"Email","qr":"QR code","other":"Other websites","unknown":"Direct or unknown"};
const storageKey='fuk.discovery.v1';
const allowed=k=>Object.prototype.hasOwnProperty.call(labels,k);
function source(){
 const tag=(new URLSearchParams(location.search).get('utm_source')||'').trim().toLowerCase();
 if(allowed(tag))return tag;
 if(!document.referrer)return 'unknown';
 try{
  const u=new URL(document.referrer);
  if(u.origin===location.origin)return 'unknown';
  const domains={
   google:['google.com','google.co.uk','google.ie','google.co.in','google.de','google.fr','google.es','google.co.za'],
   facebook:['facebook.com','fb.com'],instagram:['instagram.com'],bing:['bing.com'],
   linkedin:['linkedin.com','lnkd.in'],tiktok:['tiktok.com'],x:['x.com','twitter.com','t.co'],
   youtube:['youtube.com','youtu.be'],whatsapp:['whatsapp.com','wa.me'],chatgpt:['chatgpt.com','chat.openai.com'],
   github:['github.com','github.io'],email:['mail.google.com','outlook.live.com','outlook.office.com','mail.yahoo.com']
  };
  for(const [k,hosts] of Object.entries(domains).reverse()){
   if(hosts.some(h=>u.hostname===h||u.hostname.endsWith('.'+h)))return k;
  }
  return 'other';
 }catch{return 'unknown'}
}
let state='';
try{state=sessionStorage.getItem(storageKey)||''}catch{}
if(!allowed(state)&&state!=='no')state='';
const host=document.createElement('div');
const root=host.attachShadow({mode:'open'});
root.innerHTML=`<style>
:host{display:block;background:#eef8f5;color:#102c42;font:15px/1.4 system-ui,sans-serif}
aside{max-width:940px;margin:auto;display:flex;align-items:center;gap:10px;padding:12px 16px;flex-wrap:wrap}
aside[hidden]{display:none}p{margin:0;flex:1 1 310px}a{color:#09594e}
button{border:1px solid #176559;color:#12483e;background:white;border-radius:9px;font:600 15px system-ui;padding:10px 14px;min-height:44px;cursor:pointer}
button:hover{background:#d9eee8}button:focus-visible{outline:3px solid #16558c}
</style><aside aria-label="Optional visit statistics"><p>May we count how you found us and whether you apply? We keep your choice and source in this tab and save group totals only. <a href="privacy.html#discovery">Details</a></p><button type="button" id="yes">Allow</button><button type="button" id="no">No thanks</button></aside>`;
const box=root.querySelector('aside');
const settings=document.createElement('button');
settings.type='button';settings.textContent='Visit statistics settings';
settings.style.cssText='display:block;margin:12px auto;padding:10px 16px;min-height:44px;background:white;color:#12483e;border:1px solid #176559;border-radius:10px;width:auto;font-size:15px;cursor:pointer';
document.querySelector('header').after(host);
document.querySelector('footer').after(settings);
box.hidden=!!state;
function choose(yes){
 const count=yes&&!allowed(state);
 state=yes?(count?source():state):'no';
 try{sessionStorage.setItem(storageKey,state)}catch{}
 box.hidden=true;
 if(count)fetch('https://ogjavfzcfihsmghxchxi.supabase.co/rest/v1/rpc/discovery_visit',{
 method:'POST',body:JSON.stringify({src:state}),headers:{apikey:'sb_publishable_95QFqDHmEn2tDFscVXnIUA_vk2GzmaA','Content-Type':'application/json'},
 referrerPolicy:'no-referrer',credentials:'omit',keepalive:true
 }).catch(()=>{});
}
root.getElementById('yes').onclick=()=>choose(true);
root.getElementById('no').onclick=()=>choose(false);
settings.onclick=()=>{box.hidden=false;box.scrollIntoView({block:'center'});root.getElementById(allowed(state)?'no':'yes').focus()};
window.findUKDiscovery=()=>allowed(state)?state:undefined;
})();