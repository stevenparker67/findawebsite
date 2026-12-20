// Server-side test adapter only. Never accept quote fields directly from public forms.
import assert from 'node:assert/strict'
export function sandboxCheckout(q){
 assert.equal(q.sandbox,true)
 assert.match(q.id,/^sandbox-[a-z0-9-]{1,80}$/)
 assert.equal(q.ownershipChecked,true)
 assert.equal(q.coverageChecked,true)
 assert.equal(q.relationshipsChecked,true)
 assert.ok(Array.isArray(q.towns)&&q.towns.length)
 const towns=q.towns.map(t=>t.normalize('NFKC').trim().toLowerCase().replace(/\s+/g,' '))
 assert.ok(towns.every(Boolean)&&new Set(towns).size===towns.length)
 assert.ok(Number.isSafeInteger(q.pence)&&q.pence>=30&&q.pence<=99999999)
 const metadata={purpose:'sandbox_corporate_fixture',quote:q.id}
 return {mode:'subscription',client_reference_id:q.id,success_url:'https://findukbusiness.co.uk/',cancel_url:'https://findukbusiness.co.uk/register.html',
 metadata,subscription_data:{metadata},line_items:[{quantity:1,price_data:{currency:'gbp',unit_amount:q.pence,recurring:{interval:'month'},
 product_data:{name:'Sandbox only • Corporate advertising test • '+towns.length+(towns.length===1?' town':' towns')}}}]}
}
// Inspect an expanded Stripe response. Never grant approval or update a listing here.
export function checkSandboxSession(q,session,expectedSessionId){
 const expected=sandboxCheckout(q)
 assert.match(expectedSessionId,/^cs_test_/)
 assert.equal(session.id,expectedSessionId)
 assert.equal(session.livemode,false)
 assert.equal(session.mode,expected.mode)
 assert.equal(session.client_reference_id,q.id)
 assert.equal(session.metadata.quote,q.id)
 assert.equal(session.metadata.purpose,expected.metadata.purpose)
 assert.equal(session.currency,'gbp')
 assert.equal(session.amount_total,q.pence)
 assert.equal(session.line_items.has_more,false)
 assert.equal(session.line_items.data.length,1)
 const item=session.line_items.data[0]
 assert.equal(item.quantity,1)
 assert.equal(item.price.currency,'gbp')
 assert.equal(item.price.unit_amount,q.pence)
 assert.equal(item.price.recurring.interval,'month')
 assert.equal(item.price.recurring.interval_count,1)
 return {paid:session.payment_status==='paid'&&session.status==='complete',approved:false}
}
