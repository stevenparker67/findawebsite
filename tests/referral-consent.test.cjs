const {test} = require('node:test');
const assert = require('node:assert/strict');
const {readFileSync} = require('node:fs');
const {join} = require('node:path');
const {runInNewContext} = require('node:vm');
const script = readFileSync(join(__dirname,'../discovery.js'),'utf8');
const key='fuk.discovery.v1';

function open({url='https://findukbusiness.co.uk/',referrer='',storage=new Map(),blocked=false}={}) {
  const requests=[];
  const node=()=>({style:{},after(){},focus(){},scrollIntoView(){}});
  const yes=node(),no=node(),aside=node(),settings=node(),host=node();
  const shadow={querySelector:()=>aside,getElementById:id=>({yes,no}[id])};
  host.attachShadow=()=>shadow;
  let created=0;
  const document={referrer,createElement:()=>created++===0?host:settings,querySelector:()=>node()};
  const sessionStorage={
    getItem:k=>{if(blocked)throw Error('storage disabled');return storage.get(k)??null},
    setItem:(k,v)=>{if(blocked)throw Error('storage disabled');storage.set(k,v)}
  };
  const window={};
  runInNewContext(script,{document,window,sessionStorage,location:new URL(url),URL,URLSearchParams,
    fetch:(url,options)=>{requests.push({url,...options});return Promise.resolve({ok:true})}});
  return {requests,aside,yes:()=>yes.onclick(),no:()=>no.onclick(),settings:()=>settings.onclick(),
    source:()=>window.findUKDiscovery(),storage};
}
function body(request){return JSON.parse(request.body)}

test('no requests or application source before opt-in',()=>{
 const p=open({url:'https://findukbusiness.co.uk/?utm_source=facebook'});
 assert.equal(p.aside.hidden,false);
 assert.equal(p.source(),undefined);
 assert.equal(p.requests.length,0);
 assert.equal(p.storage.has(key),false);
});
test('decline persists across pages and never attributes applications',()=>{
 const first=open();first.no();
 const next=open({storage:first.storage,url:'https://findukbusiness.co.uk/register.html'});
 assert.equal(next.aside.hidden,true);
 assert.equal(next.source(),undefined);
 assert.equal(first.requests.length+next.requests.length,0);
});
test('consent sends a single allowlisted source without full URLs or credentials',()=>{
 const p=open({url:'https://findukbusiness.co.uk/?utm_source=FACEBOOK&email=private%40example.org',
 referrer:'https://example.org/private?details=secret'});
 p.yes();p.yes();
 assert.equal(p.requests.length,1);
 assert.deepEqual(body(p.requests[0]),{src:'facebook'});
 assert.equal(p.requests[0].method,'POST');
 assert.equal(p.requests[0].referrerPolicy,'no-referrer');
 assert.equal(p.requests[0].credentials,'omit');
 assert.equal(p.source(),'facebook');
});
test('consent retains the original source across same-tab navigation',()=>{
 const first=open({url:'https://findukbusiness.co.uk/?utm_source=qr'});first.yes();
 const next=open({storage:first.storage,url:'https://findukbusiness.co.uk/register.html?utm_source=google'});
 assert.equal(next.source(),'qr');
 assert.equal(next.aside.hidden,true);
 assert.equal(next.requests.length,0);
});
test('revoking consent stops future attribution',()=>{
 const first=open({url:'https://findukbusiness.co.uk/?utm_source=qr'});first.yes();first.settings();
 assert.equal(first.aside.hidden,false);
 first.no();assert.equal(first.source(),undefined);
 const next=open({storage:first.storage});
 assert.equal(next.source(),undefined);
 assert.equal(next.requests.length,0);
});
test('unknown campaign strings cannot leak personal information',()=>{
 const p=open({url:'https://findukbusiness.co.uk/?utm_source=private%40example.org'});
 p.yes();assert.deepEqual(body(p.requests[0]),{src:'unknown'});
});
test('referrer classification matches genuine domains, not lookalikes',()=>{
 for(const [referrer,expected] of [
  ['https://l.facebook.com/private?email=secret','facebook'],
  ['https://facebook.com.attacker.example/private','other'],
  ['https://mail.google.com/mail/u/0','email'],
  ['https://findukbusiness.co.uk/register.html','unknown']]){
  const p=open({referrer});p.yes();assert.deepEqual(body(p.requests[0]),{src:expected});
 }
});
test('invalid saved state is ignored and blocked storage does not prevent opting out',()=>{
 const p=open({storage:new Map([[key,'private@example.org']])});
 assert.equal(p.source(),undefined);assert.equal(p.aside.hidden,false);
 const blocked=open({blocked:true});blocked.no();assert.equal(blocked.requests.length,0);
 assert.equal(blocked.source(),undefined);
});
