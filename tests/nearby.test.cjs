const fs=require('node:fs'),vm=require('node:vm'),test=require('node:test'),assert=require('node:assert/strict');
const html=fs.readFileSync('index.html','utf8');
const section=(a,b)=>{const i=html.indexOf(a),j=html.indexOf(b,i);assert(i>=0&&j>i);return html.slice(i,j)};
const code=html.split('<script>')[1].split('</script>')[0];
new vm.Script(code);
const window={};
vm.runInNewContext(fs.readFileSync('service-areas.js','utf8'),{window});
const source=section('function milesBetween','let directoryLocationVersion')+
  section('function isOnlineBusiness','const sportsPanel')+section('const rotations=', 'function recordWebsiteClick')+
  section('async function searchBusinesses','  updateMap(matches);')+
  'return matches.map(b=>b.id)};searchBusinesses';
const shop=(id,miles,location='Orpington',category='Bakery')=>({id,business_name:id,category,description:'',location,business_type:'physical',map_latitude:51.5+miles/69.1,map_longitude:0});
const mobile={...shop('van',30,'Dartford, South East London'),business_type:'mobile'};
const online={...shop('web',30,'UK Online'),business_type:'online'};
async function run(rows,{choice='nearby',town='Orpington',keyword='bakery',gps=true,saved=false}={}){
 const elements={};
 const get=id=>elements[id]??={value:'',setAttribute(){},replaceChildren(){}};
 get('nearby-radius').value=choice;get('keyword').value=keyword;get('location').value=town;
 const search=vm.runInNewContext(source,{window,document:{getElementById:get},visitorPosition:gps?{latitude:51.5,longitude:0}:null,
 favourites:['far','near'],refreshFavouriteControls(){},resetViews(){},photoObserver:null,searchVersion:0,
 db:{},fetchDirectoryRows:async()=>rows,selectedCategory:'',selectedShopping:'',selectedMotoring:'',sportSelect:{value:''}});
 const ids=Array.from(await search(saved));return {ids,note:get('nearby-note').textContent};
}
test('closest across town border, no distant same-town result',async()=>{
 const {ids,note}=await run([shop('far',3),shop('middle',.8),shop('near',.2,'Petts Wood')]);
 assert.deepEqual(ids,['near','middle']);assert.match(note,/within 1 mile/);
});
test('mobile and online do not block widening',async()=>{
 const {ids,note}=await run([online,mobile,shop('two',1.6),shop('far',4)]);
 assert.equal(ids[0],'two');assert.deepEqual(ids.sort(),['two','van','web']);assert.match(note,/Widened to 2 miles/);
});
test('mobile matches declared region only',async()=>{
 for(const town of ['','Leeds'])assert.deepEqual((await run([mobile,online],{town})).ids,['web']);
 assert.deepEqual((await run([mobile],{town:"St Paul's Cray"})).ids,['van']);
});
test('stops at 25 miles, ignores missing coordinates',async()=>{
 const r=await run([{...shop('bad',0),map_latitude:null},shop('far',26)]);
 assert.deepEqual(r.ids,[]);assert.match(r.note,/25 miles/);
});
test('explicit distance never silently widened',async()=>{
 assert.deepEqual((await run([shop('far',3)],{choice:'1'})).ids,[]);
});
test('town-only, no location access, and favourites retain previous rules',async()=>{
 const rows=[shop('far',3),shop('near',.1,'Petts Wood')];
 assert.deepEqual((await run(rows,{gps:false})).ids,['far']);
 assert.deepEqual((await run(rows,{saved:true})).ids,['far','near']);
});
test('barber and garage keyword starting distances',async()=>{
 for(const [keyword,miles] of [['barber',2],['garage',5]]){
 const r=await run([shop('a',.2,'Orpington',keyword),shop('b',miles-.1,'Orpington',keyword)],{keyword});
 assert.deepEqual(r.ids,['a','b']);assert.match(r.note,new RegExp('within '+miles+' miles'));
 }
});
test('fixed mileage crosses town borders, stays exact and respects service areas',async()=>{
 const rows=[shop('far',2),shop('near',.4,'Petts Wood'),mobile,online];
 for(const [choice,want] of [['0.5',['near']],['1',['near']],['5',['near','far']]]){
  const {ids}=await run(rows,{choice});
  assert.deepEqual(ids.filter(id=>!['van','web'].includes(id)),want);
  assert.ok(ids.includes('web'));
 }
 assert.deepEqual((await run(rows.slice(0,2),{choice:''})).ids,['far']);
 assert.deepEqual((await run([mobile],{choice:'5',town:'Leeds'})).ids,[]);
});
