-- Development proposal only; do not execute on live database.
-- Existing service_role UPDATE grant on paid_until is retained.
-- Grant only the additional column needed by the existing webhook and entitlement writer.
begin;
grant update (payment_status) on public.businesses to service_role;
-- Verify effective privileges, including inherited grants, before commit.
select has_column_privilege('service_role','public.businesses','payment_status','UPDATE') as payment_allowed,
       has_column_privilege('service_role','public.businesses','paid_until','UPDATE') as expiry_allowed,
       has_column_privilege('service_role','public.businesses','approved','UPDATE') as approval_allowed,
       has_column_privilege('anon','public.businesses','payment_status','UPDATE') as public_payment_allowed;
rollback;
-- Expected true,true,false,false. Future suspension column must not be granted.
-- This is column-level defense, not a claim that service_role is globally least privilege.
-- Verify SELECT requirements and actual service-role RPC in isolated testing before deployment.
