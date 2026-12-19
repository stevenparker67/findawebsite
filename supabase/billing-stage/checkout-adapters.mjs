// Server-only adapters; no real credentials in source. Do not expose these to
// the public client. The Stripe adapter refuses a live-mode API credential.
export function buildSandboxOfferStore({supabaseUrl,serviceRoleKey,fetchImpl=fetch}){
  const url=new URL(supabaseUrl);
  if(url.protocol!=='https:'||url.username||url.password||url.search||url.hash||
    (url.pathname!=='/'&&url.pathname!=='')||!serviceRoleKey)throw Error('Invalid sandbox store config');
  async function rpc(name,args){
    const response=await fetchImpl(new URL('/rest/v1/rpc/'+name,url).href,
      {method:'POST',redirect:'error',signal:AbortSignal.timeout(10000),
      headers:{apikey:serviceRoleKey,authorization:'Bearer '+serviceRoleKey,'content-type':'application/json'},
      body:JSON.stringify(args)});
    if(!response.ok)throw Error('Sandbox offer store unavailable');
    return response.json();
  }
  return {
    resolveOffer:digest=>rpc('resolve_billing_stage_offer',{p_digest:digest}),
    bindSession:async ({offer_id,session_id})=>{
      const result=await rpc('bind_billing_stage_offer',{p_offer_id:offer_id,p_session_id:session_id});
      if(typeof result?.bound!=='boolean')throw Error('Ambiguous checkout binding');
      return result;
    }
  };
}
export function buildStripeSandboxSessionCreator({secretKey,apiVersion,fetchImpl=fetch}){
  if(typeof secretKey!=='string'||! /^(sk|rk)_test_[A-Za-z0-9_]+$/.test(secretKey)||
     typeof apiVersion!=='string'||! /^\d{4}-\d{2}-\d{2}\.[a-z]+$/.test(apiVersion))throw Error('Test Stripe credential and API version required');
  return async (p,{idempotencyKey})=>{
    if(p.mode!=='subscription'||p.line_items?.length!==1||p.line_items[0].quantity!==1||
       p.automatic_tax?.enabled!==false||p.adaptive_pricing?.enabled!==false||
       !/^fukb_sandbox_checkout_[a-z]{8}$/.test(p.integration_identifier)||!/^fukb-test-offer-[a-f0-9-]{36}$/i.test(idempotencyKey))
      throw Error('Unexpected sandbox checkout parameters');
    const form=new URLSearchParams({
      mode:'subscription',client_reference_id:p.client_reference_id,
      'line_items[0][price]':p.line_items[0].price,'line_items[0][quantity]':'1',
      'automatic_tax[enabled]':'false','adaptive_pricing[enabled]':'false',integration_identifier:p.integration_identifier,
      success_url:p.success_url,cancel_url:p.cancel_url,
      expires_at:String(p.expires_at),
      'metadata[billing_source]':p.metadata.billing_source,
      'metadata[billing_price_id]':p.metadata.billing_price_id,
      'metadata[billing_offer_id]':p.metadata.billing_offer_id
    });
    if(p.discounts?.length===1)form.set('discounts[0][promotion_code]',p.discounts[0].promotion_code);
    else if(p.discounts!=null)throw Error('Invalid sandbox discount');
    const response=await fetchImpl('https://api.stripe.com/v1/checkout/sessions',{
      method:'POST',redirect:'error',signal:AbortSignal.timeout(15000),
      headers:{authorization:'Bearer '+secretKey,'stripe-version':apiVersion,
        'idempotency-key':idempotencyKey,'content-type':'application/x-www-form-urlencoded'},body:form});
    if(!response.ok)throw Error('Stripe sandbox checkout unavailable');
    return response.json();
  };
}

