-- Complete the agreed free-listing notification cadence. Preserve the existing
-- admin-only API and recorded notices. No email delivery is enabled here.
alter table private.founding_notices
  drop constraint founding_notices_days_before_check,
  add constraint founding_notices_days_before_check check(days_before in (0,1,7,30));

create function private.founding_notice_stage(p_expires timestamptz,p_now timestamptz)
returns integer language sql immutable security invoker set search_path=''
as $fn$
 select case
   when p_expires is null or p_now is null or p_expires <= p_now-interval '7 days' then null
   when p_expires <= p_now then 0
   when (p_expires at time zone 'Europe/London')::date-(p_now at time zone 'Europe/London')::date <= 1 then 1
   when (p_expires at time zone 'Europe/London')::date-(p_now at time zone 'Europe/London')::date <= 7 then 7
   when (p_expires at time zone 'Europe/London')::date-(p_now at time zone 'Europe/London')::date <= 30 then 30
 end
$fn$;
revoke all on function private.founding_notice_stage(timestamptz,timestamptz) from public,anon,authenticated;

create or replace function private.founding_reminders(p_id uuid,p_days integer,p_expires timestamptz)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare today date:=(now() at time zone 'Europe/London')::date; records jsonb;
begin
 if auth.uid() is null or not exists(select from public.admin_memberships where user_id=auth.uid()) then
  raise exception 'Administrator required' using errcode='42501';
 end if;
 with eligible as (
  select id,business_name,email,coalesce(guest_until,free_until) free_until,
    (coalesce(guest_until,free_until) at time zone 'Europe/London')::date-today remaining
  from public.businesses
  where approved and ((founding_business and founding_slot is not null) or guest_months is not null)
    and coalesce(guest_until,free_until)>now()-interval '7 days'
    and owner_business is not true and payment_status is distinct from 'paid'
 ), due as (
  select *,private.founding_notice_stage(free_until,now()) stage from eligible
 )
 select coalesce(jsonb_agg(jsonb_build_object('id',id,'name',business_name,'expires',free_until,
    'remaining',remaining,'stage',stage,'contact',case when stage is not null then email end,
    'recorded',n.marked_at,'stats',private.listing_click_stats(d.id)) order by free_until,id),'[]') into records
 from due d left join private.founding_notices n on n.bid=d.id and n.expires=d.free_until and n.days_before=d.stage;
 if p_id is not null then
  if not exists(select from jsonb_array_elements(records) j where (j->>'id')::uuid=p_id
    and (j->>'stage')::int=p_days and (j->>'expires')::timestamptz=p_expires) then raise exception 'Notice no longer due';end if;
  insert into private.founding_notices values(p_id,p_expires,p_days,auth.uid(),now()) on conflict do nothing;
  return private.founding_reminders(null,null,null);
 end if;
 return records;
end; $fn$;
