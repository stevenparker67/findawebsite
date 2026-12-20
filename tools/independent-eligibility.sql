-- Sandbox migration. Deploy with the matching application and review forms.
begin;
-- Abort if either underlying workflow changed since this migration was prepared.
do $guard$
begin
 if (select prosrc from pg_proc where oid='private.apply_listing(jsonb,text)'::regprocedure)
    is distinct from $apply$
declare v_id uuid:=(p_data->>'id')::uuid;
begin
 if p_plan in ('guest3','guest6') then
   if v_id is null then raise exception 'Application ID required'; end if;
   update private.guest_invites set used_by=v_id,used_at=now()
    where digest=sha256(convert_to(p_data->>'invite','UTF8')) and used_at is null and expires_at>now() and p_plan='guest'||months::text;
   if not found then raise exception 'Invalid or expired invitation'; end if;
 elsif p_plan is distinct from 'founding' then
   raise exception 'Paid registration is temporarily paused. Please refresh to apply for a free founding place.';
 end if;
 if p_plan is null or p_plan not in ('monthly','yearly','founding','guest3','guest6') or coalesce(p_data->>'business_type','') not in ('mobile','physical','online') then raise exception 'Invalid application'; end if;
 if coalesce(length(p_data->>'business_name'),0) not between 1 and 150
 or coalesce(length(p_data->>'category'),0) not between 1 and 100
 or coalesce(length(p_data->>'description'),0) not between 1 and 500
 or (p_data->>'business_name') !~ '[^[:space:]]'
 or (p_data->>'category') !~ '[^[:space:]]'
 or (p_data->>'description') !~ '[^[:space:]]'
 or (p_data->>'business_name') ~ '[[:cntrl:]]'
 or (p_data->>'category') ~ '[[:cntrl:]]'
 or (p_data->>'business_type'<>'online' and coalesce(p_data->>'location','') !~ '[^[:space:]]')
 or length(p_data->>'email')>254
 or coalesce(p_data->>'email','') !~ '^[^@[:space:][:cntrl:]]+@[^@[:space:][:cntrl:]]+$'
 or length(p_data->>'website')>2048
 or coalesce(p_data->>'website','') !~* '^https?://[a-z0-9-]+(\.[a-z0-9-]+)+(:[0-9]{1,5})?([/?#][^[:space:][:cntrl:]]*)?$'
 or position(chr(92) in p_data->>'website')>0
 then raise exception 'Check the application details'; end if;
 perform set_config('app.listing_plan',p_plan,true);
 insert into public.businesses(id,business_name,website,email,category,location,business_type,public_phone,service_24_hours,description,founding_requested,guest_months,photo_jpeg)
 values(v_id,p_data->>'business_name',p_data->>'website',p_data->>'email',p_data->>'category',case when p_data->>'business_type'='online' then 'UK Online' else p_data->>'location' end,p_data->>'business_type',p_data->>'public_phone',coalesce((p_data->>'service_24_hours')::boolean,false),p_data->>'description',p_plan='founding',case p_plan when 'guest3' then 3 when 'guest6' then 6 end,p_data->>'photo_jpeg');
 perform set_config('app.listing_plan','',true);
 if p_data->>'discovery_source' is not null then
   begin
     perform private.discovery_count(p_data->>'discovery_source',true);
   exception when others then null;
   end;
 end if;

 if exists(select from private.trade_queue where bid=v_id and blocked is not null) then return 'waiting';end if;
 return 'received';
end$apply$
 or (select prosrc from pg_proc where oid='private.review_business(uuid,text,text,boolean,boolean,boolean)'::regprocedure)
    is distinct from $review$
declare
  app public.businesses%rowtype;
  v_area_key text;
  place_number integer;
begin
if auth.uid() is null or not exists(select 1 from public.admin_memberships where user_id=auth.uid()) then raise exception 'Administrator access required' using errcode='42501'; end if;
if p_decision is null or p_decision not in ('approved','rejected') or p_reason is null or length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Invalid decision or reason'; end if;
if p_decision='approved' and not (coalesce(p_identity,false) and coalesce(p_contact,false) and coalesce(p_listing,false)) then raise exception 'Verification incomplete'; end if;
select * into app from public.businesses where id=p_id and approved=false for update;
if not found then raise exception 'Pending application not found'; end if;
if exists(select 1 from public.business_review_history where business_id=p_id) then raise exception 'Application already reviewed'; end if;
insert into public.business_review_history(business_id,reviewer_id,decision,reason,identity_checked,contact_checked,listing_checked) values(p_id,auth.uid(),p_decision,btrim(p_reason),coalesce(p_identity,false),coalesce(p_contact,false),coalesce(p_listing,false));
if p_decision='approved' and app.guest_months is not null then
  if app.payment_status is distinct from 'unpaid' or app.guest_until is not null or not exists(select from private.guest_invites where used_by=p_id and months=app.guest_months and used_at is not null) then raise exception 'Invalid guest application';end if;
  update public.businesses set approved=true,guest_until=((now() at time zone 'Europe/London')+make_interval(months=>app.guest_months)) at time zone 'Europe/London' where id=p_id;
elsif p_decision='approved' and app.founding_requested then
  if app.owner_business or app.payment_status <> 'unpaid' or app.founding_slot is not null then raise exception 'Ineligible founding application'; end if;
  v_area_key := case when app.business_type='online' then 'uk online'
    else private.founding_town(app.location) end;
  if length(v_area_key) not between 2 and 100 then raise exception 'Check the first town before approval'; end if;
  perform pg_advisory_xact_lock(hashtextextended('founding:'||v_area_key,0));
  select n into place_number from generate_series(1,50) n where not exists
    (select 1 from public.founding_allocations a where a.area_key=v_area_key and a.slot=n) order by n limit 1;
  if place_number is null then raise exception 'All 50 founding places allocated for this location'; end if;
  update public.businesses set approved=true,founding_business=true,founding_area=v_area_key,
    founding_slot=place_number,free_until=now()+interval '12 months' where id=p_id;
else
  update public.businesses set approved=(p_decision='approved') where id=p_id;
end if;
end; $review$
 then raise exception 'Workflow changed. Reconcile the migration before applying.';
 end if;
end $guard$;

-- Comparison counts only. A shared site or contact is a review signal, never a decision.
create function private.related_applications() returns table(bid uuid, signals jsonb)
language sql stable security invoker set search_path='' as $body$
 with keys as (
   select b.id,b.approved,
     nullif(regexp_replace(split_part(split_part(lower(btrim(b.website)),'://',2),'/',1),'^www\.|:[0-9]+$','','g'),'') host,
     nullif(lower(btrim(b.email)),'') mail,
     nullif(regexp_replace(lower(b.business_name),'[^[:alnum:]]','','g'),'') title,
     regexp_replace(regexp_replace(b.public_phone,'[^0-9]','','g'),'^(0044|44)','0') phone
   from public.businesses b
   where b.approved or not exists(select 1 from public.business_review_history h where h.business_id=b.id)
 ), counts as (
   select *,count(*) over(partition by host)-1 sites,
     count(*) over(partition by mail)-1 emails,
     count(*) over(partition by title)-1 names,
     count(*) over(partition by phone)-1 phones
   from keys
 )
 select id,jsonb_strip_nulls(jsonb_build_object(
   'website',case when host is not null and sites>0 then sites end,
   'email',case when mail is not null and emails>0 then emails end,
   'name',case when title is not null and names>0 then names end,
   'phone',case when length(phone)>=10 and phones>0 then phones end))
 from counts where not approved
$body$;
revoke all on function private.related_applications() from public,anon,authenticated,service_role;
create function public.application_matches() returns jsonb
language plpgsql stable security definer set search_path='' as $body$
begin
 if auth.uid() is null or not exists(select 1 from public.admin_memberships where user_id=auth.uid()) then
   raise exception 'Administrator access required' using errcode='42501';
 end if;
 return coalesce((select jsonb_object_agg(bid,signals) from private.related_applications() where signals<>'{}'::jsonb),'{}'::jsonb);
end $body$;
revoke all on function public.application_matches() from public,anon,authenticated,service_role;
grant execute on function public.application_matches() to authenticated;

alter table public.business_review_history add column independent_checked boolean, add column reviewed_matches jsonb;
CREATE OR REPLACE FUNCTION private.apply_listing(p_data jsonb, p_plan text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid:=(p_data->>'id')::uuid;
begin
 if p_plan in ('founding','guest3','guest6') and (p_data->'independent') is distinct from 'true'::jsonb then
   raise exception 'Confirm small independent UK business eligibility';
 end if;
 if p_plan in ('guest3','guest6') then
   if v_id is null then raise exception 'Application ID required'; end if;
   update private.guest_invites set used_by=v_id,used_at=now()
    where digest=sha256(convert_to(p_data->>'invite','UTF8')) and used_at is null and expires_at>now() and p_plan='guest'||months::text;
   if not found then raise exception 'Invalid or expired invitation'; end if;
 elsif p_plan is distinct from 'founding' then
   raise exception 'Paid registration is temporarily paused. Please refresh to apply for a free founding place.';
 end if;
 if p_plan is null or p_plan not in ('monthly','yearly','founding','guest3','guest6') or coalesce(p_data->>'business_type','') not in ('mobile','physical','online') then raise exception 'Invalid application'; end if;
 if coalesce(length(p_data->>'business_name'),0) not between 1 and 150
 or coalesce(length(p_data->>'category'),0) not between 1 and 100
 or coalesce(length(p_data->>'description'),0) not between 1 and 500
 or (p_data->>'business_name') !~ '[^[:space:]]'
 or (p_data->>'category') !~ '[^[:space:]]'
 or (p_data->>'description') !~ '[^[:space:]]'
 or (p_data->>'business_name') ~ '[[:cntrl:]]'
 or (p_data->>'category') ~ '[[:cntrl:]]'
 or (p_data->>'business_type'<>'online' and coalesce(p_data->>'location','') !~ '[^[:space:]]')
 or length(p_data->>'email')>254
 or coalesce(p_data->>'email','') !~ '^[^@[:space:][:cntrl:]]+@[^@[:space:][:cntrl:]]+$'
 or length(p_data->>'website')>2048
 or coalesce(p_data->>'website','') !~* '^https?://[a-z0-9-]+(\.[a-z0-9-]+)+(:[0-9]{1,5})?([/?#][^[:space:][:cntrl:]]*)?$'
 or position(chr(92) in p_data->>'website')>0
 then raise exception 'Check the application details'; end if;
 perform set_config('app.listing_plan',p_plan,true);
 insert into public.businesses(id,business_name,website,email,category,location,business_type,public_phone,service_24_hours,description,founding_requested,guest_months,photo_jpeg)
 values(v_id,p_data->>'business_name',p_data->>'website',p_data->>'email',p_data->>'category',case when p_data->>'business_type'='online' then 'UK Online' else p_data->>'location' end,p_data->>'business_type',p_data->>'public_phone',coalesce((p_data->>'service_24_hours')::boolean,false),p_data->>'description',p_plan='founding',case p_plan when 'guest3' then 3 when 'guest6' then 6 end,p_data->>'photo_jpeg');
 perform set_config('app.listing_plan','',true);
 if p_data->>'discovery_source' is not null then
   begin
     perform private.discovery_count(p_data->>'discovery_source',true);
   exception when others then null;
   end;
 end if;

 if exists(select from private.trade_queue where bid=v_id and blocked is not null) then return 'waiting';end if;
 return 'received';
end$function$
;

drop function public.review_business(uuid,text,text,boolean,boolean,boolean);
drop function private.review_business(uuid,text,text,boolean,boolean,boolean);
CREATE OR REPLACE FUNCTION private.review_business(p_id uuid, p_decision text, p_reason text, p_identity boolean, p_contact boolean, p_listing boolean, p_independent boolean, p_matches jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare
  app public.businesses%rowtype;
  v_area_key text;
  place_number integer;
begin
if auth.uid() is null or not exists(select 1 from public.admin_memberships where user_id=auth.uid()) then raise exception 'Administrator access required' using errcode='42501'; end if;
if p_decision is null or p_decision not in ('approved','rejected') or p_reason is null or length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Invalid decision or reason'; end if;
if p_decision='approved' and not (coalesce(p_identity,false) and coalesce(p_contact,false) and coalesce(p_listing,false)) then raise exception 'Verification incomplete'; end if;
select * into app from public.businesses where id=p_id and approved=false for update;
if not found then raise exception 'Pending application not found'; end if;
if exists(select 1 from public.business_review_history where business_id=p_id) then raise exception 'Application already reviewed'; end if;
if p_decision='approved' and (app.founding_requested or app.guest_months is not null) and p_independent is not true then
 raise exception 'Independent business verification required';
end if;
if p_decision='approved' and (select signals from private.related_applications() where bid=p_id) is distinct from p_matches then
 raise exception 'Refresh related applications and check matches again';
end if;
insert into public.business_review_history(business_id,reviewer_id,decision,reason,identity_checked,contact_checked,listing_checked,independent_checked,reviewed_matches) values(p_id,auth.uid(),p_decision,btrim(p_reason),coalesce(p_identity,false),coalesce(p_contact,false),coalesce(p_listing,false),p_independent,p_matches);
if p_decision='approved' and app.guest_months is not null then
  if app.payment_status is distinct from 'unpaid' or app.guest_until is not null or not exists(select from private.guest_invites where used_by=p_id and months=app.guest_months and used_at is not null) then raise exception 'Invalid guest application';end if;
  update public.businesses set approved=true,guest_until=((now() at time zone 'Europe/London')+make_interval(months=>app.guest_months)) at time zone 'Europe/London' where id=p_id;
elsif p_decision='approved' and app.founding_requested then
  if app.owner_business or app.payment_status <> 'unpaid' or app.founding_slot is not null then raise exception 'Ineligible founding application'; end if;
  v_area_key := case when app.business_type='online' then 'uk online'
    else private.founding_town(app.location) end;
  if length(v_area_key) not between 2 and 100 then raise exception 'Check the first town before approval'; end if;
  perform pg_advisory_xact_lock(hashtextextended('founding:'||v_area_key,0));
  select n into place_number from generate_series(1,50) n where not exists
    (select 1 from public.founding_allocations a where a.area_key=v_area_key and a.slot=n) order by n limit 1;
  if place_number is null then raise exception 'All 50 founding places allocated for this location'; end if;
  update public.businesses set approved=true,founding_business=true,founding_area=v_area_key,
    founding_slot=place_number,free_until=now()+interval '12 months' where id=p_id;
else
  update public.businesses set approved=(p_decision='approved') where id=p_id;
end if;
end; $function$
;

create function public.review_business(p_id uuid,p_decision text,p_reason text,p_identity boolean,p_contact boolean,p_listing boolean,p_independent boolean, p_matches jsonb)
returns void language sql security invoker set search_path='' as $$
 select private.review_business(p_id,p_decision,p_reason,p_identity,p_contact,p_listing,p_independent,p_matches);
$$;
revoke all on function public.review_business(uuid,text,text,boolean,boolean,boolean,boolean,jsonb), private.review_business(uuid,text,text,boolean,boolean,boolean,boolean,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.review_business(uuid,text,text,boolean,boolean,boolean,boolean,jsonb), private.review_business(uuid,text,text,boolean,boolean,boolean,boolean,jsonb) to authenticated;
notify pgrst,'reload schema';
commit;
