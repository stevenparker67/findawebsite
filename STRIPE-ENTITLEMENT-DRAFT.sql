-- Draft: do not deploy until subscription mapping and invoice validation are tested.
-- Atomic monotonic entitlement extension, callable only by trusted server.
begin;
create or replace function public.extend_paid_advertising_internal(p_business uuid,p_period_end timestamptz)
returns void language plpgsql security invoker set search_path='' as $$
begin
 if p_business is null or p_period_end is null or not isfinite(p_period_end) then
  raise exception 'Invalid entitlement';
 end if;
 update public.businesses
 set paid_until=greatest(paid_until,p_period_end), payment_status='paid'
 where id=p_business and p_period_end>now();
end;
$$;
revoke all on function public.extend_paid_advertising_internal(uuid,timestamptz) from public,anon,authenticated;
grant execute on function public.extend_paid_advertising_internal(uuid,timestamptz) to service_role;
commit;
-- Caller must validate signed live invoice, approved product/price, subscription
-- ownership, paid recurring invoice line and period end; never trust browser values.
-- Duplicate or older events cannot add time or shorten an existing entitlement.
-- Refund/dispute handling and separate advertising suspension must be designed
-- so a delayed paid invoice cannot override an enforcement decision.
