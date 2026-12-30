const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const source=fs.readFileSync(process.argv[2]||path.join(__dirname,'..','index.html'),'utf8');
const script=[...source.matchAll(/<script(?:\s[^>]*)?>([\s\S]*?)<\/script>/g)].map(x=>x[1]).find(x=>x.includes('function showBatch'));
assert.ok(script);new Function(script);
const part=(a,b)=>{const start=script.indexOf(a),end=script.indexOf(b,start);assert.ok(start>=0&&end>start);return script.slice(start,end)};
const code=[part('function addRoutes(','function milesBetween('),part('function setSaveButton(','favouritesButton.addEventListener'),part('let shown=0;','showBatch();\n}')+'showBatch();'].join('\n');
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
