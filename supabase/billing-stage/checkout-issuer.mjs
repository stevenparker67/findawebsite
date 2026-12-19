import {createHash} from 'node:crypto';
const uuid=v=>typeof v==='string'&&/^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(v);
const stripeId=(v,p)=>typeof v==='string'&&v.startsWith(p)&&/^[A-Za-z0-9_]+$/.test(v)&&v.length>p.length;
const SOURCE='fukb_authorized_checkout_v1';
const INTEGRATION_IDENTIFIER='fukb_sandbox_checkout_jnqmtrwp';
export {SOURCE};

// Server-only sandbox checkout issuer. The client supplies ONLY a random
// single-offer token; plan, listing and discount are resolved server-side.
export function buildSandboxCheckoutIssuer({config,resolveOffer,createSession,bindSession,now=Date.now}){
  if(config?.livemode!==false||!stripeId(config.monthlyPrice,'price_')||
     !stripeId(config.annualPrice,'price_')||config.monthlyPrice===config.annualPrice||
     !stripeId(config.welcomePromo,'promo_')||
     [resolveOffer,createSession,bindSession,now].some(x=>typeof x!=='function'))throw Error('Invalid sandbox configuration');
  function safeReturn(value){
    const u=new URL(value);
    if(u.protocol!=='https:'||u.username||u.password||u.hash)throw Error('Invalid return URL');
    return u.href;
  }
  const success=safeReturn(config.successUrl),cancel=safeReturn(config.cancelUrl);
  return async token=>{
    if(typeof token!=='string'||! /^[A-Za-z0-9_-]{43}$/.test(token))return {status:'invalid'};
    const digest=createHash('sha256').update(token).digest('hex');
    const offer=await resolveOffer(digest);
    const timestamp=Math.floor(now()/1000);
    const created=Date.parse(offer?.created_at)/1000;
    const validUntil=Date.parse(offer?.offer_expires_at)/1000;
    const checkoutExpiry=Date.parse(offer?.session_expires_at)/1000;
    if(!offer||offer.approved!==true||!uuid(offer.offer_id)||!uuid(offer.business_id)||
       !Number.isSafeInteger(created)||!Number.isSafeInteger(validUntil)||!Number.isSafeInteger(checkoutExpiry)||
       created>timestamp||validUntil<=timestamp||validUntil-created>1800||
       checkoutExpiry-timestamp<1800||checkoutExpiry-created>7200||
       !['monthly','annual'].includes(offer.plan)||typeof offer.promo!=='boolean'||
       (offer.promo&&offer.plan!=='monthly'))return {status:'invalid'};
    const price=offer.plan==='monthly'?config.monthlyPrice:config.annualPrice;
    if(offer.price_id!==price)return {status:'invalid'};
    const params={mode:'subscription',client_reference_id:offer.business_id,
      line_items:[{price,quantity:1}],
      // This is the test-only issuer; the merchant said they do not collect VAT.
      // Do not alter actual Tax Settings or localize the sandbox GBP prices.
      automatic_tax:{enabled:false},adaptive_pricing:{enabled:false},integration_identifier:INTEGRATION_IDENTIFIER,
      success_url:success,cancel_url:cancel,expires_at:checkoutExpiry,
      metadata:{billing_source:SOURCE,billing_price_id:price,billing_offer_id:offer.offer_id},
      ...(offer.promo?{discounts:[{promotion_code:config.welcomePromo}]}:{})};
    // Stable server-generated idempotency key. A retry after a database outage
    // must retrieve the SAME Checkout Session instead of creating a second one.
    const session=await createSession(params,{idempotencyKey:'fukb-test-offer-'+offer.offer_id});
    if(session?.livemode!==false||!stripeId(session.id,'cs_test_')||
       session.mode!=='subscription'||session.status!=='open'||session.payment_status!=='unpaid'||
       session.currency!=='gbp'||session.amount_subtotal!==(offer.plan==='monthly'?199:1499)||
       session.amount_total!==(offer.plan==='monthly'?(offer.promo?99:199):1499)||
       session.automatic_tax?.enabled!==false||
       session.client_reference_id!==offer.business_id||session.metadata?.billing_source!==SOURCE||
       session.metadata?.billing_price_id!==price||session.metadata?.billing_offer_id!==offer.offer_id||
       session.expires_at!==checkoutExpiry||typeof session.url!=='string')throw Error('Unexpected Stripe session');
    const link=new URL(session.url);
    if(link.protocol!=='https:'||link.hostname!=='checkout.stripe.com'||link.username||link.password||
       !link.pathname.split('/').includes(session.id))throw Error('Unexpected checkout URL');
    // Never give out the URL until the database confirms this exact session is
    // durably associated with the still-valid offer, business and price.
    const binding=await bindSession({offer_id:offer.offer_id,session_id:session.id});
    if(binding?.bound!==true)throw Error('Checkout authorization not stored');
    return {status:'ready',url:link.href};
  };
}

