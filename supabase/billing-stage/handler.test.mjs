import test from 'node:test';
import assert from 'node:assert/strict';
import {buildBillingHandler} from './handler.mjs';
const config={livemode:false,monthlyPrice:'price_MONTH',annualPrice:'price_YEAR',
  monthlyLink:'plink_MONTH',annualLink:'plink_YEAR',welcomePromo:'promo_WELCOME'};
const checkout={id:'evt_checkout',created:1797612686,livemode:false,type:'checkout.session.completed',data:{object:{
  object:'checkout.session',livemode:false,currency:'gbp',subscription:'sub_test',invoice:'in_initial',
  id:'cs_test_sample',mode:'subscription',status:'complete',payment_status:'paid',
  client_reference_id:'c0000000-0000-4000-8000-000000000001',payment_link:config.monthlyLink,
  amount_subtotal:199,amount_total:199,discounts:[],
  total_details:{amount_discount:0,amount_tax:0,amount_shipping:0}
}}};
const invoice={id:'evt_invoice',created:1797612686,livemode:false,type:'invoice.paid',data:{object:{
  object:'invoice',livemode:false,currency:'gbp',id:'in_initial',parent:{subscription_details:{subscription:'sub_test'}},
  status:'paid',amount_due:199,amount_paid:199,total:199,subtotal:199,amount_remaining:0,
  billing_reason:'subscription_create',lines:{has_more:false,data:[{quantity:1,currency:'gbp',amount:199,
  parent:{subscription_item_details:{subscription:'sub_test',proration:false}},
  pricing:{price_details:{price:config.monthlyPrice}},period:{start:1797612686,end:1800291086}}]}
}}};
const payments={has_more:false,data:[{object:'invoice_payment',id:'inpay_sample',invoice:'in_initial',
  livemode:false,currency:'gbp',status:'paid',amount_paid:199,payment:{type:'payment_intent',payment_intent:'pi_sample'}}]};
function make(overrides={}){
  const calls=[];
  const handler=buildBillingHandler({config,
    verifySignature:async(raw,sig)=>{calls.push('signature');if(sig!=='signed')throw Error('bad signature');return JSON.parse(raw)},
    fetchInvoicePayments:async(id,mode)=>{calls.push('payments');assert.equal(id,'in_initial');assert.equal(mode,false);return payments},
    commitEvent:async row=>{calls.push(row);return {outcome:'stored'}},...overrides});
  async function send(event=checkout,sig='signed',method='POST'){
    const r=await handler(new Request('https://example.invalid/webhook',{method,
      headers:sig?{'stripe-signature':sig}:{},...(method==='POST'?{body:JSON.stringify(event)}:{})}));
    return {status:r.status,body:await r.json()};
  }
  return {send,calls};
}
test('non-POST and missing signature cannot reach any payment dependency',async()=>{
  const t=make();assert.equal((await t.send(checkout,'signed','GET')).status,405);
  assert.equal((await t.send(checkout,'')).status,400);assert.deepEqual(t.calls,[]);
});
test('invalid signatures never fetch or store anything',async()=>{
  const t=make();assert.equal((await t.send(invoice,'bad')).status,400);assert.deepEqual(t.calls,['signature']);
});
test('wrong environment rejected before any lookup',async()=>{
  const t=make();assert.equal((await t.send({...invoice,livemode:true})).status,403);assert.deepEqual(t.calls,['signature']);
});
test('checked checkout reaches durable storage but does not look up invoice payments',async()=>{
  const t=make();const result=await t.send();assert.equal(result.status,200);assert.equal(result.body.recorded,true);
  assert.equal(t.calls.length,2);assert.equal(t.calls[1].kind,'checkout');
});
test('invoice evidence fetch precedes validated durable commit',async()=>{
  const t=make();const result=await t.send(invoice);assert.equal(result.status,200);
  assert.equal(t.calls[1],'payments');assert.equal(t.calls[2].kind,'initial');
});
test('unrelated event does not touch provider or storage',async()=>{
  const t=make();assert.equal((await t.send({...invoice,type:'invoice.payment_failed'})).body.recorded,false);
  assert.deepEqual(t.calls,['signature']);
});
test('incomplete invoice evidence retries; does not acknowledge success',async()=>{
  const t=make({fetchInvoicePayments:async()=>({has_more:true,data:payments.data})});
  const result=await t.send(invoice);assert.equal(result.status,503);assert.equal(result.body.retry,true);
  assert.deepEqual(t.calls,['signature']);
});
test('missing evidence retries',async()=>{
  const t=make({fetchInvoicePayments:async()=>({has_more:false,data:[]})});
  assert.equal((await t.send(invoice)).status,503);
});
test('provider outage retries',async()=>{
  const t=make({fetchInvoicePayments:async()=>{throw Error('unavailable')}});
  assert.equal((await t.send(invoice)).status,503);
});
test('wrong provider payment proof never commits',async()=>{
  const t=make({fetchInvoicePayments:async()=>({has_more:false,data:[{...payments.data[0],amount_paid:1}]})});
  assert.equal((await t.send(invoice)).body.recorded,false);assert.deepEqual(t.calls,['signature']);
});
test('database failure or ambiguous result requires retry',async()=>{
  const t=make({commitEvent:async()=>{throw Error('database down')}});
  assert.equal((await t.send()).status,503);
  assert.equal((await make({commitEvent:async()=>undefined}).send()).status,503);
});
test('durable duplicate and conflict are acknowledged without reporting new recording',async()=>{
  for(const outcome of ['duplicate','conflict']){
    const result=await make({commitEvent:async()=>({outcome})}).send();
    assert.equal(result.status,200);assert.equal(result.body.recorded,false);assert.equal(result.body[outcome],true);
  }
});
