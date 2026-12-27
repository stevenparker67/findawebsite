// Candidate Supabase Edge entry point. Deploy separately from stripe-webhook.
// Never expose secrets or switch to live mode. Explicit opt-in for sandbox use.
import Stripe from 'npm:stripe@22.0.0';
import {createStageGateway} from './stage-gateway.mjs';
import {verifyStageConfiguration} from './stage-preflight.mjs';
const env=(key:string)=>Deno.env.get(key)||'';
const apiVersion='2026-11-18.endive';
const reply=(r:{status:number,body:unknown})=>new Response(JSON.stringify(r.body),{status:r.status,headers:{'Content-Type':'application/json','Cache-Control':'no-store'}});
Deno.serve(async(req)=>{
 if(env('FUK_STAGE_ENABLED')!=='true')return reply({status:503,body:{code:'sandbox_disabled'}});
 const key=env('FUK_STAGE_STRIPE_KEY'),secret=env('FUK_STAGE_SIGNING_SECRET'),dbKey=env('SUPABASE_SERVICE_ROLE_KEY');
 if(!/^(sk|rk)_test_/.test(key)||!secret.startsWith('whsec_')||!dbKey)return reply({status:503,body:{code:'sandbox_not_configured'}});
 try {
  const stripe=new Stripe(key,{apiVersion:apiVersion as Stripe.LatestApiVersion,maxNetworkRetries:1});
  const db={rpc:async(name:string,args:unknown)=>{
   const r=await fetch(env('SUPABASE_URL')+'/rest/v1/rpc/'+name,{method:'POST',headers:{apikey:dbKey,Authorization:'Bearer '+dbKey,'Content-Type':'application/json'},body:JSON.stringify(args)});
   if(!r.ok)return {error:true};
   return {data:await r.json()};
  }};
  const config={livemode:false,monthly:env('FUK_STAGE_MONTHLY_PRICE'),annual:env('FUK_STAGE_ANNUAL_PRICE'),welcome:env('FUK_STAGE_WELCOME_PROMO')};
  const g=createStageGateway({stripe,db,config,signingSecret:secret,cryptoProvider:Stripe.createSubtleCryptoProvider()});
  const path=new URL(req.url).pathname.replace(/\/$/,'');
  if(path.endsWith('/webhook'))return reply(await g.webhook(req));
  if(path.endsWith('/preflight')){
   if(req.method!=='GET')return reply({status:405,body:{code:'method_not_allowed'}});
   if(req.headers.get('Authorization')!=='Bearer '+dbKey)return reply({status:403,body:{code:'forbidden'}});
   const checked=await verifyStageConfiguration(stripe,config);
   return reply({status:checked.ready?200:503,body:checked});
  }
  if(path.endsWith('/checkout')&&req.method==='POST'){
   // Sandbox operators only. No browser route or public checkout integration.
   if(req.headers.get('Authorization')!=='Bearer '+dbKey)return reply({status:403,body:{code:'forbidden'}});
   const raw=await req.text();
   if(raw.length>1024)return reply({status:413,body:{code:'payload_too_large'}});
   const body=JSON.parse(raw);
   if(typeof body.token!=='string'||!/^[a-f0-9]{64}$/.test(body.token))return reply({status:400,body:{code:'invalid_offer'}});
   const checked=await verifyStageConfiguration(stripe,config);
   if(!checked.ready)return reply({status:503,body:{code:'sandbox_configuration_not_ready'}});
   const hash=await crypto.subtle.digest('SHA-256',new TextEncoder().encode(body.token));
   const digest=Array.from(new Uint8Array(hash),b=>b.toString(16).padStart(2,'0')).join('');
   return reply(await g.checkout(digest));
  }
  return reply({status:404,body:{code:'not_found'}});
 } catch {return reply({status:503,body:{code:'sandbox_unavailable'}});}
});
