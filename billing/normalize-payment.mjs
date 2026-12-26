// Candidate billing adapter. No deployment, secrets, API calls or production writes.
// Call only after Stripe SDK has verified the raw webhook signature. The offer and line
// items must have been retrieved server-side, not supplied by a browser.
const id = value => typeof value === 'string' ? value : value?.id;
const valid = (value, prefix) => typeof value === 'string' && new RegExp('^'+prefix+'[A-Za-z0-9_]+$').test(value);
const uuid = value => typeof value === 'string' && /^[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}$/i.test(value);
const ts = value => Number.isSafeInteger(value) && value > 0 && value < 253402300799;
const seconds = value => Date.parse(value)/1000;
const iso = value => new Date(value*1000).toISOString();

function configOK(c) {
  return typeof c?.livemode === 'boolean' && valid(c.monthly,'price_') &&
    valid(c.annual,'price_') && c.monthly!==c.annual && valid(c.welcome,'promo_');
}
function planFor(price,c) {
  return price===c.monthly ? 'monthly' : price===c.annual ? 'annual' : null;
}
function offerOK(o,c) {
  return o?.approved===true && uuid(o.offer_id) && uuid(o.business_id) &&
    planFor(o.price_id,c)===o.plan && ['monthly','annual'].includes(o.plan) &&
    typeof o.promo==='boolean' && (!o.promo || o.plan==='monthly') &&
    ts(seconds(o.created_at)) && ts(seconds(o.offer_expires_at)) && ts(seconds(o.session_expires_at)) &&
    seconds(o.offer_expires_at)>seconds(o.created_at) &&
    seconds(o.offer_expires_at)<=seconds(o.created_at)+1800 &&
    seconds(o.session_expires_at)>=seconds(o.offer_expires_at)+1800 &&
    seconds(o.session_expires_at)<=seconds(o.created_at)+7200;
}
const fullAmount = plan => plan==='monthly'?199:1499;

// These are request parameters only. Use a server-generated idempotency key derived
// from the offer ID, and bind the returned Session ID to that same offer atomically.
export function checkoutParameters(offer,c,nowSeconds) {
  if(!configOK(c)||!offerOK(offer,c)||offer.session_id||!ts(nowSeconds)||
    nowSeconds<seconds(offer.created_at)|| nowSeconds>=seconds(offer.offer_expires_at) ||
    seconds(offer.session_expires_at)<nowSeconds+1800) return null;
  return {
    mode:'subscription',client_reference_id:offer.business_id,
    line_items:[{price:offer.price_id,quantity:1}],
    metadata:{fuk_offer_id:offer.offer_id,fuk_price_id:offer.price_id},
    ...(offer.promo?{discounts:[{promotion_code:c.welcome}]}:{allow_promotion_codes:false}),
    expires_at:seconds(offer.session_expires_at),
    integration_identifier:'find-uk-business-acceptance-aqrfhtmk',
    success_url:'https://findukbusiness.co.uk/?payment=received',
    cancel_url:'https://findukbusiness.co.uk/?payment=cancelled'
  };
}

// Return canonical positive payment facts only. Failure/cancellation events never
// create a paid period or erase an existing paid period. Unsupported/malformed events
// return null and must be reported/reconciled by the future server handler.
// For invoice.paid the caller must retrieve the invoice's payments from Stripe
// with data.payment.payment_intent expanded. Modern invoice objects no longer
// expose paid_out_of_band, so a paid status alone cannot prove a Stripe charge.
function paidThroughStripe(invoice,proof,c) {
  if(proof?.has_more!==false||!Array.isArray(proof.data)||proof.data.length!==1)return false;
  const p=proof.data[0],pi=p?.payment?.payment_intent;
  return valid(p?.id,'inpay_')&&id(p.invoice)===invoice.id&&p.livemode===c.livemode&&
    p.currency==='gbp'&&p.status==='paid'&&p.amount_paid===invoice.amount_paid&&
    p.amount_requested===invoice.amount_due&&p.payment?.type==='payment_intent'&&
    valid(pi?.id,'pi_')&&pi.livemode===c.livemode&&pi.status==='succeeded'&&
    pi.currency==='gbp'&&pi.amount_received===invoice.amount_paid&&invoice.amount_paid>0;
}

export function normalizePaymentEvent(event,c,offer=null,lineItems=null,invoicePayments=null) {
  if(!configOK(c)||event?.livemode!==c.livemode||!valid(event.id,'evt_')||!ts(event.created))return null;
  const o=event.data?.object;
  if(!o||o.livemode!==c.livemode||o.currency!=='gbp')return null;
  const sub=id(o.subscription??o.parent?.subscription_details?.subscription);
  if(!valid(sub,'sub_'))return null;
  const base={livemode:c.livemode,event_id:event.id,event_created:event.created,subscription_id:sub};
  if(['checkout.session.completed','checkout.session.async_payment_succeeded'].includes(event.type)) {
    if(!offerOK(offer,c)||o.mode!=='subscription'||o.status!=='complete'||o.payment_status!=='paid'||
      o.payment_link!=null||!valid(o.id,c.livemode?'cs_live_':'cs_test_')||
      offer.session_id!==o.id||o.client_reference_id!==offer.business_id||
      o.metadata?.fuk_offer_id!==offer.offer_id||o.metadata?.fuk_price_id!==offer.price_id||
      !valid(id(o.invoice),'in_')||!ts(o.created)||o.created<seconds(offer.created_at)||
      o.created>=seconds(offer.offer_expires_at)||o.expires_at!==seconds(offer.session_expires_at))return null;
    const items=lineItems?.data;
    if(lineItems?.has_more!==false||!Array.isArray(items)||items.length!==1||
       items[0].quantity!==1||id(items[0].price)!==offer.price_id)return null;
    const full=fullAmount(offer.plan),discount=offer.promo?100:0,discounts=o.discounts??[];
    if(!Array.isArray(discounts)||(offer.promo?
       discounts.length!==1||id(discounts[0].promotion_code)!==c.welcome:discounts.length!==0))return null;
    if(o.amount_subtotal!==full||o.amount_total!==full-discount||
       o.total_details?.amount_discount!==discount||o.total_details?.amount_tax!==0||
       o.total_details?.amount_shipping!==0)return null;
    return {...base,kind:'checkout',business_id:offer.business_id,session_id:o.id,
      invoice_id:id(o.invoice),price_id:offer.price_id,amount:o.amount_total};
  }
  if(event.type!=='invoice.paid'||!valid(o.id,'in_')||o.status!=='paid'||o.paid_out_of_band||
    o.lines?.has_more!==false||o.lines?.data?.length!==1||
    !['subscription_create','subscription_cycle'].includes(o.billing_reason)||
    o.amount_due!==o.amount_paid||!paidThroughStripe(o,invoicePayments,c))return null;
  const l=o.lines.data[0],details=l.parent?.subscription_item_details;
  const price=id(l.pricing?.price_details?.price),plan=planFor(price,c);
  if(!plan||!details||details.proration!==false||id(details.subscription)!==sub||
    l.quantity!==1||l.currency!=='gbp'||l.amount!==fullAmount(plan))return null;
  const kind=o.billing_reason==='subscription_create'?'initial':'renewal';
  if(o.amount_paid!==fullAmount(plan)&&!(kind==='initial'&&plan==='monthly'&&o.amount_paid===99))return null;
  const {start,end}=l.period??{};
  if(!ts(start)||!ts(end)||end<=start||end-start>(plan==='monthly'?32:367)*86400)return null;
  return {...base,kind,invoice_id:o.id,price_id:price,amount:o.amount_paid,starts_at:iso(start),ends_at:iso(end)};
}
