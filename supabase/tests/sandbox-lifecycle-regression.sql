-- Regression suite for the isolated sandbox event journal.
-- Runs in a transaction; no test rows are retained.
begin;
insert into public.sandbox_stripe_lifecycle_events(event_id,event_type,event_created,subscription_id,subscription_status,cancel_at_period_end) values
('evt_fixture_active','customer.subscription.created',100,'sub_fixture_a','active',false),
('evt_fixture_cancel_plan','customer.subscription.updated',300,'sub_fixture_a','active',true);
insert into public.sandbox_stripe_lifecycle_events(event_id,event_type,event_created,subscription_id,invoice_id,paid_period_end) values
('evt_fixture_paid','invoice.paid',200,'sub_fixture_a','in_fixture_a','2027-01-01'),
('evt_fixture_fail','invoice.payment_failed',250,'sub_fixture_a','in_fixture_b',null);
do $$begin
if not exists(select 1 from public.sandbox_stripe_subscription_state where subscription_id='sub_fixture_a' and subscription_status='active' and cancel_at_period_end and paid_until='2027-01-01' and latest_invoice_status='failed') then raise exception 'failed: initial renewal and scheduled cancel';end if;
end$$;
insert into public.sandbox_stripe_lifecycle_events(event_id,event_type,event_created,subscription_id,invoice_id,paid_period_end) values
('evt_fixture_recover','invoice.paid',350,'sub_fixture_a','in_fixture_b','2027-02-01') on conflict(event_id) do nothing;
insert into public.sandbox_stripe_lifecycle_events(event_id,event_type,event_created,subscription_id,invoice_id,paid_period_end) values
('evt_fixture_recover','invoice.paid',350,'sub_fixture_a','in_fixture_b','2027-02-01'),
('evt_fixture_late_fail','invoice.payment_failed',360,'sub_fixture_a','in_fixture_b',null) on conflict(event_id) do nothing;
insert into public.sandbox_stripe_lifecycle_events(event_id,event_type,event_created,subscription_id,subscription_status,cancel_at_period_end) values
('evt_fixture_deleted','customer.subscription.deleted',400,'sub_fixture_a','canceled',false),
('evt_fixture_stale','customer.subscription.updated',390,'sub_fixture_a','active',false);
do $$begin
if not exists(select 1 from public.sandbox_stripe_subscription_state where subscription_id='sub_fixture_a' and subscription_status='canceled' and not cancel_at_period_end and paid_until='2027-02-01' and latest_invoice_status='paid') then raise exception 'failed: recovery, cancellation, delayed event';end if;
if (select count(*) from public.sandbox_stripe_lifecycle_events where event_id='evt_fixture_recover')<>1 then raise exception 'failed: duplicate';end if;
if has_table_privilege('anon','public.sandbox_stripe_lifecycle_events','SELECT') or has_table_privilege('authenticated','public.sandbox_stripe_lifecycle_events','INSERT') then raise exception 'unexpected public access';end if;
end$$;
rollback;
select 'PASS: lifecycle and access regression' as result, (select count(*) from public.sandbox_stripe_lifecycle_events where subscription_id='sub_fixture_a') as remaining_fixture_rows;
