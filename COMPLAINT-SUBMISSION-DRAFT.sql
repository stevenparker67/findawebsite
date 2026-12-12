-- Development draft only. Do not apply before endpoint abuse controls are ready.
begin;
create or replace function public.submit_complaint_internal(p_business uuid,p_category text,p_details text)
returns void language plpgsql security invoker set search_path='' as $$
declare v_name text;
begin
 if p_business is null or p_category is null or p_category not in ('misleading','fraud','service','details','other') or p_details is null or char_length(trim(p_details)) not between 1 and 2000 then
 raise exception 'Invalid report';
 end if;
 select business_name into v_name from public.businesses
 where id=p_business and approved=true and (payment_status='paid' or (founding_business=true and founding_slot is not null and free_until>now()));
 if not found then raise exception 'Listing unavailable'; end if;
 insert into public.business_complaints(business_id,business_name,category,details)
 values(p_business,v_name,p_category,trim(p_details));
end;
$$;
revoke all on function public.submit_complaint_internal(uuid,text,text) from public,anon,authenticated;
grant execute on function public.submit_complaint_internal(uuid,text,text) to service_role;
commit;
-- Requires server-side abuse controls, eligibility parity including paid expiry,
-- and rollback tests before deployment. Never expose service credentials.
