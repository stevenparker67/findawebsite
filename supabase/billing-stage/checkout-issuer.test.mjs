import test from 'node:test';
import assert from 'node:assert/strict';
import {buildSandboxCheckoutIssuer,SOURCE} from './checkout-issuer.mjs';
import {buildPaymentValidator} from './normalize.mjs';
const now=Date.parse('2026-12-19T13:00:00Z');
const config={livemode:false,monthlyPrice:'price_MONTH',annualPrice:'price_YEAR',monthlyLink:'plink_MONTH',annualLink:'plink_YEAR',welcomePromo:'promo_WELCOME',successUrl:'https://example.invalid/success',cancelUrl:'https://example.invalid/cancel'};
const token='A'.repeat(43);
const offer={offer_id:'ba000000-0000-4000-8000-000000000010',business_id:'ba000000-0000-4000-8000-000000000001',approved:true,
  plan:'monthly',price_id:config.monthlyPrice,promo:false,created_at:'2026-12-19T12:55:00Z',offer_expires_at:'2026-12-19T13:25:00Z',session_expires_at:'2026-12-19T14:55:00Z'};
const sessionFor=p=>({id:'cs_test_sample',livemode:false,mode:'subscription',status:'open',payment_status:'unpaid',
  currency:'gbp',amount_subtotal:p.line_items[0].price===config.annualPrice?1499:199,
  amount_total:p.line_items[0].price===config.annualPrice?1499:p.discounts?99:199,automatic_tax:{enabled:false},
  client_reference_id:p.client_reference_id,metadata:p.metadata,expires_at:p.expires_at,url:'https://checkout.stripe.com/c/pay/cs_test_sample#example'});
function setup(overrides={}){
  const calls=[];
  const issue=buildSandboxCheckoutIssuer({config,now:()=>now,
    resolveOffer:async digest=>{calls.push({digest});return offer},
    createSession:async(p,options)=>{calls.push({params:p,options});return sessionFor(p)},
    bindSession:async binding=>{calls.push({binding});return {bound:true}},...overrides});
  return {issue,calls}
}
test('checkout creation is server-owned and URL follows successful database binding',async()=>{
  const t=setup();const result=await t.issue(token);assert.equal(result.status,'ready');
  assert.equal(t.calls[0].digest.length,64);assert.notEqual(t.calls[0].digest,token);
  assert.equal(t.calls[1].params.client_reference_id,offer.business_id);
  assert.deepEqual(t.calls[1].params.line_items,[{price:config.monthlyPrice,quantity:1}]);
  assert.equal(t.calls[1].params.metadata.billing_source,SOURCE);
  assert.equal(t.calls[1].params.allow_promotion_codes,undefined);
  assert.deepEqual(t.calls[1].params.automatic_tax,{enabled:false});
  assert.deepEqual(t.calls[1].params.adaptive_pricing,{enabled:false});
  assert.deepEqual(t.calls[2].binding,{offer_id:offer.offer_id,session_id:'cs_test_sample'});
});
test('opaque token format is checked before database or Stripe calls',async()=>{
  const t=setup();assert.equal((await t.issue('bad')).status,'invalid');assert.deepEqual(t.calls,[]);
});
for(const [name,change] of [
  ['unapproved business',{approved:false}],['expired offer',{offer_expires_at:'2026-12-19T12:59:00Z'}],
  ['untrusted price',{price_id:'price_OTHER'}],['annual with promo',{plan:'annual',price_id:'price_YEAR',promo:true}],
  ['too-long offer',{offer_expires_at:'2026-12-19T15:00:00Z'}],['bad timestamp',{created_at:'invalid'}],
]){
  test('reject '+name,async()=>{const t=setup({resolveOffer:async()=>({...offer,...change})});assert.equal((await t.issue(token)).status,'invalid');assert.deepEqual(t.calls,[])});
}
test('annual and introductory eligibility are selected by the stored offer only',async()=>{
  for(const o of [{...offer,plan:'annual',price_id:config.annualPrice},{...offer,promo:true}]){
    const t=setup({resolveOffer:async()=>o});assert.equal((await t.issue(token)).status,'ready');
    assert.equal(t.calls[0].params.line_items[0].price,o.price_id);
    assert.deepEqual(t.calls[0].params.discounts,o.promo?[{promotion_code:config.welcomePromo}]:undefined);
  }
});
test('stable retry idempotency key and unchanged Stripe parameters',async()=>{
  const t=setup();await t.issue(token);await t.issue(token);
  assert.deepEqual(t.calls[1],t.calls[4]);
});
test('database outage or unconfirmed binding never releases payment URL',async()=>{
  for(const bindSession of [async()=>{throw Error('offline')},async()=>({bound:false})]){
    await assert.rejects(()=>setup({bindSession}).issue(token));
  }
});
test('unexpected live/mismatched/foreign-host Stripe session cannot be released',async()=>{
  for(const change of [{livemode:true},{client_reference_id:'different'},{url:'https://example.invalid/cs_test_sample'},{status:'complete'},{currency:'usd'},{amount_total:99},{automatic_tax:{enabled:true}}]){
    const t=setup({createSession:async p=>({...sessionFor(p),...change})});await assert.rejects(()=>t.issue(token));assert.equal(t.calls.length,1);
  }
});
test('new server-issued Checkout event normalizes; unmarked unlinked sessions rejected',()=>{
  const validate=buildPaymentValidator(config);
  const event={id:'evt_new',created:1797612686,livemode:false,type:'checkout.session.completed',data:{object:{
    object:'checkout.session',livemode:false,currency:'gbp',subscription:'sub_test',invoice:'in_initial',
    id:'cs_test_sample',payment_link:null,mode:'subscription',status:'complete',payment_status:'paid',
    client_reference_id:offer.business_id,amount_subtotal:199,amount_total:199,discounts:[],
    metadata:{billing_source:SOURCE,billing_price_id:config.monthlyPrice,billing_offer_id:offer.offer_id},
    total_details:{amount_discount:0,amount_tax:0,amount_shipping:0}
  }}};
  assert.equal(validate(event).price_id,config.monthlyPrice);
  event.data.object.metadata.billing_source='unknown';assert.equal(validate(event),null);
});

