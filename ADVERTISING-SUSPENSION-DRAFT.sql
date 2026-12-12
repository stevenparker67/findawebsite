-- Draft only. Not deployed. Owner authorization workflow must be implemented before activation.
begin;
alter table public.businesses add column suspended boolean not null default false;
-- Existing public registration column allowlist excludes suspended.
alter policy "Submit business registration" on public.businesses
with check (approved=false and payment_status='unpaid' and founding_business=false and free_until is null and founding_slot is null and paid_until is null and suspended=false);
alter policy "Read approved businesses" on public.businesses
using (approved=true and suspended=false and ((payment_status='paid' and paid_until>now()) or (founding_business=true and founding_slot is not null and free_until>now())));
-- Explicitly deny direct column writes by public and payment roles.
revoke insert(suspended), update(suspended) on public.businesses from public, anon, authenticated, service_role;
-- Verify inherited/table privileges separately. Review every other SELECT policy and endpoint.
-- No suspension RPC yet: owner identity, evidence and audit history required.
rollback;
