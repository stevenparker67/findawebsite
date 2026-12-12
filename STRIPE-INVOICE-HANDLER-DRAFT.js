// Development adapter only. Inject signature-verified event and trusted server dependencies.
// No deployment or live credentials. Price allowlists must be separate by mode.
async function handlePaidInvoice(event, deps) {
 if(event.type!=="invoice.paid")return {status:"ignored"};
 const invoice=deps.normalize(event.data.object);
 if(!invoice || typeof event.livemode!=="boolean" || invoice.live!==event.livemode || !invoice.paid || invoice.currency!=="gbp" || !["subscription_create","subscription_cycle"].includes(invoice.reason) || typeof invoice.subscription!=="string" || !invoice.subscription)return {status:"rejected"};
 const prices=event.livemode?deps.livePrices:deps.testPrices;
 if(!Array.isArray(prices)||!prices.length)throw new Error("Price configuration missing");
 const links=await deps.findPaidLinks(invoice.subscription,event.livemode);
 if(!Array.isArray(links))throw new Error("Subscription lookup failed");
 if(!links.length)return {status:"retry",httpStatus:503};
 const result=deps.validate(invoice,links,prices);
 if(!result)return {status:"rejected"};
 if(!event.livemode)return {status:"sandbox_verified"};
 await deps.extendEntitlement(result.business,new Date(result.periodEnd*1000).toISOString());
 return {status:"extended"};
}
// findPaidLinks must filter paid GBP records by subscription and mode.
// extendEntitlement must be atomic and must not override suspension.
// Wire retry status to HTTP response; investigate unmatched events and conflicts.
// Actual webhook integration, signature tests and refund handling remain pending.
