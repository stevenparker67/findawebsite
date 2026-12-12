-- Draft only: deploy after Stripe renewal/cancellation integration is verified.
-- Keep existing administrator policy unchanged.
begin;
alter policy "Read approved businesses" on public.businesses
using (approved is true and ((payment_status='paid' and paid_until>now()) or (founding_business is true and founding_slot is not null and free_until>now())));
commit;
-- Ensure complaint eligibility uses the identical predicate.
-- Missing expiry fails closed. Cancellation must preserve paid status until entitlement ends.
-- Verify monthly/annual renewal, failed renewal, cancellation, complimentary expiry,
-- and reactivation before applying to production.
