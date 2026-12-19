import test from 'node:test';
import assert from 'node:assert/strict';
import {buildPaymentValidator,matchInitialPayment,matchRenewal} from './normalize.mjs';
const cfg={livemode:false,monthlyPrice:'price_MONTH',annualPrice:'price_YEAR',
  monthlyLink:'plink_MONTH',annualLink:'plink_YEAR',welcomePromo:'promo_WELCOME'};
const rawValidator=buildPaymentValidator(cfg);
const start=1797612686,end=1800291086;
const bid='c0000000-0000-4000-8000-000000000001';
function checkout({annual=false,promo=false,live=false}={}){
  const amount=annual?1499:199;
  return {id:'evt_checkout',created:start,livemode:live,type:'checkout.session.completed',data:{object:{
    object:'checkout.session',livemode:live,currency:'gbp',subscription:'sub_test',
    invoice:'in_initial',id:live?'cs_live_sample':'cs_test_sample',mode:'subscription',status:'complete',
    payment_status:'paid',client_reference_id:bid,payment_link:annual?cfg.annualLink:cfg.monthlyLink,
    amount_subtotal:amount,amount_total:amount-(promo?100:0),
    discounts:promo?[{promotion_code:cfg.welcomePromo}]:[],
    total_details:{amount_discount:promo?100:0,amount_tax:0,amount_shipping:0}
  }}};
}
function invoice({annual=false,promo=false,renewal=false,live=false}={}){
  const amount=annual?1499:199,paid=amount-(promo?100:0);
  const from=renewal?end:start;
  const until=from+(annual?365:31)*86400;
  return {id:renewal?'evt_renewal':'evt_invoice',created:from,livemode:live,type:'invoice.paid',data:{object:{
    object:'invoice',livemode:live,currency:'gbp',id:renewal?'in_renewal':'in_initial',
    parent:{subscription_details:{subscription:'sub_test'}},
    status:'paid',paid_out_of_band:false,amount_due:paid,amount_paid:paid,total:paid,subtotal:amount,
    amount_remaining:0,billing_reason:renewal?'subscription_cycle':'subscription_create',
    lines:{has_more:false,data:[{quantity:1,currency:'gbp',amount,
      parent:{subscription_item_details:{subscription:'sub_test',proration:false}},
      pricing:{price_details:{price:annual?cfg.annualPrice:cfg.monthlyPrice}},
      period:{start:from,end:until}
    }]}
  }}};
}
function paymentEvidence(event){
  const o=event.data.object;
  return {has_more:false,data:[{object:'invoice_payment',id:'inpay_test',invoice:o.id,
    livemode:o.livemode,currency:'gbp',status:'paid',amount_paid:o.amount_paid,
    payment:{type:'payment_intent',payment_intent:'pi_test'}}]};
}
function validator(event){return rawValidator(event,paymentEvidence(event))}
function reject(name,base,mutate){
  test(name,()=>{const event=base();mutate(event.data.object,event);assert.equal(validator(event),null)});
}
test('requires complete, unambiguous allowlist',()=>{
  assert.throws(()=>buildPaymentValidator({}));
  assert.throws(()=>buildPaymentValidator({...cfg,annualPrice:cfg.monthlyPrice}));
  assert.throws(()=>buildPaymentValidator({...cfg,annualLink:cfg.monthlyLink}));
});
for(const opts of [{},{promo:true},{annual:true}]){
  test('verified checkout and paid initial invoice match '+JSON.stringify(opts),()=>{
    const c=validator(checkout(opts)),i=validator(invoice(opts));
    assert.ok(c);assert.ok(i);
    const a=matchInitialPayment(c,i);assert.ok(a);assert.equal(a.business_id,bid);
    assert.equal(a.amount,opts.annual?1499:opts.promo?99:199);
  });
}
test('verified renewal extends existing association only',()=>{
  const a=matchInitialPayment(validator(checkout()),validator(invoice()));
  const r=validator(invoice({renewal:true}));assert.ok(r);
  assert.ok(matchRenewal(a,r));assert.equal(matchRenewal(null,r),null);
  assert.equal(matchRenewal(a,{...r,subscription_id:'sub_other'}),null);
  assert.equal(matchRenewal(a,{...r,price_id:cfg.annualPrice}),null);
  assert.equal(matchRenewal(a,{...r,starts_at:a.starts_at}),null);
});
test('payment link cannot be matched to someone else invoice, plan, amount or environment',()=>{
  const c=validator(checkout()),i=validator(invoice());
  for(const [key,value] of Object.entries({invoice_id:'in_other',subscription_id:'sub_other',price_id:cfg.annualPrice,amount:99,livemode:true}))
    assert.equal(matchInitialPayment(c,{...i,[key]:value}),null);
  assert.equal(matchInitialPayment(c,null),null);
});
test('explicit live validator rejects test events and accepts same isolated event structure in live mode',()=>{
  const rawLive=buildPaymentValidator({...cfg,livemode:true});
  const live=e=>rawLive(e,paymentEvidence(e));
  assert.equal(live(checkout()),null);assert.equal(live(invoice()),null);
  assert.ok(matchInitialPayment(live(checkout({live:true})),live(invoice({live:true}))));
});
reject('unknown checkout link',checkout,o=>o.payment_link='plink_OTHER');
reject('unpaid checkout',checkout,o=>o.payment_status='unpaid');
reject('invalid business UUID',checkout,o=>o.client_reference_id='invalid');
reject('wrong currency',checkout,o=>o.currency='usd');
reject('wrong environment',checkout,(o,e)=>e.livemode=true);
reject('wrong session mode',checkout,o=>o.id='cs_live_wrong');
reject('missing invoice ID',checkout,o=>delete o.invoice);
reject('bogus promotion',()=>checkout({promo:true}),o=>o.discounts[0].promotion_code='promo_OTHER');
reject('annual promo not offered',()=>checkout({annual:true,promo:true}),()=>{});
reject('unexpected amount',checkout,o=>o.amount_total=1);
reject('unexpected tax',checkout,o=>o.total_details.amount_tax=1);
reject('unpaid invoice',invoice,o=>o.status='open');
reject('failed invoice',invoice,(o,e)=>e.type='invoice.payment_failed');
reject('off-platform settlement',invoice,o=>o.paid_out_of_band=true);
reject('partial payment',invoice,o=>o.amount_remaining=1);
reject('multi-line invoice',invoice,o=>o.lines.data.push({...o.lines.data[0]}));
reject('truncated invoice',invoice,o=>o.lines.has_more=true);
reject('unknown price',invoice,o=>o.lines.data[0].pricing.price_details.price='price_OTHER');
reject('unexpected quantity',invoice,o=>o.lines.data[0].quantity=2);
reject('proration',invoice,o=>o.lines.data[0].parent.subscription_item_details.proration=true);
reject('invoice links different subscription',invoice,o=>o.lines.data[0].parent.subscription_item_details.subscription='sub_OTHER');
reject('non-subscription period invoice',invoice,o=>o.billing_reason='subscription_update');
reject('promo not permitted on renewal',()=>invoice({promo:true,renewal:true}),()=>{});
reject('annual promo invoice not permitted',()=>invoice({promo:true,annual:true}),()=>{});
reject('backwards dates',invoice,o=>o.lines.data[0].period.end=o.lines.data[0].period.start-1);
reject('excess payment period',invoice,o=>o.lines.data[0].period.end+=365*86400);
test('invoice event without provider payment evidence is rejected',()=>assert.equal(rawValidator(invoice()),null));
for(const [name,mutate] of [
  ['wrong invoice',x=>x.data[0].invoice='in_other'],
  ['wrong environment',x=>x.data[0].livemode=true],
  ['wrong amount',x=>x.data[0].amount_paid=1],
  ['open payment',x=>x.data[0].status='open'],
  ['external payment record',x=>x.data[0].payment={type:'payment_record'}],
  ['truncated payment list',x=>x.has_more=true],
  ['duplicate paid payments',x=>x.data.push({...x.data[0]})],
]){
  test('reject evidence: '+name,()=>{
    const e=invoice(),evidence=paymentEvidence(e);mutate(evidence);
    assert.equal(rawValidator(e,evidence),null);
  });
}
test('modern invoice without paid_out_of_band is accepted only with Stripe payment evidence',()=>{
  const e=invoice();delete e.data.object.paid_out_of_band;
  assert.ok(validator(e));assert.equal(rawValidator(e),null);
});
test('real-shaped recurring invoice (synthetic IDs, dates and payload fields) normalizes line period rather than invoice header',()=>{
  const e=invoice({renewal:true});
  e.data.object.period_start=start;e.data.object.period_end=end;
  const row=validator(e);
  assert.equal(row.kind,'renewal');assert.equal(row.amount,199);
  assert.equal(row.starts_at,new Date(end*1000).toISOString());
});
