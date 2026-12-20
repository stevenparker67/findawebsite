-- Launch candidate only. Apply after registration-retry.sql, before publishing the paired pages.
begin;
do $guard$
begin
 if (select md5(prosrc) from pg_proc where oid='private.fill_trade(text)'::regprocedure) is distinct from '65f69169b148bc4eefd7de6f95f3bbb0'
 or (select md5(prosrc) from pg_proc where oid='private.queue_listing()'::regprocedure) is distinct from '1032fc897fd9dad88de75ca3e6156ebf'
 or (select md5(prosrc) from pg_proc where oid='private.check_trade_approval()'::regprocedure) is distinct from 'ee84ab3f221ad67bd01b3a03743191b8'
 or (select md5(prosrc) from pg_proc where oid='private.trade_dashboard(text,text,integer)'::regprocedure) is distinct from '1d88dfcfeb5c9aa3f45d4cf1138c26c0'
 then raise exception 'Trade queue changed. Review migration first.'; end if;
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 if exists(select from private.trade_queue q join public.businesses b on b.id=q.bid
   where q.trade='bakery' and b.business_type='physical' and q.blocked is null
    and (b.map_latitude is null or b.map_longitude is null)
    and (b.approved or not exists(select from public.business_review_history h where h.business_id=b.id)))
 then raise exception 'Confirm missing existing bakery pins before migration. No reservations were changed.';end if;
end $guard$;
CREATE OR REPLACE FUNCTION private.fill_trade(k text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; block text;
begin
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 for r in select q.bid,q.towns,b.business_type,b.map_latitude,b.map_longitude,b.founding_requested,b.location from private.trade_queue q join public.businesses b on b.id=q.bid
 where q.trade=k and q.blocked is not null and not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid) order by q.ticket loop
  if k='bakery' and r.business_type='physical' then
   block:=null;
   if r.map_latitude is null or r.map_longitude is null then
    block:='Confirm public premises';
   elsif (select count(*) from private.trade_queue q join public.businesses b on b.id=q.bid
     where q.trade=k and q.bid<>r.bid and q.blocked is null and b.business_type='physical'
       and b.map_latitude is not null and b.map_longitude is not null
       and 7917.6*asin(sqrt(least(1.0,
         sin(radians(b.map_latitude-r.map_latitude)/2)^2+
         cos(radians(b.map_latitude))*cos(radians(r.map_latitude))*
         sin(radians(b.map_longitude-r.map_longitude)/2)^2)))<=1
       and ((b.approved and (b.guest_until>now() or b.owner_business or
           (b.payment_status='paid' and b.paid_until>now()) or
           (b.founding_business and b.founding_slot is not null and b.free_until>now())))
         or (not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid)))
     )>=coalesce((select places from private.trade_limits where town=r.towns[1] and trade=k),5)
   then block:='Bakery places full within one mile';end if;
  else
  select string_agg(town,', ' order by town) into block from (
   select t.town from unnest(r.towns) t(town)
   left join private.trade_limits l on l.town=t.town and l.trade=k
   join (select unnest(q.towns) town from private.trade_queue q join public.businesses b on b.id=q.bid
      where q.trade=k and q.blocked is null and (k<>'bakery' or b.business_type='mobile') and
      ((b.approved and (b.guest_until>now() or b.owner_business or (b.payment_status='paid' and b.paid_until>now()) or (b.founding_business and b.founding_slot is not null and b.free_until>now())))
      or (not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid)))
   ) u on u.town=t.town
   group by t.town,l.places having count(*)>=coalesce(l.places,5)
  ) busy;
  end if;
  if block is distinct from 'Confirm public premises' and r.founding_requested and
   (select count(*) from public.founding_allocations where area_key=private.founding_town(r.location))+
   (select count(*) from private.trade_queue x join public.businesses y on y.id=x.bid where x.blocked is null and y.founding_requested and not y.approved and private.founding_town(y.location)=private.founding_town(r.location) and not exists(select from public.business_review_history h where h.business_id=y.id))>=50 then block:='Founding offer full'; end if;
  update private.trade_queue set blocked=block,was_waiting=was_waiting or block is not null where bid=r.bid;
 end loop;
end$function$
;
revoke all on function private.fill_trade(text) from public,anon,authenticated;

-- Public storefront coordinates only. A pending applicant cannot set these via registration.
create function private.confirm_bakery_pin(p_bid uuid,p_lat double precision,p_lon double precision)
returns text language plpgsql security definer set search_path='' as $body$
declare reason text;
begin
 if auth.uid() is null or not exists(select from public.admin_memberships where user_id=auth.uid())
 then raise exception 'Administrator required' using errcode='42501';end if;
 if p_lat is null or p_lon is null or p_lat not between 49 and 61 or p_lon not between -9 and 3
 then raise exception 'Invalid premises coordinates';end if;
 perform 1 from public.businesses where id=p_bid and not approved and business_type='physical' for update;
 if not found then raise exception 'Pending premises required';end if;
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 if not exists(select from private.trade_queue where bid=p_bid and trade='bakery' and blocked='Confirm public premises')
 or exists(select from public.business_review_history where business_id=p_bid)
 then raise exception 'Refresh pending premises';end if;
 update public.businesses set map_latitude=p_lat,map_longitude=p_lon where id=p_bid;
 perform private.fill_trade('bakery');
 select blocked into strict reason from private.trade_queue where bid=p_bid;
 return coalesce(reason,'Reserved for review');
end $body$;
create function public.confirm_bakery_pin(p_bid uuid,p_lat double precision,p_lon double precision)
returns text language sql security invoker set search_path='' as $body$
 select private.confirm_bakery_pin(p_bid,p_lat,p_lon)
$body$;
revoke all on function public.confirm_bakery_pin(uuid,double precision,double precision),private.confirm_bakery_pin(uuid,double precision,double precision) from public,anon,authenticated;
grant execute on function public.confirm_bakery_pin(uuid,double precision,double precision),private.confirm_bakery_pin(uuid,double precision,double precision) to authenticated;
-- Existing reservations stay intact. Re-evaluate only unresolved applications.
select private.fill_trade('bakery');
commit;
