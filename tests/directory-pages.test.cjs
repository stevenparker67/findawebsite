const {readFileSync}=require('node:fs');
const {runInNewContext}=require('node:vm');
const assert=require('node:assert/strict');
const test=require('node:test');
const html=readFileSync(process.argv[2]||'index.html','utf8');
const block=html.slice(html.indexOf('const DIRECTORY_PAGE_SIZE='),html.indexOf('async function searchBusinesses('));
const fetchRows=runInNewContext(block+'\nfetchDirectoryRows');
const makeId=i=>'80000000-0000-4000-8000-'+String(i).padStart(12,'0');
const rows=Array.from({length:1207},(_,i)=>({id:makeId(i),approved:i!==3,visible:i!==1205}));
function fake({cap=333,returnCount=true,failAfter=Infinity,repeat=false,gate=null}={}){
 const calls=[];
 return {calls,from(table){assert.equal(table,'businesses');return {select(fields,options={}){
  let cursor=null,limit=0,ids=null,approved=false,ordered=false;
  assert(!fields.includes('email'));assert(!fields.includes('photo_jpeg'));
  const q={
   eq(k,v){assert.equal(k,'approved');assert.equal(v,true);approved=true;return q},
   order(k,opts){assert.equal(k,'id');assert.equal(opts.ascending,true);ordered=true;return q},
   limit(n){limit=n;return q},
   in(k,v){assert.equal(k,'id');ids=v;return q},
   gt(k,v){assert.equal(k,'id');cursor=v;return q},
   then(resolve,reject){return Promise.resolve().then(async()=>{
    assert(approved&&ordered&&limit===500);
    calls.push({cursor,ids,count:options.count});
    if(gate)await gate();
    if(calls.length>failAfter)return {data:null,error:{message:'page failed'}};
    let matching=rows.filter(r=>r.approved&&r.visible&&(!ids||ids.includes(r.id))&&(!cursor||repeat||r.id>cursor));
    return {data:matching.slice(0,Math.min(limit,cap)),count:returnCount&&options.count==='exact'?matching.length:null};
   }).then(resolve,reject)}
  };return q;
 }}}};
}
test('returns all 1,205 visible listings across four server-limited pages',async()=>{
 const client=fake();const result=await fetchRows(client,null,()=>true);
 assert.equal(result.length,1205);assert.equal(result.at(-1).id,makeId(1206));
 assert.equal(new Set(result.map(r=>r.id)).size,result.length);
 assert(!result.some(r=>r.id===makeId(1205)||r.id===makeId(3)));
 assert.equal(client.calls.length,4);assert.equal(client.calls[0].count,'exact');
 assert(client.calls.slice(1).every(c=>c.count===undefined));
});
test('small favourite set uses one request and skips hidden listings',async()=>{
 const c=fake();const result=await fetchRows(c,[makeId(1),makeId(1205),makeId(1206)],()=>true);
 assert.equal(result.length,2);assert.equal(c.calls.length,1);
 assert.deepEqual([...result.map(r=>r.id)],[makeId(1),makeId(1206)]);
});
test('missing count uses an empty final page rather than truncating',async()=>{
 const c=fake({cap:125,returnCount:false});const result=await fetchRows(c,null,()=>true);
 assert.equal(result.length,1205);assert.equal(c.calls.length,11);
});
test('later page failure rejects entire query rather than showing partial results',async()=>{
 const c=fake({failAfter:1});await assert.rejects(fetchRows(c,null,()=>true),/page unavailable/);
});
test('invalid repeated cursor blocks infinite paging',async()=>{
 const c=fake({repeat:true});await assert.rejects(fetchRows(c,null,()=>true),/order invalid/);
 assert.equal(c.calls.length,2);
});
test('superseded search stops after the in-flight request',async()=>{
 let current=true;const c=fake({gate:async()=>{current=false}});
 assert.equal(await fetchRows(c,null,()=>current),null);assert.equal(c.calls.length,1);
});
