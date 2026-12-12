// Normalize Stripe invoice fields before strict entitlement validation.
// Call only after webhook signature verification; never accept client-provided invoices.
function normalizeStripeInvoice(i) {
 const id=v=>typeof v==="string"?v:v?.id;
 if(!i||i.lines?.has_more!==false||!Array.isArray(i.lines.data))return null;
 return {paid:i.status==="paid"&&Number.isSafeInteger(i.amount_paid)&&i.amount_paid>0,currency:i.currency,reason:i.billing_reason,subscription:id(i.parent?.subscription_details?.subscription??i.subscription),live:i.livemode,lines:i.lines.data.map(l=>({subscription:id(l.parent?.subscription_item_details?.subscription??l.subscription),proration:l.parent?.subscription_item_details?.proration??l.proration,price:id(l.pricing?.price_details?.price??l.price),quantity:l.quantity,start:l.period?.start,end:l.period?.end}))};
}
