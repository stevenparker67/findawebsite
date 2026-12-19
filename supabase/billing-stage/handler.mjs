import {buildPaymentValidator} from './normalize.mjs';

// Staging only. The caller supplies a mode-specific Stripe verifier, authenticated
// invoice payment retrieval and a transactional event-store implementation.
// None of these dependencies may be exposed to browser clients.
export function buildBillingHandler({config,verifySignature,fetchInvoicePayments,commitEvent}){
  if([verifySignature,fetchInvoicePayments,commitEvent].some(fn=>typeof fn!=='function')){
    throw new Error('Billing handler dependencies missing');
  }
  const validate=buildPaymentValidator(config);
  const mode=config.livemode;
  const response=(status,body)=>Response.json(body,{status});
  const retry=()=>response(503,{received:false,retry:true});
  return async function handle(request){
    if(request.method!=='POST')return response(405,{received:false});
    const signature=request.headers.get('stripe-signature');
    if(!signature)return response(400,{received:false});
    let event;
    try{
      const raw=await request.text();
      event=await verifySignature(raw,signature);
    }catch{return response(400,{received:false});}
    if(!event||event.livemode!==mode)return response(403,{received:false});
    const kind=event.type;
    if(!['checkout.session.completed','checkout.session.async_payment_succeeded','invoice.paid'].includes(kind)){
      return response(200,{received:true,recorded:false});
    }
    let payments;
    if(kind==='invoice.paid'){
      const invoice=event.data?.object;
      if(invoice?.livemode!==mode||invoice.object!=='invoice'||invoice.status!=='paid'||
         typeof invoice.id!=='string'||!/^in_[A-Za-z0-9_]+$/.test(invoice.id)){
        return response(200,{received:true,recorded:false});
      }
      try{payments=await fetchInvoicePayments(invoice.id,mode);}catch{return retry();}
      // A missing/incomplete provider response is not a durable rejection.
      // Ask Stripe to retry rather than acknowledge a potentially valid event.
      if(payments?.has_more!==false||!Array.isArray(payments.data)||!payments.data.length)return retry();
    }
    const row=validate(event,payments);
    if(!row)return response(200,{received:true,recorded:false});
    try{
      // commitEvent MUST atomically retain validated inputs, deduplicate by
      // mode/event/session/invoice, reconcile out-of-order arrivals, and never
      // grant access to an unapproved or conflicting business. Resolve only
      // after durable commit, returning an explicit outcome.
      const result=await commitEvent(row);
      if(!['stored','duplicate','conflict'].includes(result?.outcome))return retry();
      return response(200,{received:true,recorded:result.outcome==='stored',
        duplicate:result.outcome==='duplicate',conflict:result.outcome==='conflict'});
    }catch{return retry();}
  };
}
