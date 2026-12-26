// Sandbox-only server integration. Do not import in the public website.
// Dependencies must be server-side Stripe SDK and privileged Supabase RPC client.
import {checkoutParameters,normalizePaymentEvent} from './normalize-payment.mjs';
const okId=(v,p)=>typeof v==='string'&&v.length<=255&&v.startsWith(p)&&/^[A-Za-z0-9_]+$/.test(v);
const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
const result=(status,code,extra={})=>({status,body:{code,...extra}});
const paidTypes=new Set(['invoice.paid','checkout.session.completed','checkout.session.async_payment_succeeded']);
const asRpc=async(db,name,args)=>{const {data,error}=await db.rpc(name,args);if(error)throw Error('ledger RPC failed');return data;};

export function createStageGateway({stripe,db,config,signingSecret,cryptoProvider,clock=()=>Math.floor(Date.now()/1000)}) {
 if(config?.livemode!==false||typeof signingSecret!=='string'||!signingSecret.startsWith('whsec_'))throw Error('sandbox configuration required');
 const cfg=Object.freeze({...config});
 async function checkout(digest) {
  if(typeof digest!=='string'||!/^[a-f0-9]{64}$/.test(digest))return result(400,'invalid_offer');
  try {
   const offer=await asRpc(db,'resolve_billing_stage_offer',{p_digest:digest});
   const params=checkoutParameters(offer,cfg,clock());
   if(!params)return result(403,'offer_not_available');
   const session=await stripe.checkout.sessions.create(params,{idempotencyKey:'fuk-stage-offer-'+offer.offer_id});
   if(!okId(session?.id,'cs_test_')||session.livemode!==false||session.mode!=='subscription'||session.status!=='open'||
      session.client_reference_id!==offer.business_id||session.metadata?.fuk_offer_id!==offer.offer_id||
      session.metadata?.fuk_price_id!==offer.price_id||session.expires_at!==params.expires_at)return result(502,'invalid_checkout');
   const url=new URL(session.url);
   if(url.protocol!=='https:'||url.hostname!=='checkout.stripe.com'||url.username||url.password||url.port)return result(502,'invalid_checkout_url');
   const bound=await asRpc(db,'bind_billing_stage_offer',{p_offer_id:offer.offer_id,p_session_id:session.id});
   if(bound?.bound!==true)return result(409,'offer_not_bound');
   return result(200,'checkout_ready',{url:session.url});
  } catch {return result(503,'checkout_unavailable');}
 }
 async function webhook(request) {
  if(request.method!=='POST')return result(405,'method_not_allowed');
  const signature=request.headers.get('stripe-signature');
  if(!signature)return result(400,'invalid_signature');
  let event;
  try {
   const raw=await request.text();
   if(raw.length>1024*1024)return result(413,'payload_too_large');
   event=await stripe.webhooks.constructEventAsync(raw,signature,signingSecret,300,cryptoProvider);
  } catch {return result(400,'invalid_signature');}
  if(event?.livemode!==false)return result(400,'wrong_mode');
  if(!paidTypes.has(event.type))return result(200,'no_paid_access_change');
  try {
   const o=event.data?.object;
   let row;
   if(event.type==='invoice.paid') {
    if(!okId(o?.id,'in_'))return result(422,'invalid_invoice');
    const proof=await stripe.invoicePayments.list({invoice:o.id,limit:2,expand:['data.payment.payment_intent']});
    row=normalizePaymentEvent(event,cfg,null,null,proof);
   } else {
    if(!okId(o?.id,'cs_test_')||!uuid(o.metadata?.fuk_offer_id))return result(422,'invalid_checkout');
    const offer=await asRpc(db,'lookup_billing_stage_bound_offer',{p_offer_id:o.metadata.fuk_offer_id,p_session_id:o.id});
    if(!offer)return result(409,'unbound_checkout');
    const items=await stripe.checkout.sessions.listLineItems(o.id,{limit:2});
    row=normalizePaymentEvent(event,cfg,offer,items);
   }
   if(!row)return result(422,'unverified_payment');
   const saved=await asRpc(db,'record_billing_stage_event',{p_row:row});
   if(saved?.outcome==='stored'||saved?.outcome==='duplicate')return result(200,saved.outcome);
   return result(409,'ledger_conflict');
  } catch {return result(503,'payment_verification_unavailable');}
 }
 return Object.freeze({checkout,webhook});
}
