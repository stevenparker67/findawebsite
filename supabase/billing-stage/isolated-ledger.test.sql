-- Run against the isolated sandbox ledger only. All synthetic data rolls back.
begin;
set local role service_role;
do $test$
declare
  biz_a uuid := 'ba000000-0000-4000-8000-000000000001';
  biz_b uuid := 'ba000000-0000-4000-8000-000000000002';
  biz_pending uuid := 'ba000000-0000-4000-8000-000000000003';
  base jsonb := '{"livemode":false,"event_created":1797612686,"subscription_id":"sub_stageA","price_id":"price_STAGE_MONTH","amount":199}';
  checkout jsonb;
  initial jsonb;
  renewal jsonb;
  pending_checkout jsonb;
  pending_invoice jsonb;
  result text;
  visible boolean;
begin
  insert into billing_stage.listings values(biz_a,true),(biz_b,true),(biz_pending,false);
  insert into billing_stage.checkout_authorizations values
    ('cs_test_stageA',biz_a,'price_STAGE_MONTH'),('cs_test_stageP',biz_pending,'price_STAGE_MONTH');
  checkout := base||jsonb_build_object('kind','checkout','event_id','evt_stage_checkout','invoice_id','in_stage_initial',
    'business_id',biz_a,'session_id','cs_test_stageA');
  initial := base||'{"kind":"initial","event_id":"evt_stage_initial","invoice_id":"in_stage_initial","starts_at":"2030-01-01T00:00:00Z","ends_at":"2030-02-01T00:00:00Z"}';
  renewal := base||'{"kind":"renewal","event_id":"evt_stage_renewal","invoice_id":"in_stage_renewal","starts_at":"2030-02-10T00:00:00Z","ends_at":"2030-03-10T00:00:00Z"}';

  -- Stripe can deliver renewal and initial events before checkout.
  if public.record_billing_stage_event(renewal)->>'outcome' <> 'stored' then raise exception 'renewal-first storage'; end if;
  if public.record_billing_stage_event(initial)->>'outcome' <> 'stored' then raise exception 'initial storage'; end if;
  if exists(select 1 from billing_stage.access_at('2030-01-10') where paid_listing_visible) then raise exception 'unlinked invoice visible'; end if;
  -- Altering a client reference cannot move a valid checkout to another business.
  result := public.record_billing_stage_event(checkout||jsonb_build_object('event_id','evt_stage_tamper','business_id',biz_b))->>'outcome';
  if result <> 'conflict' then raise exception 'tampered business reference accepted'; end if;
  if public.record_billing_stage_event(checkout)->>'outcome' <> 'stored' then raise exception 'authorized checkout'; end if;
  select paid_listing_visible into visible from billing_stage.access_at('2030-01-10') where business_id=biz_a;
  if visible is distinct from true then raise exception 'matched approved payment not visible'; end if;
  if exists(select 1 from billing_stage.access_at('2030-01-10') where business_id=biz_b and paid_listing_visible) then raise exception 'cross-business activation'; end if;
  -- Paid periods independently determine access: exact boundary, gap, later
  -- renewal, and expiry. Future invoices cannot bridge an unpaid gap.
  if exists(select 1 from billing_stage.access_at('2030-02-01T00:00:00Z') where paid_listing_visible) then raise exception 'initial expiry boundary'; end if;
  if exists(select 1 from billing_stage.access_at('2030-02-05') where paid_listing_visible) then raise exception 'unpaid gap visible'; end if;
  if not exists(select 1 from billing_stage.access_at('2030-02-10T00:00:00Z') where business_id=biz_a and paid_listing_visible and paid_until='2030-03-10T00:00:00Z') then raise exception 'renewal window missing'; end if;
  if exists(select 1 from billing_stage.access_at('2030-03-10T00:00:00Z') where paid_listing_visible) then raise exception 'renewal expiry boundary'; end if;

  -- Retry after process/network failure and multiple signed events for same object.
  if public.record_billing_stage_event(checkout)->>'outcome' <> 'duplicate' then raise exception 'same event replay'; end if;
  if public.record_billing_stage_event(checkout||'{"event_id":"evt_stage_retry","event_created":1797612687}')->>'outcome' <> 'duplicate' then raise exception 'same checkout different event ID'; end if;
  if public.record_billing_stage_event(renewal||'{"event_id":"evt_stage_invoice_retry","event_created":1797612688}')->>'outcome' <> 'duplicate' then raise exception 'same invoice different event ID'; end if;
  if public.record_billing_stage_event(initial||'{"event_id":"evt_stage_invoice_conflict","amount":99}')->>'outcome' <> 'conflict' then raise exception 'conflicting invoice rewritten'; end if;
  if public.record_billing_stage_event(checkout||'{"amount":99}')->>'outcome' <> 'conflict' then raise exception 'same event tampering'; end if;
  if public.record_billing_stage_event(checkout||'{"event_id":"evt_stage_competing","subscription_id":"sub_OTHER","invoice_id":"in_OTHER"}')->>'outcome' <> 'conflict' then raise exception 'checkout reused across subscriptions'; end if;
  if (select count(*) from billing_stage.inputs) <> 3 then raise exception 'duplicate or conflict altered canonical inputs'; end if;
  if not exists(select 1 from billing_stage.receipts where event_id='evt_stage_tamper' and outcome='conflict') then raise exception 'conflict not recorded durably'; end if;

  pending_checkout:=checkout||jsonb_build_object('event_id','evt_stage_pending_checkout','subscription_id','sub_stageP',
      'invoice_id','in_stage_pending','business_id',biz_pending,'session_id','cs_test_stageP');
  pending_invoice:=initial||'{"event_id":"evt_stage_pending_invoice","subscription_id":"sub_stageP","invoice_id":"in_stage_pending"}';
  if public.record_billing_stage_event(pending_checkout)->>'outcome' <> 'stored' then raise exception 'pending checkout retention'; end if;
  if public.record_billing_stage_event(pending_invoice)->>'outcome' <> 'stored' then raise exception 'pending invoice retention'; end if;
  if exists(select 1 from billing_stage.access_at('2030-01-10') where business_id=biz_pending and paid_listing_visible) then raise exception 'unapproved listing published'; end if;
  update billing_stage.listings set approved=true where business_id=biz_pending;
  if not exists(select 1 from billing_stage.access_at('2030-01-10') where business_id=biz_pending and paid_listing_visible) then raise exception 'approval fails to enable matched listing'; end if;
  begin
    perform public.record_billing_stage_event(checkout||'{"livemode":true,"event_id":"evt_stage_live"}');
    raise exception 'live event accepted into sandbox';
  exception when invalid_parameter_value then null;
  end;
end; $test$;
reset role;
do $permissions$
begin
  if has_function_privilege('anon','public.record_billing_stage_event(jsonb)','execute')
    or has_function_privilege('authenticated','public.record_billing_stage_event(jsonb)','execute')
    or has_schema_privilege('anon','billing_stage','usage')
    or has_schema_privilege('authenticated','billing_stage','usage') then
    raise exception 'public access to isolated billing stage';
  end if;
  if not has_function_privilege('service_role','public.record_billing_stage_event(jsonb)','execute') then
    raise exception 'service role access missing';
  end if;
end; $permissions$;
rollback;
