import assert from 'node:assert/strict';
import fs from 'node:fs';
import vm from 'node:vm';
const code=fs.readFileSync(new URL('../discovery.js',import.meta.url),'utf8');
const storage=new Map();
const requests=[];
function load({tag='',referrer='',storageMap=storage}={}){
  const el=()=>({hidden:false,style:{},attrs:{},after(node){node.parentAfter=this},setAttribute(k,v){this.attrs[k]=v},focus(options){this.focused=true;this.focusOptions=options},scrollIntoView(options){this.scrollOptions=options}});
  const aside=el(),yes=el(),no=el(),settings=el(),header=el(),footer=el(),currentChoice=el();
  const root={querySelector:()=>aside,getElementById:id=>id==='yes'?yes:id==='no'?no:currentChoice};
  const host={attachShadow:()=>root};
  let creates=0;
  const document={referrer,createElement(){return creates++===0?host:settings;},querySelector:s=>s==='header'?header:footer};
  const window={};
  vm.runInNewContext(code,{document,window,URL,URLSearchParams,location:{origin:'https://findukbusiness.co.uk',search:tag},sessionStorage:{getItem:k=>storageMap.get(k),setItem:(k,v)=>storageMap.set(k,v)},fetch:(url,options)=>{requests.push({url,...options});return Promise.resolve({ok:true})}});
  return {aside,yes,no,settings,host,header,currentChoice,source:()=>window.findUKDiscovery()};
}
let x=load({tag:'?utm_source=qr'});
assert.equal(x.aside.hidden,false);assert.equal(x.source(),undefined);assert.equal(requests.length,0);
x.no.onclick();assert.equal(x.aside.hidden,true);assert.equal(x.source(),undefined);assert.equal(requests.length,0);
x=load({tag:'?utm_source=facebook'});assert.equal(x.aside.hidden,true);assert.equal(requests.length,0);
assert.equal(x.host.parentAfter,x.header);
x.settings.onclick();assert.equal(x.aside.hidden,false);assert.equal(x.yes.focused,true);
assert.equal(x.host.parentAfter,x.settings);assert.equal(x.settings.attrs['aria-expanded'],'true');
assert.equal(x.currentChoice.textContent,'Current choice: Not allowed');assert.equal(x.yes.focusOptions.preventScroll,true);
assert.equal(x.aside.scrollOptions.block,'nearest');assert.equal(requests.length,0);
x.settings.onclick();assert.equal(x.aside.hidden,true);assert.equal(x.settings.attrs['aria-expanded'],'false');assert.equal(x.settings.focusOptions.preventScroll,true);assert.equal(requests.length,0);
x.settings.onclick();assert.equal(x.aside.hidden,false);
x.yes.onclick();assert.equal(x.source(),'facebook');assert.equal(requests.length,1);assert.equal(x.settings.attrs['aria-expanded'],'false');assert.equal(x.settings.focused,true);
assert.deepEqual(JSON.parse(requests[0].body),{src:'facebook'});
assert.equal(requests[0].credentials,'omit');assert.equal(requests[0].referrerPolicy,'no-referrer');assert.equal(requests[0].method,'POST');
x=load({tag:'?utm_source=qr'});assert.equal(x.source(),'facebook');assert.equal(requests.length,1);
x.settings.onclick();assert.equal(x.no.focused,true);assert.equal(x.currentChoice.textContent,'Current choice: Allowed');x.yes.onclick();assert.equal(requests.length,1);
x.settings.onclick();x.no.onclick();assert.equal(x.source(),undefined);assert.equal(requests.length,1);
x=load();assert.equal(x.aside.hidden,true);assert.equal(x.source(),undefined);assert.equal(requests.length,1);
const cases=[
 ['?utm_source=qr','','qr'],
 ['?utm_source=FACEBOOK','','facebook'],
 ['?utm_source=not-a-source','https://www.google.co.uk/search?q=private','google'],
 ['','https://findukbusiness.co.uk/register.html','unknown'],
 ['','https://unrelated.example/path/private?secret=1','other'],
 ['','https://facebook.com.evil.example/','other'],
 ['?utm_source=__proto__','','unknown'],
 ['?utm_source=constructor','','unknown'],
 ['','invalid URL','unknown'],
 ['','https://mail.google.com/mail/u/0/','email'],
 ['','https://www.instagram.com/p/private','instagram'],
 ['','','unknown']
];
for(const [tag,referrer,expected] of cases){
  const n=requests.length;
  const a=load({tag,referrer,storageMap:new Map()});
  assert.equal(requests.length,n);
  a.yes.onclick();
  assert.equal(a.source(),expected);
  assert.deepEqual(JSON.parse(requests[n].body),{src:expected});
  assert.equal(requests.length,n+1);
}
assert(requests.every(r=>Object.keys(JSON.parse(r.body)).join()==='src' && r.url.endsWith('/rpc/discovery_visit')));
console.log('PASS: optional statistics default, decline/persistence, re-open focus target, opt-in, one event on revisits, withdrawal, source allowlist and 12 referrer/tag cases. Mocked DOM and intercepted fetch; no provider calls.');
