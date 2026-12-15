import Stripe from "npm:stripe@17";
const handled = new Set(["customer.subscription.created","customer.subscription.updated","customer.subscription.deleted","invoice.paid","invoice.payment_failed"]);
function id(v:any):string|null { return typeof v==="string"?v:typeof v?.id==="string"?v.id:null; }
Deno.serve(async(req)=>{
 if(req.method!=="POST")return new Response("Method not allowed",{status:405});
 const secret=Deno.env.get("STRIPE_SANDBOX_PROBE_SECRET");
 if(!secret)return new Response("Sandbox signing secret not configured",{status:503});
 const sig=req.headers.get("stripe-signature");
 if(!sig)return new Response("Missing signature",{status:400});
 let event:any;
 try{event=await new Stripe("sk_test_placeholder").webhooks.constructEventAsync(await req.text(),sig,secret,undefined,Stripe.createSubtleCryptoProvider());}
 catch{return new Response("Invalid signature",{status:400});}
 if(event.livemode!==false)return new Response("Live event rejected",{status:403});
 if(!handled.has(event.type)){console.log("Sandbox verified; ignored",event.id,event.type);return Response.json({received:true,sandbox:true,ignored:true});}
 const o=event.data.object;
 const invoice=event.type.startsWith("invoice.");
 const sub=invoice?id(o.subscription??o.parent?.subscription_details?.subscription):id(o);
 if(!sub&&invoice)return Response.json({received:true,sandbox:true,ignored:true});
 if(!sub?.startsWith("sub_")||!Number.isSafeInteger(event.created)||event.created<=0)return new Response("Invalid subscription event",{status:422});
 let paidEnd:string|null=null;
 if(event.type==="invoice.paid"){
  const ends=(o.lines?.data??[]).filter((l:any)=>{
   const details=l.parent?.subscription_item_details;
   return (details||l.type==="subscription")&&!details?.proration&&!l.proration&&(!id(details?.subscription??l.subscription)||id(details?.subscription??l.subscription)===sub);
  }).map((l:any)=>l.period?.end).filter((n:any)=>Number.isSafeInteger(n)&&n>0&&n<253402300799);
  if(ends.length)paidEnd=new Date(Math.max(...ends)*1000).toISOString();
 }
 const row={event_id:event.id,event_type:event.type,event_created:event.created,subscription_id:sub,invoice_id:invoice?id(o):null,subscription_status:invoice?null:event.type==="customer.subscription.deleted"?"canceled":o.status,cancel_at_period_end:invoice?null:event.type==="customer.subscription.deleted"?false:o.cancel_at_period_end===true,paid_period_end:paidEnd};
 const url=Deno.env.get("SUPABASE_URL"),key=Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
 if(!url||!key)return new Response("Sandbox storage not configured",{status:503});
 try{
  const res=await fetch(url+"/rest/v1/sandbox_stripe_lifecycle_events?on_conflict=event_id",{method:"POST",headers:{apikey:key,Authorization:"Bearer "+key,"Content-Type":"application/json",Prefer:"resolution=ignore-duplicates,return=minimal"},body:JSON.stringify(row)});
  if(!res.ok){console.error("Sandbox storage failed",event.id,res.status);return new Response("Sandbox storage failed",{status:503});}
 }catch{console.error("Sandbox storage unavailable",event.id);return new Response("Sandbox storage unavailable",{status:503});}
 console.log("Sandbox lifecycle stored",event.id,event.type);
 return Response.json({received:true,sandbox:true});
});
