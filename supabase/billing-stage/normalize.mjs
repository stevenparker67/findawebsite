// Staged, side-effect-free validation of already signature-verified Stripe events.
// No credentials, database calls or Stripe API calls are made here.
const id = (value) => typeof value === 'string' ? value : value?.id;
const valid = (value, prefix) => typeof value === 'string' && value.startsWith(prefix) &&
  /^[A-Za-z0-9_]+$/.test(value) && value.length > prefix.length;
const uuid = value => typeof value === 'string' &&
  /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i.test(value);
const integerTime = value => Number.isSafeInteger(value) && value > 0 && value < 253402300799;
const iso = value => new Date(value * 1000).toISOString();
const list = value => Array.isArray(value) ? value : null;

export function buildPaymentValidator(config) {
  if (typeof config?.livemode !== 'boolean' ||
      !valid(config.monthlyPrice, 'price_') || !valid(config.annualPrice, 'price_') ||
      !valid(config.monthlyLink, 'plink_') || !valid(config.annualLink, 'plink_') ||
      !valid(config.welcomePromo, 'promo_') || config.monthlyPrice === config.annualPrice ||
      config.monthlyLink === config.annualLink) throw new Error('Billing allowlist is incomplete or ambiguous');
  const {livemode, monthlyPrice, annualPrice, monthlyLink, annualLink, welcomePromo}=config;
  const checkoutPrefix=livemode?'cs_live_':'cs_test_';
  const plans=new Map([
    [monthlyPrice,{price:monthlyPrice,amount:199,maxDays:32,link:monthlyLink,promo:true}],
    [annualPrice,{price:annualPrice,amount:1499,maxDays:367,link:annualLink,promo:false}]
  ]);
  const forLink=link => [...plans.values()].find(plan=>plan.link===link);
  function normalize(event, invoicePayments) {
    if (!valid(event?.id,'evt_') || event.livemode!==livemode || !integerTime(event.created)) return null;
    const o=event.data?.object;
    if (!o || o.livemode!==livemode || o.currency!=='gbp') return null;
    const subscription_id=id(o.subscription??o.parent?.subscription_details?.subscription);
    if(!valid(subscription_id,'sub_')) return null;
    const base={livemode,event_id:event.id,subscription_id,event_created:event.created};
    if(event.type==='checkout.session.completed'||event.type==='checkout.session.async_payment_succeeded'){
      if(o.object!=='checkout.session'||o.mode!=='subscription'||o.status!=='complete'||
         o.payment_status!=='paid'||!valid(o.id,checkoutPrefix)||!uuid(o.client_reference_id)||
         !valid(id(o.invoice),'in_')) return null;
      // Server-generated sessions have no Payment Link. Use the server-owned
      // metadata only to identify the candidate price; the ledger independently
      // requires an exact authorized session/business/price association.
      const plan=o.payment_link==null&&o.metadata?.billing_source==='fukb_authorized_checkout_v1'&&
        uuid(o.metadata?.billing_offer_id)
        ?plans.get(o.metadata.billing_price_id):forLink(id(o.payment_link));
      if(!plan) return null;
      const discount=o.total_details?.amount_discount;
      const promo=plan.promo&&discount===100&&list(o.discounts)?.length===1&&
        id(o.discounts[0]?.promotion_code)===welcomePromo;
      if(o.amount_subtotal!==plan.amount||o.amount_total!==plan.amount-(promo?100:0)||
         discount!==(promo?100:0)||(!promo&&o.discounts!=null&&list(o.discounts)?.length!==0)||
         o.total_details?.amount_tax!==0||o.total_details?.amount_shipping!==0) return null;
      return {...base,kind:'checkout',business_id:o.client_reference_id.toLowerCase(),
        session_id:o.id,invoice_id:id(o.invoice),price_id:plan.price,amount:o.amount_total};
    }
    if(event.type!=='invoice.paid'||o.object!=='invoice'||!valid(o.id,'in_')||o.status!=='paid'||
       o.paid_out_of_band===true||o.amount_remaining!==0||o.lines?.has_more!==false||
       list(o.lines?.data)?.length!==1||o.amount_due!==o.amount_paid||o.total!==o.amount_paid||
       !['subscription_create','subscription_cycle'].includes(o.billing_reason)) return null;
    const line=o.lines.data[0];
    const details=line?.parent?.subscription_item_details;
    if(!details||details.proration!==false||id(details.subscription)!==subscription_id||
       line.quantity!==1||line.currency!=='gbp') return null;
    const plan=plans.get(id(line.pricing?.price_details?.price));
    const kind=o.billing_reason==='subscription_create'?'initial':'renewal';
    if(!plan||line.amount!==plan.amount||o.subtotal!==plan.amount) return null;
    const promo=kind==='initial'&&plan.promo&&o.amount_paid===99;
    if(o.amount_paid!==plan.amount-(promo?100:0)) return null;
    // Modern Stripe invoice events omit paid_out_of_band and may report an invoice
    // as paid without a card charge. Require a complete, server-fetched payment
    // list containing exactly one matching, paid Stripe PaymentIntent.
    const payments=list(invoicePayments?.data);
    if(invoicePayments?.has_more!==false||!payments) return null;
    const paid=payments.filter(payment=>payment?.status==='paid');
    if(paid.length!==1) return null;
    const payment=paid[0];
    if(payment.object!=='invoice_payment'||!valid(payment.id,'inpay_')||
       id(payment.invoice)!==o.id||payment.livemode!==livemode||
       payment.currency!=='gbp'||payment.amount_paid!==o.amount_paid||
       payment.payment?.type!=='payment_intent'||!valid(id(payment.payment.payment_intent),'pi_')) return null;
    const {start,end}=line.period??{};
    if(!integerTime(start)||!integerTime(end)||end<=start||end-start>plan.maxDays*86400) return null;
    return {...base,kind,invoice_id:o.id,price_id:plan.price,amount:o.amount_paid,
      starts_at:iso(start),ends_at:iso(end)};
  }
  return normalize;
}

// A paid checkout alone cannot activate a listing. The matching initial invoice is
// independently verified. Persist/deduplicate both inputs transactionally before use.
export function matchInitialPayment(checkout,invoice) {
  if(checkout?.kind!=='checkout'||invoice?.kind!=='initial')return null;
  for(const key of ['livemode','subscription_id','invoice_id','price_id','amount']){
    if(checkout[key]!==invoice[key])return null;
  }
  return {livemode:checkout.livemode,business_id:checkout.business_id,
    subscription_id:checkout.subscription_id,price_id:checkout.price_id,
    session_id:checkout.session_id,invoice_id:invoice.invoice_id,
    starts_at:invoice.starts_at,ends_at:invoice.ends_at,amount:invoice.amount};
}

// A renewal never creates a new business-to-subscription association.
// Storage must supply the already validated association and reject conflicts.
export function matchRenewal(association,invoice) {
  if(!association||invoice?.kind!=='renewal')return null;
  for(const key of ['livemode','subscription_id','price_id']){
    if(association[key]!==invoice[key])return null;
  }
  if(!uuid(association.business_id)||!Number.isFinite(Date.parse(association.starts_at))||
     !Number.isFinite(Date.parse(association.ends_at))||
     Date.parse(invoice.starts_at)<Date.parse(association.ends_at))return null;
  return {livemode:invoice.livemode,business_id:association.business_id,
    subscription_id:invoice.subscription_id,price_id:invoice.price_id,
    invoice_id:invoice.invoice_id,starts_at:invoice.starts_at,ends_at:invoice.ends_at,amount:invoice.amount};
}
