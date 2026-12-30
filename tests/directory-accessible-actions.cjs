const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const source=fs.readFileSync(process.argv[2]||path.join(__dirname,'..','index.html'),'utf8');
const script=[...source.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/g)].map(x=>x[1]).find(x=>x.includes('function showBatch'));
assert.ok(script);new Function(script);
const part=(a,b)=>{const start=script.indexOf(a),end=script.indexOf(b,start);assert.ok(start>=0&&end>start);return script.slice(start,end)};
const code=[part('function addRoutes(','function milesBetween('),part('function setSaveButton(','favouritesButton.addEventListener'),part('let shown=0;','showBatch();\nrevealSearchResults();')+'showBatch();'].join('\n');
class Node {
 constructor(tag){this.tagName=tag;this.children=[];this.attributes={};this.dataset={};this.style={};this._text='';}
 set textContent(v){this._text=v} get textContent(){return this._text}
 setAttribute(k,v){this.attributes[k]=String(v)} getAttribute(k){return this.attributes[k]??null}
 appendChild(n){this.children.push(n);n.parent=this;return n} append(...nodes){nodes.forEach(n=>this.appendChild(n))}
 addEventListener(k,v){this[k]=v} remove(){this.parent.children.splice(this.parent.children.indexOf(this),1)}
 get previousElementSibling(){return this.parent.children[this.parent.children.indexOf(this)-1]}
 get nextElementSibling(){return this.parent.children[this.parent.children.indexOf(this)+1]}
 focus(){document.activeElement=this}
}
const results=new Node('div');
global.document={createElement:t=>new Node(t),activeElement:null};
const matches=Array.from({length:6},(_,i)=>({id:'id'+i,name:'Example Business '+(i+1),category:'Builder',description:'Fixture only',location:'Kent',website:'https://example.invalid/'+i,business_type:'physical',map_latitude:51.2,map_longitude:0.3,public_phone:'01234567890'}));
let favourites=[];const favouriteLimit=100,savedOnly=false,visitorPosition=null,photoObserver=null,viewObserver=null,viewedListings=new Set();
const countTap=()=>{},recordWebsiteClick=()=>{},validListingId=()=>true,persistFavourites=()=>{},refreshFavouriteControls=()=>{};
eval(code);
const nodes=(n)=>[n,...n.children.flatMap(nodes)];
const named=(s)=>nodes(results).find(n=>n.getAttribute('aria-label')===s);
assert.equal(named('Example Business 1').tagName,'article');
for(let i=1;i<=5;i++){
  const name='Example Business '+i;
  assert.equal(named('Visit website for '+name+' (opens in a new tab)').href,'https://example.invalid/'+(i-1));
  assert.equal(named('Call business: '+name).href,'tel:01234567890');
  for (const label of ['Drive','Walk','Public transport']) assert.ok(named(label+' to '+name+' in Google Maps (opens externally)'));
  const button=named('Save favourite: '+name);
  assert.equal(button.getAttribute('aria-pressed'),'false');button.click();
  assert.equal(named('Remove favourite: '+name),button);assert.equal(button.getAttribute('aria-pressed'),'true');button.click();
  assert.equal(named('Save favourite: '+name),button);assert.equal(button.getAttribute('aria-pressed'),'false');
}
results.children.at(-1).onclick();assert.equal(document.activeElement.getAttribute('aria-label'),'Example Business 6');
assert.equal(document.activeElement.tagName,'article');
console.log('PASS: five sets of distinct action names, preserved website/telephone targets, favourite states and focus after Show more; DOM fixture, not a real screen reader.');

// Exercise the actual result-reveal helper without a real assistive technology.
const revealBody=part('  const searchOrigin = document.activeElement;','  savedOnly=favouriteMode===true;');
const makeReveal=new Function('revealResults',revealBody+'return revealSearchResults;');
const origin=new Node('input'),other=new Node('button'),status=new Node('p');
let scrolled=false;status.scrollIntoView=options=>{assert.equal(options.block,'start');scrolled=true};document.getElementById=id=>{assert.equal(id,'result-count');return status};document.body=new Node('body');document.activeElement=origin;
makeReveal(true)();assert.equal(document.activeElement,status);assert.ok(scrolled);
scrolled=false;document.activeElement=origin;const delayed=makeReveal(true);document.activeElement=other;delayed();assert.equal(document.activeElement,other);assert.equal(scrolled,false);
document.activeElement=origin;makeReveal(false)();assert.equal(document.activeElement,origin);assert.equal(scrolled,false);
console.log('PASS: explicit search reveals and focuses results; unrelated/background searches and changed focus do not interrupt the user.');

// Mobile native Search submission dismisses the active input synchronously, before network work.
assert.match(source, /<form id="directory-search-form" role="search"/);
assert.match(source, /<button type="submit" id="search-directory"/);
const submitBody=part('document.getElementById("directory-search-form").addEventListener','document.getElementById("result-count").textContent = "Choose a category');
const keyword=new Node('input'),location=new Node('input'),button=new Node('button'),form=new Node('form');
keyword.blur=location.blur=()=>{document.activeElement=document.body};
document.getElementById=id=>({'directory-search-form':form,keyword,location}[id]);
let initiatedAt,prevented;
new Function('document','searchBusinesses',submitBody)(document,(f,r)=>{assert.equal(f,false);assert.equal(r,true);initiatedAt=document.activeElement});
for(const target of [keyword,location,button]){document.activeElement=target;prevented=false;form.submit({preventDefault(){prevented=true}});assert.ok(prevented);assert.equal(initiatedAt,target===button?button:document.body);}
console.log('PASS: native search form dismisses active search input before starting asynchronous search, without blurring the button.');
