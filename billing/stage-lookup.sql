-- Release candidate only. Sandbox service lookup for signed checkout events.
-- This is NOT a live billing migration.
begin;
create or replace function public.lookup_billing_stage_bound_offer(p_offer_id uuid,p_session_id text)
returns jsonb language sql stable security invoker set search_path = ''
as $$
  select jsonb_build_object('offer_id',o.offer_id,'business_id',o.business_id,'approved',true,
    'plan',o.plan,'price_id',o.price_id,'promo',o.promo,'created_at',o.created_at,
    'offer_expires_at',o.offer_expires_at,'session_expires_at',o.session_expires_at,'session_id',o.session_id)
  from billing_stage.checkout_offers o
  join billing_stage.listings l using(business_id)
  join billing_stage.checkout_authorizations a on a.session_id=o.session_id and a.business_id=o.business_id and a.price_id=o.price_id
  where current_user='service_role' and l.approved and o.offer_id=p_offer_id
    and o.session_id=p_session_id and p_session_id ~ '^cs_test_[A-Za-z0-9_]+$'
$$;
revoke all on function public.lookup_billing_stage_bound_offer(uuid,text) from public,anon,authenticated;
grant execute on function public.lookup_billing_stage_bound_offer(uuid,text) to service_role;
commit;
