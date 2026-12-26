import assert from 'node:assert/strict';
import {checkoutParameters,normalizePaymentEvent as norm} from '../billing/normalize-payment.mjs';
const sec=Number(process.env.QA_FIXTURE_SECOND || 1798300800),day=86400,iso=s=>new Date(s*1000).toISOString();
const cfg={livemode:false,monthly:'price_QA_Monthly',annual:'price_QA_Annual',welcome:'promo_QA_Welcome'};
const live={...cfg,livemode:true,monthly:'price_QA_LiveMonthly',annual:'price_QA_LiveAnnual',welcome:'promo_QA_LiveWelcome'};
function proof(e) {
 const o=e.data.object;
 return {has_more:false,data:[{id:'inpay_QA',invoice:o.id,status:'paid',currency:o.currency,livemode:o.livemode,
  amount_paid:o.amount_paid,amount_requested:o.amount_due,payment:{type:'payment_intent',
   payment_intent:{id:'pi_QA',status:'succeeded',currency:o.currency,livemode:o.livemode,amount_received:o.amount_paid}}}]};
}
const normInvoice=(e,c)=>norm(e,c,null,null,proof(e));
function fixtures(c,annual=false,promo=!annual,tag='FUKQATransport') {
 const business=annual?'70000000-0000-4000-8000-000000000032':'70000000-0000-4000-8000-000000000031';
 const offer={approved:true,offer_id:annual?'70000000-0000-4000-8000-000000000042':'70000000-0000-4000-8000-000000000041',business_id:business,
  plan:annual?'annual':'monthly',price_id:annual?c.annual:c.monthly,promo,created_at:iso(sec-60),offer_expires_at:iso(sec+1200),
  session_expires_at:iso(sec+3600),session_id:null};
 const params=checkoutParameters(offer,c,sec); assert(params);
 assert.equal(params.line_items[0].price,offer.price_id);
 assert.equal(params.client_reference_id,business);
 assert.equal(params.discounts?.[0].promotion_code,promo?c.welcome:undefined);
 offer.session_id=(c.livemode?'cs_live_':'cs_test_')+tag;
 const sub='sub_'+tag, inv='in_'+tag,amount=annual?1499:199,paid=amount-(promo?100:0),end=sec+(annual?365:30)*day;
 const checkout={id:'evt_'+tag+'_Checkout',created:sec+5,livemode:c.livemode,type:'checkout.session.completed',data:{object:{
   id:offer.session_id,livemode:c.livemode,currency:'gbp',subscription:sub,invoice:inv,
   mode:'subscription',status:'complete',payment_status:'paid',payment_link:null,client_reference_id:business,metadata:params.metadata,created:sec,expires_at:sec+3600,
   amount_subtotal:amount,amount_total:paid,discounts:promo?[{promotion_code:c.welcome}]:[],
   total_details:{amount_discount:promo?100:0,amount_tax:0,amount_shipping:0}
 }}};
 const items={has_more:false,data:[{price:{id:offer.price_id},quantity:1}]};
 const invoice={id:'evt_'+tag+'_Initial',created:sec+7,livemode:c.livemode,type:'invoice.paid',data:{object:{
   id:inv,livemode:c.livemode,currency:'gbp',parent:{subscription_details:{subscription:sub}},status:'paid',paid_out_of_band:false,billing_reason:'subscription_create',
   amount_due:paid,amount_paid:paid,lines:{has_more:false,data:[{quantity:1,currency:'gbp',amount,pricing:{price_details:{price:offer.price_id}},
   parent:{subscription_item_details:{proration:false,subscription:sub}},period:{start:sec,end}}]}
 }}};
 const renewal=structuredClone(invoice);renewal.id='evt_'+tag+'_Renewal';renewal.created=end+5;
 Object.assign(renewal.data.object,{id:'in_'+tag+'_Renewal',billing_reason:'subscription_cycle',amount_paid:amount,amount_due:amount});
 renewal.data.object.lines.data[0].period={start:end,end:end+(annual?365:30)*day};
 return {offer,checkout,invoice,renewal,items,sec,end,amount,paid};
}
function rejects(f,eventPatch,objectPatch={},offerPatch={},itemsPatch={}) {
 const event=structuredClone(f.checkout);Object.assign(event,eventPatch);Object.assign(event.data.object,objectPatch);
 assert.equal(norm(event,cfg,{...f.offer,...offerPatch},{...f.items,...itemsPatch}),null);
}
const f=fixtures(cfg),a=fixtures(cfg,true,false,'FUKQAAnnual'),l=fixtures(live,false,true,'FUKQALive');
for(const [g,c] of [[f,cfg],[a,cfg],[l,live]]) {
 const checkout=norm(g.checkout,c,g.offer,g.items),invoice=normInvoice(g.invoice,c),renewal=normInvoice(g.renewal,c);
 assert.equal(checkout.amount,g.paid);assert.equal(invoice.amount,g.paid);assert.equal(renewal.amount,g.amount);
 assert.equal(checkout.livemode,c.livemode);assert.equal(invoice.kind,'initial');assert.equal(renewal.kind,'renewal');
 assert.equal(invoice.invoice_id,checkout.invoice_id);
}
assert.equal(norm(l.checkout,cfg,l.offer,l.items),null);
assert.equal(norm(f.checkout,live,f.offer,f.items),null);
assert.equal(normInvoice(f.invoice,live),null);assert.equal(normInvoice(l.invoice,cfg),null);
rejects(f,{livemode:true});rejects(f,{}, {livemode:true});rejects(f,{}, {currency:'usd'});
rejects(f,{}, {payment_status:'unpaid'});rejects(f,{}, {payment_link:'plink_old'});
rejects(f,{}, {amount_total:199});rejects(f,{}, {discounts:[{promotion_code:'promo_fake'}]});
rejects(f,{}, {client_reference_id:'70000000-0000-4000-8000-000000000099'});
rejects(f,{}, {metadata:{fuk_offer_id:f.offer.offer_id,fuk_price_id:'price_tampered'}});
rejects(f,{}, {},{approved:false});rejects(f,{}, {},{session_id:'cs_test_wrong'});
rejects(f,{}, {},{}, {has_more:true});rejects(f,{}, {},{}, {data:[{price:{id:'price_wrong'},quantity:1}]});
rejects(f,{}, {created:sec+1200});rejects(f,{}, {total_details:{amount_discount:100,amount_tax:5,amount_shipping:0}});
const async=structuredClone(f.checkout);async.type='checkout.session.async_payment_succeeded';assert(norm(async,cfg,f.offer,f.items));
const invoiceReject=patch=>{const e=structuredClone(f.renewal);patch(e);assert.equal(normInvoice(e,cfg),null);};
invoiceReject(e=>{e.data.object.amount_paid=e.data.object.amount_due=99;});
invoiceReject(e=>{e.type='invoice.payment_failed';});
invoiceReject(e=>{e.type='customer.subscription.deleted';});
invoiceReject(e=>{e.data.object.paid_out_of_band=true;});
invoiceReject(e=>{e.data.object.lines.has_more=true;});
invoiceReject(e=>{e.data.object.lines.data[0].parent.subscription_item_details.proration=true;});
invoiceReject(e=>{e.data.object.lines.data[0].period.end+=365*day;});
invoiceReject(e=>{e.data.object.lines.data[0].pricing.price_details.price='price_wrong';});
assert.equal(norm(f.invoice,cfg),null);
const rejectsProof=patch=>{const p=proof(f.invoice);patch(p);assert.equal(norm(f.invoice,cfg,null,null,p),null);};
rejectsProof(p=>p.data=[]);
rejectsProof(p=>p.has_more=true);
rejectsProof(p=>p.data.push(structuredClone(p.data[0])));
rejectsProof(p=>p.data[0].payment={type:'payment_record'});
rejectsProof(p=>p.data[0].invoice='in_wrong');
rejectsProof(p=>p.data[0].livemode=true);
rejectsProof(p=>p.data[0].amount_paid=199);
rejectsProof(p=>p.data[0].payment.payment_intent.status='requires_payment_method');
rejectsProof(p=>p.data[0].payment.payment_intent.livemode=true);
rejectsProof(p=>p.data[0].payment.payment_intent.amount_received=0);
assert.equal(checkoutParameters({...f.offer,session_id:null},cfg,sec+1200),null);
assert.equal(checkoutParameters({...f.offer,session_id:null,approved:false},cfg,sec),null);
assert.equal(checkoutParameters(f.offer,cfg,sec),null);
assert.equal(checkoutParameters({...a.offer,session_id:null,promo:true},cfg,sec),null);
console.log('PASS: isolated monthly 99p/£1.99 and £14.99 annual normalization, async success, sandbox/live separation and invalid payment/offer rejection');
if(process.argv.includes('--fixtures')) console.log(JSON.stringify([f,a].map(g=>({
 offer:g.offer,checkout:norm(g.checkout,cfg,g.offer,g.items),initial:normInvoice(g.invoice,cfg),renewal:normInvoice(g.renewal,cfg)
}))));
