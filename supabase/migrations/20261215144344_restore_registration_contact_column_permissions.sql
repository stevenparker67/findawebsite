-- Permit only fields already submitted by the existing registration form.
-- Existing RLS policies and approval, payment and expiry permissions are unchanged.
grant insert (business_type, public_phone, service_24_hours) on public.businesses to anon, authenticated;
