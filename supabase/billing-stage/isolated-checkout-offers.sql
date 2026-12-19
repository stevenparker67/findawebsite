-- Sandbox only. Approved fixture listings receive opaque, short-lived checkout
-- offers. No production tables, payment links or active webhooks are changed.
create table billing_stage.checkout_offers (
  offer_id uuid primary key,
  token_sha256 text not null unique check(token_sha256 ~ '^[a-f0-9]{64}$'),
  business_id uuid not null references billing_stage.listings(business_id),
  plan text not null check(plan in ('monthly','annual')),
  price_id text not null check(price_id ~ '^price_[A-Za-z0-9_]+$'),
  promo boolean not null default false check(not promo or plan='monthly'),
  created_at timestamptz not null default date_trunc('second',now()),
  offer_expires_at timestamptz not null,
  session_expires_at timestamptz not null,
  session_id text unique references billing_stage.checkout_authorizations(session_id),
  check(offer_expires_at>created_at and offer_expires_at<=created_at+interval '30 minutes'),
  check(session_expires_at>=offer_expires_at+interval '30 minutes' and session_expires_at<=created_at+interval '2 hours'),
  check(created_at=date_trunc('second',created_at) and offer_expires_at=date_trunc('second',offer_expires_at) and session_expires_at=date_trunc('second',session_expires_at))
);
-- One introductory offer reservation per fixture business. Releasing an unused
-- reservation is deliberately not automatic in this sandbox implementation.
create unique index billing_stage_one_intro_offer on billing_stage.checkout_offers(business_id) where promo;
create index billing_stage_offer_business on billing_stage.checkout_offers(business_id);
alter table billing_stage.checkout_offers enable row level security;
revoke all on billing_stage.checkout_offers from public,anon,authenticated;
grant select,insert,update on billing_stage.checkout_offers to service_role;

create function public.resolve_billing_stage_offer(p_digest text)
returns jsonb language plpgsql stable security invoker set search_path=''
as $fn$
declare result jsonb;
begin
  if current_user <> 'service_role' then raise exception 'sandbox service role required' using errcode='42501'; end if;
  if p_digest is null or p_digest !~ '^[a-f0-9]{64}$' then return null; end if;
  select jsonb_build_object('offer_id',o.offer_id,'business_id',o.business_id,'approved',true,'plan',o.plan,'price_id',o.price_id,
      'promo',o.promo,'created_at',o.created_at,'offer_expires_at',o.offer_expires_at,'session_expires_at',o.session_expires_at)
    into result
    from billing_stage.checkout_offers o join billing_stage.listings l using(business_id)
    where o.token_sha256=p_digest and l.approved and o.created_at<=now() and now()<o.offer_expires_at;
  return result;
end; $fn$;
revoke all on function public.resolve_billing_stage_offer(text) from public,anon,authenticated;
grant execute on function public.resolve_billing_stage_offer(text) to service_role;

create function public.bind_billing_stage_offer(p_offer_id uuid,p_session_id text)
returns jsonb language plpgsql security invoker set search_path=''
as $fn$
declare o billing_stage.checkout_offers%rowtype;
begin
  if current_user <> 'service_role' then raise exception 'sandbox service role required' using errcode='42501'; end if;
  if p_session_id is null or p_session_id !~ '^cs_test_[A-Za-z0-9_]+$' then return jsonb_build_object('bound',false); end if;
  select co.* into o from billing_stage.checkout_offers co where co.offer_id=p_offer_id for update;
  if not found or o.created_at>now() or now()>=o.offer_expires_at or
    not exists(select 1 from billing_stage.listings l where l.business_id=o.business_id and l.approved) then
      return jsonb_build_object('bound',false);
  end if;
  if o.session_id is not null then return jsonb_build_object('bound',o.session_id=p_session_id); end if;
  -- Atomic unique-key check: never adopt a session that was granted to another offer.
  begin
    insert into billing_stage.checkout_authorizations(session_id,business_id,price_id)
      values(p_session_id,o.business_id,o.price_id);
    update billing_stage.checkout_offers set session_id=p_session_id where offer_id=p_offer_id;
  exception when unique_violation then return jsonb_build_object('bound',false);
  end;
  return jsonb_build_object('bound',true);
end; $fn$;
revoke all on function public.bind_billing_stage_offer(uuid,text) from public,anon,authenticated;
grant execute on function public.bind_billing_stage_offer(uuid,text) to service_role;
