create table public.sandbox_stripe_lifecycle_events (
 event_id text primary key check (event_id like 'evt_%'),
 event_type text not null check(event_type in ('customer.subscription.created','customer.subscription.updated','customer.subscription.deleted','invoice.paid','invoice.payment_failed')),
 event_created bigint not null check(event_created>0),
 subscription_id text not null check(subscription_id like 'sub_%'),
 invoice_id text,
 subscription_status text,
 cancel_at_period_end boolean,
 paid_period_end timestamptz,
 received_at timestamptz not null default now(),
 check ((event_type like 'invoice.%' and invoice_id is not null and invoice_id like 'in_%' and subscription_status is null and cancel_at_period_end is null) or (event_type like 'customer.subscription.%' and invoice_id is null and subscription_status is not null and paid_period_end is null)),
 check (event_type='invoice.paid' or paid_period_end is null)
);
alter table public.sandbox_stripe_lifecycle_events enable row level security;
revoke all on public.sandbox_stripe_lifecycle_events from public,anon,authenticated;
grant select,insert on public.sandbox_stripe_lifecycle_events to service_role;
create index sandbox_lifecycle_subscription_idx on public.sandbox_stripe_lifecycle_events(subscription_id,event_created desc);
create view public.sandbox_stripe_subscription_state with (security_invoker=true) as
with ids as (select distinct subscription_id from public.sandbox_stripe_lifecycle_events),
sub as (select distinct on(subscription_id) subscription_id,subscription_status,cancel_at_period_end,event_created from public.sandbox_stripe_lifecycle_events where event_type like 'customer.subscription.%' order by subscription_id,(event_type='customer.subscription.deleted') desc,event_created desc,event_id desc),
inv as (select distinct on(subscription_id,invoice_id) subscription_id,invoice_id,event_type,event_created from public.sandbox_stripe_lifecycle_events where event_type like 'invoice.%' order by subscription_id,invoice_id,(event_type='invoice.paid') desc,event_created desc,event_id desc),
lastinv as (select distinct on(subscription_id) subscription_id,event_type,invoice_id,event_created from inv order by subscription_id,event_created desc,(event_type='invoice.paid') desc,invoice_id desc),
paid as (select subscription_id,max(paid_period_end) as paid_until from public.sandbox_stripe_lifecycle_events where event_type='invoice.paid' group by subscription_id)
select ids.subscription_id,coalesce(sub.subscription_status,'unknown') as subscription_status,coalesce(sub.cancel_at_period_end,false) as cancel_at_period_end,paid.paid_until,lastinv.invoice_id as latest_invoice_id,case lastinv.event_type when 'invoice.paid' then 'paid' when 'invoice.payment_failed' then 'failed' else 'unknown' end as latest_invoice_status
from ids left join sub using(subscription_id) left join lastinv using(subscription_id) left join paid using(subscription_id);
revoke all on public.sandbox_stripe_subscription_state from public,anon,authenticated;
grant select on public.sandbox_stripe_subscription_state to service_role;
