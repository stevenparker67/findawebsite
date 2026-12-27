// Sandbox-only release candidate. All provider calls here are read-only.
// No API keys, prices, customer data or provider error details are returned.
const validId=(v,prefix)=>typeof v==='string'&&v.length<=255&&v.startsWith(prefix)&&/^[A-Za-z0-9_]+$/.test(v);
const id=v=>typeof v==='string'?v:v?.id;
const unexpired=(v,now)=>v==null||(Number.isSafeInteger(v)&&v>now);
const remaining=o=>o?.max_redemptions==null||(Number.isSafeInteger(o.max_redemptions)&&Number.isSafeInteger(o.times_redeemed)&&o.times_redeemed<o.max_redemptions);
const priceOK=(p,wanted,amount,interval)=>p?.id===wanted&&p.object==='price'&&p.livemode===false&&p.active===true&&
 p.currency==='gbp'&&p.unit_amount===amount&&p.type==='recurring'&&p.billing_scheme==='per_unit'&&
 p.recurring?.interval===interval&&p.recurring?.interval_count===1&&p.recurring?.usage_type==='licensed'&&
 p.recurring?.trial_period_days==null&&p.transform_quantity==null&&p.custom_unit_amount==null&&
 validId(p.product?.id,'prod_')&&p.product.object==='product'&&p.product.active===true&&p.product.livemode===false;

export async function verifyStageConfiguration(stripe,cfg,now=Math.floor(Date.now()/1000)){
 const checks={monthly:false,annual:false,welcome:false};
 if(cfg?.livemode!==false||!validId(cfg.monthly,'price_')||!validId(cfg.annual,'price_')||
    cfg.monthly===cfg.annual||!validId(cfg.welcome,'promo_')||!Number.isSafeInteger(now))
  return {ready:false,checks,code:'sandbox_configuration_invalid'};
 try {
  const [monthly,annual,promo]=await Promise.all([
   stripe.prices.retrieve(cfg.monthly,{expand:['product']}),
   stripe.prices.retrieve(cfg.annual,{expand:['product']}),
   stripe.promotionCodes.retrieve(cfg.welcome)
  ]);
  checks.monthly=priceOK(monthly,cfg.monthly,199,'month');
  checks.annual=priceOK(annual,cfg.annual,1499,'year');
  const couponId=id(promo?.promotion?.coupon);
  if(promo?.id===cfg.welcome&&promo.object==='promotion_code'&&promo.livemode===false&&
     promo.active===true&&promo.code?.toUpperCase()==='WELCOME99'&&promo.promotion?.type==='coupon'&&
     typeof couponId==='string'&&couponId.length>0&&couponId.length<=255&&
     promo.customer==null&&promo.customer_account==null&&promo.restrictions?.first_time_transaction===true&&
     (promo.restrictions.minimum_amount==null||
       (Number.isSafeInteger(promo.restrictions.minimum_amount)&&promo.restrictions.minimum_amount>=0&&
        promo.restrictions.minimum_amount<=199&&promo.restrictions.minimum_amount_currency==='gbp'))&&
     unexpired(promo.expires_at,now)&&remaining(promo)){
   const coupon=await stripe.coupons.retrieve(couponId,{expand:['applies_to']});
   const products=coupon?.applies_to?.products;
   checks.welcome=checks.monthly&&coupon?.id===couponId&&coupon.object==='coupon'&&coupon.livemode===false&&
    coupon.valid===true&&coupon.currency==='gbp'&&coupon.amount_off===100&&coupon.percent_off==null&&
    coupon.duration==='once'&&unexpired(coupon.redeem_by,now)&&remaining(coupon)&&
    (products==null||(Array.isArray(products)&&products.includes(monthly.product.id)));
  }
  const ready=Object.values(checks).every(Boolean);
  return {ready,checks,code:ready?'sandbox_configuration_ready':'sandbox_configuration_mismatch'};
 }catch{
  return {ready:false,checks,code:'sandbox_configuration_unavailable'};
 }
}
