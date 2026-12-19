import test from 'node:test';
import assert from 'node:assert/strict';
import {buildSandboxOfferStore,buildStripeSandboxSessionCreator} from './checkout-adapters.mjs';
test('offer resolver and binder use service-only RPCs and exact argument names',async()=>{
  const calls=[];
  const store=buildSandboxOfferStore({supabaseUrl:'https://example.invalid',serviceRoleKey:'fixture-not-secret',
    fetchImpl:async(url,opts)=>{calls.push([url,JSON.parse(opts.body),opts.headers]);return Response.json(url.includes('resolve_')?{offer_id:'offer'}:{bound:true})}});
  assert.deepEqual(await store.resolveOffer('digest'),{offer_id:'offer'});
  assert.deepEqual(await store.bindSession({offer_id:'offer',session_id:'cs_test_123'}),{bound:true});
  assert.equal(calls[0][0],'https://example.invalid/rest/v1/rpc/resolve_billing_stage_offer');
  assert.deepEqual(calls[0][1],{p_digest:'digest'});
  assert.deepEqual(calls[1][1],{p_offer_id:'offer',p_session_id:'cs_test_123'});
  assert.equal(calls[0][2].apikey,'fixture-not-secret');
});
test('offer store refuses ambiguity and API errors',async()=>{
  for(const response of [Response.json({bound:true},{status:403}),Response.json({})]){
    const store=buildSandboxOfferStore({supabaseUrl:'https://example.invalid',serviceRoleKey:'fixture',fetchImpl:async()=>response});
    await assert.rejects(()=>store.bindSession({offer_id:'x',session_id:'cs_test_123'}));
  }
});
test('Stripe adapter refuses live API keys',()=>{
  assert.throws(()=>buildStripeSandboxSessionCreator({secretKey:'sk_live_fixture',apiVersion:'2026-11-18.endive'}));
});
test('server-generated parameters serialize to exact sandbox session request',async()=>{
  const create=buildStripeSandboxSessionCreator({secretKey:'sk_test_fixture',apiVersion:'2026-11-18.endive',
    fetchImpl:async(url,opts)=>{
      assert.equal(url,'https://api.stripe.com/v1/checkout/sessions');
      assert.equal(opts.headers['idempotency-key'],'fukb-test-offer-ba000000-0000-4000-8000-000000000010');
      assert.equal(opts.body.get('line_items[0][price]'),'price_month');
      assert.equal(opts.body.get('discounts[0][promotion_code]'),'promo_welcome');
      assert.equal(opts.body.get('automatic_tax[enabled]'),'false');assert.equal(opts.body.get('adaptive_pricing[enabled]'),'false');
      assert.equal(opts.body.get('integration_identifier'),'fukb_sandbox_checkout_jnqmtrwp');assert.equal(opts.body.has('allow_promotion_codes'),false);
      return Response.json({id:'cs_test_fixture',livemode:false});
    }});
  const session=await create({mode:'subscription',client_reference_id:'fixture',line_items:[{price:'price_month',quantity:1}],
    automatic_tax:{enabled:false},adaptive_pricing:{enabled:false},integration_identifier:'fukb_sandbox_checkout_jnqmtrwp',success_url:'https://example.invalid/s',cancel_url:'https://example.invalid/c',
    expires_at:1800000000,metadata:{billing_source:'source',billing_price_id:'price_month',billing_offer_id:'offer'},
    discounts:[{promotion_code:'promo_welcome'}]},{idempotencyKey:'fukb-test-offer-ba000000-0000-4000-8000-000000000010'});
  assert.equal(session.id,'cs_test_fixture');
});

