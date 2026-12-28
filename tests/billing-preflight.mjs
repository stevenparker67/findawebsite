import assert from 'node:assert/strict';
import {verifyStageConfiguration} from '../billing/stage-preflight.mjs';

const now=1798459200;
const cfg={livemode:false,monthly:'price_QAMonthly',annual:'price_QAAnnual',welcome:'promo_QAWelcome'};
const price=(id,unit_amount,interval)=>({id,object:'price',livemode:false,active:true,currency:'gbp',unit_amount,type:'recurring',billing_scheme:'per_unit',recurring:{interval,interval_count:1,usage_type:'licensed',trial_period_days:null},product:{id:'prod_QA',object:'product',active:true,livemode:false}});
const fixture=()=>({monthly:price(cfg.monthly,199,'month'),annual:price(cfg.annual,1499,'year'),promo:{id:cfg.welcome,object:'promotion_code',livemode:false,active:true,code:'WELCOME99',promotion:{type:'coupon',coupon:'QA100'},restrictions:{first_time_transaction:true},expires_at:now+600,max_redemptions:10,times_redeemed:1},coupon:{id:'QA100',object:'coupon',livemode:false,valid:true,currency:'gbp',amount_off:100,percent_off:null,duration:'once',redeem_by:now+600,max_redemptions:10,times_redeemed:1,applies_to:{products:['prod_QA']}}});
let cases=0;
function sdk(f,failOn){
 const calls=[];
 const get=(kind,data)=>async(...args)=>{calls.push([kind,...args]);if(kind===failOn)throw Error('private provider error');return structuredClone(data);};
 return {calls,prices:{retrieve:async(id,opts)=>get('price',id===cfg.monthly?f.monthly:f.annual)(id,opts)},promotionCodes:{retrieve:get('promotion',f.promo)},coupons:{retrieve:get('coupon',f.coupon)}};
}
async function check(label,mutate,expected,changedConfig=cfg,failOn){
 const f=fixture();mutate(f);
 const stripe=sdk(f,failOn);
 const r=await verifyStageConfiguration(stripe,changedConfig,now);
 assert.equal(r.ready,expected,label);
 assert.equal(Object.values(r.checks).every(Boolean),expected,label+' checks');
 assert.deepEqual(Object.keys(r).sort(),['checks','code','ready']);
 assert.deepEqual(Object.keys(r.checks).sort(),['annual','monthly','welcome']);
 assert(!JSON.stringify(r).includes('QA')&&!JSON.stringify(r).includes('private provider error'));
 if(r.code==='sandbox_configuration_invalid')assert.equal(stripe.calls.length,0);
 if(expected)assert.deepEqual(stripe.calls.map(c=>c[0]).sort(),['coupon','price','price','promotion']);
 cases++;
}
await check('valid configuration',()=>{},true);
await check('unlimited promotion',f=>{delete f.promo.max_redemptions;delete f.coupon.max_redemptions;delete f.coupon.applies_to;delete f.promo.expires_at;delete f.coupon.redeem_by;},true);
await check('valid minimum',f=>{f.promo.restrictions.minimum_amount=199;f.promo.restrictions.minimum_amount_currency='gbp';},true);
for(const [label,mutate] of [
 ['monthly amount',f=>f.monthly.unit_amount=99],['annual amount',f=>f.annual.unit_amount=199],
 ['monthly inactive',f=>f.monthly.active=false],['annual inactive',f=>f.annual.active=false],
 ['live price',f=>f.monthly.livemode=true],['wrong currency',f=>f.monthly.currency='usd'],
 ['wrong interval',f=>f.annual.recurring.interval='month'],['wrong interval count',f=>f.monthly.recurring.interval_count=2],
 ['metered',f=>f.monthly.recurring.usage_type='metered'],['trial',f=>f.monthly.recurring.trial_period_days=7],
 ['inactive product',f=>f.annual.product.active=false],['live product',f=>f.monthly.product.livemode=true],
 ['unexpanded product',f=>f.monthly.product='prod_QA'],['transformed quantity',f=>f.monthly.transform_quantity={divide_by:2}],
 ['wrong promotion',f=>f.promo.code='OTHER'],['inactive promotion',f=>f.promo.active=false],['live promotion',f=>f.promo.livemode=true],
 ['not first transaction',f=>f.promo.restrictions.first_time_transaction=false],['customer-specific',f=>f.promo.customer='cus_QA'],
 ['expired promotion boundary',f=>f.promo.expires_at=now],['exhausted promotion',f=>f.promo.times_redeemed=10],
 ['minimum too high',f=>{f.promo.restrictions.minimum_amount=200;f.promo.restrictions.minimum_amount_currency='gbp';}],
 ['wrong minimum currency',f=>{f.promo.restrictions.minimum_amount=100;f.promo.restrictions.minimum_amount_currency='usd';}],
 ['coupon wrong amount',f=>f.coupon.amount_off=99],['wrong coupon currency',f=>f.coupon.currency='usd'],
 ['percentage discount',f=>f.coupon.percent_off=50],['ongoing discount',f=>f.coupon.duration='forever'],
 ['invalid coupon',f=>f.coupon.valid=false],['expired coupon',f=>f.coupon.redeem_by=now],
 ['exhausted coupon',f=>f.coupon.times_redeemed=10],['wrong product scope',f=>f.coupon.applies_to.products=['prod_Other']],
 ['live coupon',f=>f.coupon.livemode=true],['wrong coupon id',f=>f.coupon.id='OTHER']
])await check(label,mutate,false);
await check('live configuration',()=>{},false,{...cfg,livemode:true});
await check('identical prices',()=>{},false,{...cfg,annual:cfg.monthly});
await check('missing price',()=>{},false,{...cfg,monthly:''});
await check('provider unavailable',()=>{},false,cfg,'price');
await check('coupon lookup unavailable',()=>{},false,cfg,'coupon');
console.log('PASS: '+cases+' isolated preflight cases (read-only SDK fixtures; no Stripe calls or payments)');
