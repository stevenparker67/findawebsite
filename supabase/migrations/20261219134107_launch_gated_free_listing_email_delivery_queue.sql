-- Launch-gated, private free-listing mail delivery queue. No external mail is
-- sent by SQL. Only the trusted project operator can enable or use this queue.
create table private.founding_delivery_settings (
 singleton boolean primary key default true check(singleton),
 enabled boolean not null default false
);
insert into private.founding_delivery_settings(singleton,enabled) values(true,false);
create table private.founding_notice_deliveries (
 bid uuid not null references public.businesses(id) on delete cascade,
 expires timestamptz not null,
 days_before integer not null check(days_before in (30,7,1,0)),
 claim_id uuid not null unique default gen_random_uuid(),
 state text not null default 'claimed' check(state in ('claimed','sent','review')),
 claimed_at timestamptz not null default now(),
 sent_at timestamptz,
 provider_message_id text,
 primary key(bid,expires,days_before),
 check((state='sent' and sent_at is not null and provider_message_id is not null)
       or (state<>'sent' and sent_at is null and provider_message_id is null))
);
alter table private.founding_delivery_settings enable row level security;
alter table private.founding_notice_deliveries enable row level security;
revoke all on private.founding_delivery_settings,private.founding_notice_deliveries from public,anon,authenticated,service_role;

create function private.claim_due_founding_email()
returns jsonb language plpgsql security invoker set search_path=''
as $fn$
declare item record; claim uuid;
begin
 if current_user<>'postgres' then raise exception 'Trusted project operator required' using errcode='42501'; end if;
 -- Locked singleton serializes concurrent workers, and the durable primary key
 -- prevents repeated attempts even after a worker crashes.
 perform 1 from private.founding_delivery_settings where singleton and enabled for update;
 if not found then return null;end if;
 select b.id,coalesce(b.guest_until,b.free_until) as expires,
   private.founding_notice_stage(coalesce(b.guest_until,b.free_until),now()) as stage
 into item from public.businesses b
 where b.approved and b.owner_business is not true and b.payment_status is distinct from 'paid'
   and ((b.founding_business and b.founding_slot is not null) or b.guest_months is not null)
   and b.email is not null and b.email ~ '^[^[:space:]@?&#]+@[^[:space:]@?&#]+\.[^[:space:]@?&#]+$'
   and private.founding_notice_stage(coalesce(b.guest_until,b.free_until),now()) is not null
   and not exists(select 1 from private.founding_notices n where n.bid=b.id and n.expires=coalesce(b.guest_until,b.free_until)
     and n.days_before=private.founding_notice_stage(coalesce(b.guest_until,b.free_until),now()))
   and not exists(select 1 from private.founding_notice_deliveries d where d.bid=b.id and d.expires=coalesce(b.guest_until,b.free_until)
     and d.days_before=private.founding_notice_stage(coalesce(b.guest_until,b.free_until),now()))
 order by coalesce(b.guest_until,b.free_until),b.id limit 1;
 if not found then return null;end if;
 insert into private.founding_notice_deliveries(bid,expires,days_before)
   values(item.id,item.expires,item.stage) returning claim_id into claim;
 return jsonb_build_object('claim_id',claim);
end; $fn$;
revoke all on function private.claim_due_founding_email() from public,anon,authenticated,service_role;

create function private.prepare_claimed_founding_email(p_claim uuid)
returns jsonb language plpgsql security invoker set search_path=''
as $fn$
declare result jsonb;
begin
 if current_user<>'postgres' then raise exception 'Trusted project operator required' using errcode='42501'; end if;
 -- Re-read the listing and email immediately before sending. If terms changed,
 -- lost approval or the notice was marked manually, withhold this email.
 select jsonb_build_object('claim_id',d.claim_id,'business_name',b.business_name,'email',b.email,
   'expires',d.expires,'stage',d.days_before,'stats',private.listing_click_stats(b.id))
 into result from private.founding_notice_deliveries d join public.businesses b on b.id=d.bid
 join private.founding_delivery_settings s on s.singleton and s.enabled
 where d.claim_id=p_claim and d.state='claimed' and d.claimed_at>now()-interval '30 minutes'
 and b.approved and b.owner_business is not true and b.payment_status is distinct from 'paid'
 and ((b.founding_business and b.founding_slot is not null) or b.guest_months is not null)
 and b.email is not null and b.email ~ '^[^[:space:]@?&#]+@[^[:space:]@?&#]+\.[^[:space:]@?&#]+$'
 and coalesce(b.guest_until,b.free_until)=d.expires
 and private.founding_notice_stage(d.expires,now())=d.days_before
 and not exists(select 1 from private.founding_notices n where n.bid=d.bid and n.expires=d.expires and n.days_before=d.days_before);
 return result;
end; $fn$;
revoke all on function private.prepare_claimed_founding_email(uuid) from public,anon,authenticated,service_role;

create function private.finish_claimed_founding_email(p_claim uuid,p_state text,p_message_id text default null)
returns boolean language plpgsql security invoker set search_path=''
as $fn$
begin
 if current_user<>'postgres' then raise exception 'Trusted project operator required' using errcode='42501'; end if;
 if p_state not in ('sent','review') or (p_state='sent' and (p_message_id is null or length(p_message_id) not between 1 and 200))
   or (p_state='review' and p_message_id is not null) then
   raise exception 'Invalid delivery result' using errcode='22023';
 end if;
 update private.founding_notice_deliveries set state=p_state,
   sent_at=case when p_state='sent' then now() end,
   provider_message_id=case when p_state='sent' then p_message_id end
 where claim_id=p_claim and state='claimed';
 return found;
end; $fn$;
revoke all on function private.finish_claimed_founding_email(uuid,text,text) from public,anon,authenticated,service_role;

-- Keep the existing private dashboard as a single record of manual and
-- automatic notices. A claimed/review state is not reported as sent.
create or replace function private.founding_reminders(p_id uuid,p_days integer,p_expires timestamptz)
returns jsonb language plpgsql security definer set search_path=''
as $fn$
declare today date:=(now() at time zone 'Europe/London')::date; records jsonb; automatic boolean;
begin
 if auth.uid() is null or not exists(select from public.admin_memberships where user_id=auth.uid()) then
  raise exception 'Administrator required' using errcode='42501';
 end if;
 select enabled into automatic from private.founding_delivery_settings where singleton;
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
    'recorded',coalesce(n.marked_at,z.sent_at),'delivery_state',z.state,
    'automatic_delivery',automatic,'stats',private.listing_click_stats(d.id)) order by free_until,id),'[]') into records
 from due d left join private.founding_notices n on n.bid=d.id and n.expires=d.free_until and n.days_before=d.stage
 left join private.founding_notice_deliveries z on z.bid=d.id and z.expires=d.free_until and z.days_before=d.stage;
 if p_id is not null then
  if automatic then raise exception 'Automatic delivery enabled; do not send manual duplicates';end if;
  if not exists(select from jsonb_array_elements(records) j where (j->>'id')::uuid=p_id
    and (j->>'stage')::int=p_days and (j->>'expires')::timestamptz=p_expires
    and coalesce(j->>'delivery_state','') not in ('claimed','review','sent')) then raise exception 'Notice no longer due or under review';end if;
  insert into private.founding_notices values(p_id,p_expires,p_days,auth.uid(),now()) on conflict do nothing;
  return private.founding_reminders(null,null,null);
 end if;
 return records;
end; $fn$;
