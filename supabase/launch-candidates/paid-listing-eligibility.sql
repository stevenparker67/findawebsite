-- LAUNCH CANDIDATE ONLY. Not a deployed migration.
-- Apply only after the production subscription writer reliably maintains paid_until,
-- all renewal/expiry/recovery tests pass, and existing paid records are reconciled.
begin;
do $$begin
 if exists(select 1 from public.businesses where approved and not owner_business and payment_status='paid' and paid_until is null) then
   raise exception 'Paid listing reconciliation required before enabling expiry enforcement';
 end if;
end$$;
alter policy "Read approved businesses" on public.businesses
 using (approved and (owner_business
   or (payment_status='paid' and paid_until>now())
   or (founding_business and founding_slot is not null and free_until>now())));
commit;
