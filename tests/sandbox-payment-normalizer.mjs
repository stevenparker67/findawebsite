// Regression snapshot of the sandbox period normalizer inspected 2026-12-19.
// Stripe identifiers are deliberately replaced with synthetic values; no credentials or live calls.
// Keep this snapshot in sync with normalize.mjs when changing the deployed sandbox probe.
import assert from 'node:assert/strict';
// Only verified test events reach storage. The bridge never updates live listings.
const monthly='price_QA_monthly', yearly='price_QA_yearly';
function periodInput(event){
 const o=event.data.object;
 if(event.livemode!==false||o.livemode!==false||o.currency!=='gbp')return null;
 const getId=v=>typeof v==='string'?v:v?.id;
 const subscription_id=getId(o.subscription??o.parent?.subscription_details?.subscription);
 if(!subscription_id?.startsWith('sub_'))return null;
 const base={event_id:event.id,subscription_id};
 if(event.type==='checkout.session.completed'){
  if(o.mode!=='subscription'||o.status!=='complete'||o.payment_status!=='paid'||!o.id?.startsWith('cs_test_')||
    !/^[a-f0-9]{8}-(?:[a-f0-9]{4}-){3}[a-f0-9]{12}$/i.test(o.client_reference_id)||!getId(o.invoice)?.startsWith('in_'))return null;
  const link=getId(o.payment_link);
  const price_id=link==='plink_QA_monthly'?monthly:link==='plink_QA_yearly'?yearly:null;
  const expected=price_id===monthly?199:1499;
  const promo=price_id===monthly&&o.discounts?.length===1&&getId(o.discounts[0].promotion_code)==='promo_QA_first_payment';
  if(!price_id||o.amount_subtotal!==expected||o.amount_total!==expected-(promo?100:0)||
    o.total_details?.amount_discount!==(promo?100:0)||(!promo&&o.discounts?.length))return null;
  return {...base,kind:'checkout',business_id:o.client_reference_id,session_id:o.id,invoice_id:getId(o.invoice),price_id,amount:o.amount_total};
 }
 if(event.type!=='invoice.paid'||o.status!=='paid'||o.paid_out_of_band||o.lines?.has_more||o.lines?.data?.length!==1||
   !['subscription_create','subscription_cycle'].includes(o.billing_reason)||o.amount_due!==o.amount_paid)return null;
 const l=o.lines.data[0],details=l.parent?.subscription_item_details;
 if(!details||details.proration!==false||getId(details.subscription)!==subscription_id||l.quantity!==1||l.currency!=='gbp')return null;
 const price_id=getId(l.pricing?.price_details?.price);
 const expected=price_id===monthly?199:price_id===yearly?1499:null;
 const kind=o.billing_reason==='subscription_create'?'initial':'renewal';
 if(!expected||l.amount!==expected||(o.amount_paid!==expected&&!(kind==='initial'&&price_id===monthly&&o.amount_paid===99)))return null;
 const {start,end}=l.period??{};
 if(!Number.isSafeInteger(start)||!Number.isSafeInteger(end)||start<=0||end<=start||end>=253402300799||
   end-start>(price_id===monthly?32:367)*86400)return null;
 return {...base,kind,invoice_id:o.id,price_id,amount:o.amount_paid,starts_at:new Date(start*1000).toISOString(),ends_at:new Date(end*1000).toISOString()};
}

const sub='sub_synthetic', inv='in_synthetic', business='44444444-4444-4444-8444-444444444444', start=1767225600, end=start+30*86400;
const monthlyLink='plink_QA_monthly', yearlyLink='plink_QA_yearly', promoCode='promo_QA_first_payment';
const checkout=(annual=false,promo=false)=>({id:'evt_synthetic',type:'checkout.session.completed',livemode:false,data:{object:{id:'cs_test_synthetic',livemode:false,currency:'gbp',mode:'subscription',status:'complete',payment_status:'paid',client_reference_id:business,invoice:inv,subscription:sub,payment_link:annual?yearlyLink:monthlyLink,amount_subtotal:annual?1499:199,amount_total:annual?1499:promo?99:199,discounts:promo?[{promotion_code:promoCode}]:[],total_details:{amount_discount:promo?100:0}}}});
const invoice=(kind='subscription_create',annual=false,promo=false)=>({id:'evt_synthetic_invoice',type:'invoice.paid',livemode:false,data:{object:{id:inv,livemode:false,currency:'gbp',subscription:sub,status:'paid',paid_out_of_band:false,billing_reason:kind,amount_due:annual?1499:promo?99:199,amount_paid:annual?1499:promo?99:199,lines:{has_more:false,data:[{parent:{subscription_item_details:{proration:false,subscription:sub}},quantity:1,currency:'gbp',pricing:{price_details:{price:annual?yearly:monthly}},amount:annual?1499:199,period:{start,end:annual?start+365*86400:end}}]}}}});
const tests=[];
const run=(label,event,expected)=>{const r=periodInput(event); if(expected) assert.deepEqual(Object.fromEntries(Object.keys(expected).map(k=>[k,r?.[k]])),expected,label);else assert.equal(r,null,label);tests.push(label);};
const modify=(event,fn)=>{fn(event.data.object,event);return event;};
run('monthly checkout',checkout(),{kind:'checkout',amount:199,price_id:monthly});
run('annual checkout',checkout(true),{kind:'checkout',amount:1499,price_id:yearly});
run('99p introductory checkout',checkout(false,true),{kind:'checkout',amount:99,price_id:monthly});
run('monthly first invoice',invoice(),{kind:'initial',amount:199});
run('99p first invoice',invoice('subscription_create',false,true),{kind:'initial',amount:99});
run('annual first invoice',invoice('subscription_create',true),{kind:'initial',amount:1499});
run('monthly renewal',invoice('subscription_cycle'),{kind:'renewal',amount:199});
run('annual renewal',invoice('subscription_cycle',true),{kind:'renewal',amount:1499});
run('99p renewal blocked',invoice('subscription_cycle',false,true),null);
run('live event blocked',modify(checkout(),(o,e)=>e.livemode=true),null);
run('live object blocked',modify(checkout(),o=>o.livemode=true),null);
run('unpaid checkout blocked',modify(checkout(),o=>o.payment_status='unpaid'),null);
run('malformed listing id blocked',modify(checkout(),o=>o.client_reference_id='bad'),null);
run('unknown payment link blocked',modify(checkout(),o=>o.payment_link='plink_other'),null);
run('wrong discount blocked',modify(checkout(false,true),o=>o.discounts[0].promotion_code='promo_wrong'),null);
run('incorrect amount blocked',modify(checkout(),o=>o.amount_total=1),null);
run('wrong currency blocked',modify(checkout(),o=>o.currency='usd'),null);
run('failed renewal is not a paid period',modify(invoice('subscription_cycle'),(o,e)=>{e.type='invoice.payment_failed';o.status='open'}),null);
run('manual out-of-band payment blocked',modify(invoice(),o=>o.paid_out_of_band=true),null);
run('partial payment blocked',modify(invoice(),o=>o.amount_paid=1),null);
run('proration blocked',modify(invoice(),o=>o.lines.data[0].parent.subscription_item_details.proration=true),null);
run('unrecognized price blocked',modify(invoice(),o=>o.lines.data[0].pricing.price_details.price='price_wrong'),null);
run('invalid dates blocked',modify(invoice(),o=>o.lines.data[0].period.end=start),null);
run('excessive period blocked',modify(invoice(),o=>o.lines.data[0].period.end=start+33*86400),null);
console.log(tests.length+' isolated sandbox normalizer scenarios PASS');for(const t of tests)console.log('PASS: '+t);
