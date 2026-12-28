// Local, synthetic signed events only. No Stripe network access or database writes.
// Run in an isolated directory with stripe@22.0.0 installed.
import assert from 'node:assert/strict';
import {createHmac,randomBytes} from 'node:crypto';
import Stripe from 'stripe';
import {createStageGateway} from '../billing/stage-gateway.mjs';
const now=Math.floor(Date.now()/1000),iso=s=>new Date(s*1000).toISOString();
const offer={offer_id:'70000000-0000-4000-8000-000000000041',business_id:'70000000-0000-4000-8000-000000000031',approved:true,plan:'monthly',price_id:'price_month',promo:true,created_at:iso(now-60),offer_expires_at:iso(now+1200),session_expires_at:iso(now+3600)};
const config={livemode:false,monthly:'price_month',annual:'price_annual',welcome:'promo_welcome'};
const secret='whsec_'+randomBytes(32).toString('hex'),id='cs_test_fixture',sub='sub_fixture',invoice='in_fixture';
let calls=[]; const saved=new Set();
const session={id,livemode:false,mode:'subscription',status:'open',client_reference_id:offer.business_id,metadata:{fuk_offer_id:offer.offer_id,fuk_price_id:offer.price_id},expires_at:now+3600,url:'https://checkout.stripe.com/c/pay/cs_test_fixture'};
const checkout={...session,status:'complete',currency:'gbp',subscription:sub,invoice,payment_link:null,payment_status:'paid',created:now,amount_subtotal:199,amount_total:99,discounts:[{promotion_code:'promo_welcome'}],total_details:{amount_discount:100,amount_shipping:0,amount_tax:0}};
const inv={id:invoice,livemode:false,currency:'gbp',parent:{subscription_details:{subscription:sub}},status:'paid',billing_reason:'subscription_create',amount_paid:99,amount_due:99,lines:{has_more:false,data:[{quantity:1,currency:'gbp',amount:199,pricing:{price_details:{price:'price_month'}},parent:{subscription_item_details:{proration:false,subscription:sub}},period:{start:now,end:now+30*86400}}]}};
const proof={has_more:false,data:[{id:'inpay_fixture',invoice,livemode:false,currency:'gbp',status:'paid',amount_paid:99,amount_requested:99,payment:{type:'payment_intent',payment_intent:{id:'pi_fixture',livemode:false,currency:'gbp',status:'succeeded',amount_received:99}}}]};

const sdk=new Stripe('fixture-only-not-an-api-key',{apiVersion:'2026-11-18.endive'});
const stripe={webhooks:sdk.webhooks,
 checkout:{sessions:{async listLineItems(sessionId){calls.push('line_items');assert.equal(sessionId,id);return {has_more:false,data:[{quantity:1,price:{id:offer.price_id}}]};}}},
 invoicePayments:{async list(args){calls.push('invoice_proof');assert.equal(args.invoice,invoice);return proof;}}};
const db={async rpc(name,args){calls.push(name);switch(name){
 case 'lookup_billing_stage_bound_offer':return {data:{...offer,session_id:id}};
 case 'record_billing_stage_event':{assert.equal(args.p_row.livemode,false);const token=JSON.stringify(args.p_row);const outcome=saved.has(token)?'duplicate':'stored';saved.add(token);return {data:{outcome}};}
 default:throw Error('unexpected RPC');
}}};
const g=createStageGateway({stripe,db,config,signingSecret:secret,cryptoProvider:Stripe.createSubtleCryptoProvider(),clock:()=>now});
const event=(type,o,extra={})=>({id:'evt_'+type.replaceAll('.','_'),created:now,livemode:false,type,data:{object:o},...extra});
const pay=JSON.stringify(event('checkout.session.completed',checkout));
const paidInvoice=JSON.stringify(event('invoice.paid',inv));
function sign(raw,stamp=now,key=secret){
 return 't='+stamp+',v1='+createHmac('sha256',key).update(stamp+'.'+raw).digest('hex');
}
const req=(raw,sig)=>new Request('https://example.invalid/webhook',{method:'POST',headers:sig===null?{}:{'stripe-signature':sig},body:raw});
let passed=0;
async function rejects(label,raw,sig,code='invalid_signature'){
 calls=[];const before=saved.size;
 assert.deepEqual(await g.webhook(req(raw,sig)),{status:400,body:{code}},label);
 assert.deepEqual(calls,[],label+' must not consult provider or ledger');
 assert.equal(saved.size,before);
 console.log('PASS '+label);passed++;
}
await rejects('missing signature',pay,null);
await rejects('malformed signature',pay,'not-a-signature');
await rejects('wrong signing secret',pay,sign(pay,now,'unrelated-fixture-secret'));
await rejects('tampered raw body',pay+' ',sign(pay));
await rejects('expired signature',pay,sign(pay,now-600));
const live=JSON.stringify(event('checkout.session.completed',checkout,{livemode:true}));
await rejects('valid signature on live-mode event',live,sign(live),'wrong_mode');
const unrelated=JSON.stringify(event('invoice.payment_failed',inv));
calls=[];assert.deepEqual(await g.webhook(req(unrelated,sign(unrelated))),{status:200,body:{code:'no_paid_access_change'}});
assert.deepEqual(calls,[]);console.log('PASS signed unrelated event cannot grant access');passed++;
calls=[];assert.deepEqual(await g.webhook(req(pay,sign(pay))),{status:200,body:{code:'stored'}});
assert.deepEqual(calls,['lookup_billing_stage_bound_offer','line_items','record_billing_stage_event']);
console.log('PASS signed checkout reaches verified ledger boundary');passed++;
calls=[];assert.deepEqual(await g.webhook(req(paidInvoice,sign(paidInvoice))),{status:200,body:{code:'stored'}});
assert.deepEqual(calls,['invoice_proof','record_billing_stage_event']);
console.log('PASS signed invoice reaches verified ledger boundary');passed++;
assert.equal(saved.size,2);assert.deepEqual(await g.webhook(req(pay,sign(pay))),{status:200,body:{code:'duplicate'}});assert.equal(saved.size,2);
console.log('PASS repeated signed checkout remains one synthetic ledger row');passed++;
console.log('PASS '+passed+' real Stripe SDK signature and gateway-boundary cases (all synthetic; no network or database)');
