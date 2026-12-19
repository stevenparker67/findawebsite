-- SANDBOX ONLY. Separate schema; no writes/references to the production businesses,
-- subscriptions, payments or existing sandbox tables. No credential material.
create schema billing_stage;
revoke all on schema billing_stage from public, anon, authenticated;
grant usage on schema billing_stage to service_role;

create table billing_stage.listings (
  business_id uuid primary key,
  approved boolean not null default false
);
create table billing_stage.checkout_authorizations (
  session_id text primary key check (session_id ~ '^cs_test_[A-Za-z0-9_]+$'),
  business_id uuid not null references billing_stage.listings(business_id),
  price_id text not null check (price_id ~ '^price_[A-Za-z0-9_]+$')
);
create table billing_stage.receipts (
  event_id text primary key check (event_id ~ '^evt_[A-Za-z0-9_]+$'),
  payload jsonb not null,
  outcome text not null check (outcome in ('stored','duplicate','conflict')),
  received_at timestamptz not null default now()
);
create table billing_stage.inputs (
  event_id text primary key references billing_stage.receipts(event_id),
  kind text not null check (kind in ('checkout','initial','renewal')),
  subscription_id text not null check (subscription_id ~ '^sub_[A-Za-z0-9_]+$'),
  invoice_id text not null check (invoice_id ~ '^in_[A-Za-z0-9_]+$'),
  price_id text not null check (price_id ~ '^price_[A-Za-z0-9_]+$'),
  amount integer not null check (amount in (99,199,1499)),
  business_id uuid references billing_stage.listings(business_id),
  session_id text references billing_stage.checkout_authorizations(session_id),
  starts_at timestamptz,
  ends_at timestamptz,
  payload jsonb not null,
  check (
    (kind='checkout' and business_id is not null and session_id is not null and starts_at is null and ends_at is null)
    or
    (kind in ('initial','renewal') and business_id is null and session_id is null and starts_at is not null and ends_at is not null
      and isfinite(starts_at) and isfinite(ends_at) and ends_at>starts_at and ends_at<=starts_at+interval '367 days'
      and (kind<>'renewal' or amount<>99))
  )
);
create unique index billing_stage_checkout_session on billing_stage.inputs(session_id) where kind='checkout';
create unique index billing_stage_checkout_invoice on billing_stage.inputs(invoice_id) where kind='checkout';
create unique index billing_stage_paid_invoice on billing_stage.inputs(invoice_id) where kind in ('initial','renewal');
create unique index billing_stage_subscription_checkout on billing_stage.inputs(subscription_id) where kind='checkout';
create unique index billing_stage_subscription_initial on billing_stage.inputs(subscription_id) where kind='initial';
create index billing_stage_subscription_periods on billing_stage.inputs(subscription_id, price_id, starts_at) where kind in ('initial','renewal');
create index billing_stage_authorized_business on billing_stage.checkout_authorizations(business_id);
create index billing_stage_input_business on billing_stage.inputs(business_id);

alter table billing_stage.listings enable row level security;
alter table billing_stage.checkout_authorizations enable row level security;
alter table billing_stage.receipts enable row level security;
alter table billing_stage.inputs enable row level security;
revoke all on all tables in schema billing_stage from public, anon, authenticated;
grant select,insert,update on billing_stage.listings,billing_stage.checkout_authorizations to service_role;
grant select,insert on billing_stage.receipts,billing_stage.inputs to service_role;

-- This sandbox-only RPC requires service-role authentication. SECURITY INVOKER
-- means it cannot gain privileges of postgres or bypass another caller's RLS.
-- One sandbox-specific transaction lock serializes reconciliation to avoid
-- duplicate/competing links even when Stripe sends events concurrently.
create function public.record_billing_stage_event(p_row jsonb)
returns jsonb language plpgsql security invoker
set search_path=''
as $fn$
declare
  k text := p_row->>'kind';
  e text := p_row->>'event_id';
  s text := p_row->>'subscription_id';
  i text := p_row->>'invoice_id';
  p text := p_row->>'price_id';
  a integer;
  b uuid;
  cs text;
  st timestamptz;
  en timestamptz;
  old billing_stage.receipts%rowtype;
  prior billing_stage.inputs%rowtype;
  result text := 'stored';
begin
  if current_user <> 'service_role' then
    raise exception 'sandbox service role required' using errcode='42501';
  end if;
  if jsonb_typeof(p_row) is distinct from 'object'
    or p_row->'livemode' is distinct from 'false'::jsonb
    or k is null or k not in ('checkout','initial','renewal')
    or e is null or e !~ '^evt_[A-Za-z0-9_]+$'
    or s is null or s !~ '^sub_[A-Za-z0-9_]+$'
    or i is null or i !~ '^in_[A-Za-z0-9_]+$'
    or p is null or p !~ '^price_[A-Za-z0-9_]+$'
    or jsonb_typeof(p_row->'amount') is distinct from 'number'
    or (p_row->>'amount') not in ('99','199','1499')
    or jsonb_typeof(p_row->'event_created') is distinct from 'number'
    or (p_row->>'event_created') !~ '^[0-9]{1,12}$'
    or (p_row->>'event_created')::bigint not between 1 and 253402300798 then
    raise exception 'invalid test payment input' using errcode='22023';
  end if;
  a := (p_row->>'amount')::integer;
  if k='checkout' then
    b := (p_row->>'business_id')::uuid;
    cs := p_row->>'session_id';
    if b is null or cs is null or cs !~ '^cs_test_[A-Za-z0-9_]+$'
      or p_row ? 'starts_at' or p_row ? 'ends_at' then
      raise exception 'invalid sandbox checkout' using errcode='22023';
    end if;
  else
    st := (p_row->>'starts_at')::timestamptz;
    en := (p_row->>'ends_at')::timestamptz;
    if st is null or en is null or not isfinite(st) or not isfinite(en) or en<=st
      or en>st+(case when a=1499 then interval '367 days' else interval '32 days' end)
      or (k='renewal' and a=99) or p_row ? 'business_id' or p_row ? 'session_id' then
      raise exception 'invalid sandbox invoice period' using errcode='22023';
    end if;
  end if;
  perform pg_catalog.pg_advisory_xact_lock(19582601,1219);
  select * into old from billing_stage.receipts where event_id=e;
  if found then
    return jsonb_build_object('outcome',case when old.payload=p_row then
      case when old.outcome='conflict' then 'conflict' else 'duplicate' end
      else 'conflict' end);
  end if;
  -- Different event IDs may report the same Stripe object. Deduplicate only
  -- identical canonical content; never overwrite an original accepted input.
  select * into prior from billing_stage.inputs x where
    (k='checkout' and x.kind='checkout' and
      (x.session_id=cs or x.invoice_id=i or x.subscription_id=s))
    or (k in ('initial','renewal') and x.kind in ('initial','renewal') and
      (x.invoice_id=i or (k='initial' and x.kind='initial' and x.subscription_id=s)))
    order by x.event_id limit 1;
  if found then
    result := case when (prior.payload - 'event_id' - 'event_created') =
      (p_row - 'event_id' - 'event_created') then 'duplicate' else 'conflict' end;
  end if;
  if result='stored' and k='checkout' and not exists (
    select 1 from billing_stage.checkout_authorizations ca
    where ca.session_id=cs and ca.business_id=b and ca.price_id=p
  ) then result := 'conflict'; end if;
  -- Both event orders must agree. An invoice alone cannot create a listing link.
  if result='stored' and exists(
    select 1 from billing_stage.inputs x
    where (k='checkout' and x.kind='initial' or k='initial' and x.kind='checkout')
      and (x.subscription_id=s or x.invoice_id=i)
      and (x.subscription_id<>s or x.invoice_id<>i or x.price_id<>p or x.amount<>a)
  ) then result := 'conflict'; end if;
  insert into billing_stage.receipts(event_id,payload,outcome) values(e,p_row,result);
  if result='stored' then
    insert into billing_stage.inputs(event_id,kind,subscription_id,invoice_id,price_id,amount,
      business_id,session_id,starts_at,ends_at,payload)
      values(e,k,s,i,p,a,b,cs,st,en,p_row);
  end if;
  return jsonb_build_object('outcome',result);
end; $fn$;
revoke all on function public.record_billing_stage_event(jsonb) from public,anon,authenticated;
grant execute on function public.record_billing_stage_event(jsonb) to service_role;

-- Only independently matched initial invoices associate a subscription with a
-- business. Renewals extend only their own paid window; gaps never grant access.
create view billing_stage.paid_periods with (security_invoker=true) as
with initial_links as (
  select c.business_id,i.subscription_id,i.price_id,i.invoice_id,i.starts_at,i.ends_at
  from billing_stage.inputs c join billing_stage.inputs i
    on c.subscription_id=i.subscription_id and c.invoice_id=i.invoice_id
    and c.price_id=i.price_id and c.amount=i.amount
  where c.kind='checkout' and i.kind='initial'
)
select * from initial_links
union all
select l.business_id,r.subscription_id,r.price_id,r.invoice_id,r.starts_at,r.ends_at
from initial_links l join billing_stage.inputs r
  on r.subscription_id=l.subscription_id and r.price_id=l.price_id
  and r.starts_at>=l.ends_at
where r.kind='renewal';
revoke all on billing_stage.paid_periods from public,anon,authenticated;
grant select on billing_stage.paid_periods to service_role;

create function billing_stage.access_at(p_time timestamptz)
returns table(business_id uuid, paid_listing_visible boolean, paid_until timestamptz)
language sql stable security invoker set search_path=''
as $fn$
  select l.business_id,
    l.approved and coalesce(bool_or(p.starts_at<=p_time and p_time<p.ends_at),false),
    max(p.ends_at) filter(where p.starts_at<=p_time and p_time<p.ends_at)
  from billing_stage.listings l left join billing_stage.paid_periods p using(business_id)
  group by l.business_id,l.approved
$fn$;
revoke all on function billing_stage.access_at(timestamptz) from public,anon,authenticated;
grant execute on function billing_stage.access_at(timestamptz) to service_role;
