begin;
set local role service_role;
do $test$
declare b uuid:='ba000000-0000-4000-8000-000000000021';
  pending uuid:='ba000000-0000-4000-8000-000000000022';
  offer_a uuid:='ba000000-0000-4000-8000-000000000031';
  offer_b uuid:='ba000000-0000-4000-8000-000000000032';
  offer_c uuid:='ba000000-0000-4000-8000-000000000033';
  offer_d uuid:='ba000000-0000-4000-8000-000000000034';
  t timestamptz:=date_trunc('second',now());
  v jsonb;
begin
  insert into billing_stage.listings values(b,true),(pending,false);
  insert into billing_stage.checkout_offers
    (offer_id,token_sha256,business_id,plan,price_id,promo,created_at,offer_expires_at,session_expires_at) values
    (offer_a,repeat('a',64),b,'monthly','price_stage_month',true,t,t+interval '30 minutes',t+interval '2 hours'),
    (offer_b,repeat('b',64),b,'annual','price_stage_year',false,t,t+interval '30 minutes',t+interval '2 hours'),
    (offer_c,repeat('c',64),pending,'monthly','price_stage_month',false,t,t+interval '30 minutes',t+interval '2 hours'),
    (offer_d,repeat('d',64),b,'monthly','price_stage_month',false,t-interval '1 hour',t-interval '30 minutes',t+interval '1 hour');
  v:=public.resolve_billing_stage_offer(repeat('a',64));
  if v->>'business_id' is distinct from b::text or v->>'price_id' is distinct from 'price_stage_month' then raise exception 'valid offer resolution'; end if;
  if public.resolve_billing_stage_offer(repeat('c',64)) is not null then raise exception 'unapproved offer'; end if;
  if public.resolve_billing_stage_offer(repeat('d',64)) is not null then raise exception 'expired offer'; end if;
  if public.resolve_billing_stage_offer(repeat('f',64)) is not null then raise exception 'unknown offer'; end if;
  if public.bind_billing_stage_offer(offer_a,'cs_live_wrong')->>'bound' is distinct from 'false' then raise exception 'live session'; end if;
  if public.bind_billing_stage_offer(offer_c,'cs_test_pending')->>'bound' is distinct from 'false' then raise exception 'unapproved binding'; end if;
  if public.bind_billing_stage_offer(offer_d,'cs_test_expired')->>'bound' is distinct from 'false' then raise exception 'expired binding'; end if;
  if public.bind_billing_stage_offer(offer_a,'cs_test_A')->>'bound' is distinct from 'true' then raise exception 'valid binding'; end if;
  if public.bind_billing_stage_offer(offer_a,'cs_test_A')->>'bound' is distinct from 'true' then raise exception 'idempotent retry'; end if;
  if public.bind_billing_stage_offer(offer_a,'cs_test_OTHER')->>'bound' is distinct from 'false' then raise exception 'additional session'; end if;
  if public.bind_billing_stage_offer(offer_b,'cs_test_A')->>'bound' is distinct from 'false' then raise exception 'cross-offer reuse'; end if;
  if public.bind_billing_stage_offer(offer_b,'cs_test_B')->>'bound' is distinct from 'true' then raise exception 'annual binding'; end if;
  if not exists(select 1 from billing_stage.checkout_authorizations where session_id='cs_test_A' and business_id=b and price_id='price_stage_month') then raise exception 'durable mapping'; end if;
  if (select count(*) from billing_stage.checkout_authorizations)<>2 then raise exception 'unexpected additional authorizations'; end if;
  begin
    insert into billing_stage.checkout_offers(offer_id,token_sha256,business_id,plan,price_id,promo,created_at,offer_expires_at,session_expires_at)
      values('ba000000-0000-4000-8000-000000000035',repeat('e',64),b,'monthly','price_stage_month',true,t,t+interval '15 minutes',t+interval '1 hour');
    raise exception 'second introductory offer accepted';
  exception when unique_violation then null;
  end;
end; $test$;
reset role;
do $permissions$
begin
  if has_function_privilege('anon','public.resolve_billing_stage_offer(text)','execute')
    or has_function_privilege('authenticated','public.resolve_billing_stage_offer(text)','execute')
    or has_function_privilege('anon','public.bind_billing_stage_offer(uuid,text)','execute')
    or has_function_privilege('authenticated','public.bind_billing_stage_offer(uuid,text)','execute')
    or has_schema_privilege('anon','billing_stage','usage') then raise exception 'public offer access'; end if;
end; $permissions$;
rollback;
