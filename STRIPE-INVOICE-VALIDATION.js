// Pure validation prototype; no network or production credentials.
// Input must be normalized from a signature-verified Stripe invoice and trusted DB lookup.
function validateInvoice(invoice, links, allowedPrices) {
 if(invoice.paid!==true || invoice.currency!=='gbp' || !['subscription_create','subscription_cycle'].includes(invoice.reason)) return null;
 if(typeof invoice.subscription!=='string'||!invoice.subscription) return null;
 const matches=links.filter(l=>l.subscription===invoice.subscription&&l.live===invoice.live&&l.paid===true);
 const businesses=[...new Set(matches.map(l=>l.business))];
 if(businesses.length!==1 || !businesses[0]) return null;
 if(!Array.isArray(invoice.lines)||invoice.lines.length!==1) return null;
 const line=invoice.lines[0];
 if(line.subscription!==invoice.subscription||line.proration!==false||!allowedPrices.includes(line.price)||line.quantity!==1||!Number.isSafeInteger(line.end)||line.end<=0||!Number.isSafeInteger(line.start)||line.start>=line.end) return null;
 return {business:businesses[0],periodEnd:line.end,activate:invoice.live===true};
}
