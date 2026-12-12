-- Development proposal only; do not execute on live database.
-- Read-only audit confirmed service_role lacks SELECT on id and UPDATE on payment_status.
begin;
grant select (id) on public.businesses to service_role;
grant update (payment_status) on public.businesses to service_role;
select has_column_privilege('service_role','public.businesses','id','SELECT') as id_read,
 has_column_privilege('service_role','public.businesses','payment_status','UPDATE') as payment_allowed,
 has_column_privilege('service_role','public.businesses','paid_until','UPDATE') as expiry_allowed,
 has_column_privilege('service_role','public.businesses','approved','UPDATE') as approval_allowed,
 has_column_privilege('service_role','public.businesses','founding_business','UPDATE') as founding_allowed,
 has_column_privilege('anon','public.businesses','payment_status','UPDATE') as public_payment_allowed;
rollback;
-- Expected true,true,true,false,false,false. Future suspension column excluded.
-- Test actual service-role RPC and webhook separately in isolated database. Not deployed or executed.
