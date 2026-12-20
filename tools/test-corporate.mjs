import {sandboxCheckout,checkSandboxSession} from './corporate-sandbox.mjs'
import {readFileSync} from 'node:fs'
import assert from 'node:assert/strict'
const q={sandbox:true,id:'sandbox-test',ownershipChecked:true,coverageChecked:true,relationshipsChecked:true,towns:['A','B','C'],pence:2500}
const spec=sandboxCheckout(q)
const fixture={id:'cs_test_fixture',mode:spec.mode,metadata:spec.metadata,livemode:false,client_reference_id:q.id,currency:'gbp',amount_total:2500,line_items:{has_more:false,data:[{quantity:1,price:{currency:'gbp',unit_amount:2500,recurring:{interval:'month',interval_count:1}}}]},status:'open',payment_status:'unpaid'}
for(const patch of [{towns:['A',' a ']},{sandbox:false},{coverageChecked:false},{ownershipChecked:false},{relationshipsChecked:false},{pence:0},{pence:1.5}])assert.throws(()=>sandboxCheckout({...q,...patch}))
for(const patch of [{livemode:true},{amount_total:1},{currency:'usd'},{client_reference_id:'other'}])assert.throws(()=>checkSandboxSession(q,{...fixture,...patch},fixture.id))
assert.deepEqual(checkSandboxSession(q,fixture,fixture.id),{paid:false,approved:false})
assert.deepEqual(checkSandboxSession(q,{...fixture,payment_status:'paid',status:'complete'},fixture.id),{paid:true,approved:false})
const html=readFileSync('index.html','utf8')
const script=html.slice(html.indexOf('function spreadBranches('),html.indexOf('function recordWebsiteClick('))
const rotate=Function('const rotations=new Map(),isOnlineBusiness=()=>false;'+script+';return rotateMatches')()
const rows=Array.from({length:36},(_,id)=>({id,name:'Chain',website:'https://www.example.org/'+id,category:'Local',location:'Kent'}))
rows.push({id:36,name:'Other',website:'https://example.org/other',category:'Local',location:'Kent'})
for(let i=0;i<37;i++){
 rotate(rows,'','kent',v=>v.toLowerCase(),'test')
 assert.equal(new Set(rows.slice(0,2).map(r=>r.name)).size,2)
 assert.equal(new Set(rows.map(r=>r.id)).size,37)
}
rotate(rows,'other','kent',v=>v.toLowerCase(),'exact')
assert.equal(rows[0].name,'Other')
console.log('PASS sandbox quotes, session validation, 36 branches and one other business')
