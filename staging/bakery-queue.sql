-- Launch candidate only. Apply after registration-retry.sql, before publishing the paired pages.
begin;
do $guard$
begin
 if (select md5(prosrc) from pg_proc where oid='private.trade_key(text)'::regprocedure) is distinct from 'e9dcc838f954e383b0ef6a077962220c'
 or (select md5(prosrc) from pg_proc where oid='private.fill_trade(text)'::regprocedure) is distinct from '65f69169b148bc4eefd7de6f95f3bbb0'
 or (select md5(prosrc) from pg_proc where oid='private.queue_listing()'::regprocedure) is distinct from '1032fc897fd9dad88de75ca3e6156ebf'
 or (select md5(prosrc) from pg_proc where oid='private.check_trade_approval()'::regprocedure) is distinct from 'ee84ab3f221ad67bd01b3a03743191b8'
 or (select md5(prosrc) from pg_proc where oid='private.trade_dashboard(text,text,integer)'::regprocedure) is distinct from '1d88dfcfeb5c9aa3f45d4cf1138c26c0'
 then raise exception 'Trade queue changed. Review migration first.'; end if;
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
end $guard$;
create table private.local_rules(
 trade text, kind text check(kind in ('physical','mobile')), miles numeric(5,2) not null check(miles between 0.1 and 100),
 places integer not null check(places between 1 and 500), primary key(trade,kind));
create table private.service_centres(bid uuid primary key references public.businesses(id) on delete cascade,lat float8 not null,lon float8 not null);
revoke all on private.local_rules,private.service_centres from public,anon,authenticated;
insert into private.local_rules values
('convenience store','physical',0.5,5),
('newsagent','physical',0.5,5),
('mini supermarket','physical',0.5,5),
('off licence','physical',0.5,5),
('pharmacy','physical',0.5,5),
('grocery','physical',0.5,5),
('bakery','physical',1,5),
('butcher','physical',1,5),
('greengrocer','physical',1,5),
('fishmonger','physical',1,5),
('cafe','physical',1,5),
('fish and chips','physical',1,5),
('sandwich shop','physical',1,5),
('takeaway','physical',1,5),
('hairdresser','physical',1,5),
('beauty salon','physical',1,5),
('laundrette','physical',1,5),
('florist','physical',2.5,5),
('pet shop','physical',2.5,5),
('dry cleaner','physical',2.5,5),
('shoe repair','physical',2.5,5),
('hardware shop','physical',2.5,5),
('post office','physical',2.5,5),
('charity shop','physical',2.5,5),
('mechanic','physical',2.5,5),
('gym','physical',2.5,5),
('dog groomer','physical',2.5,5),
('mechanic','mobile',10,5),
('tyres','mobile',10,5),
('plumbing','mobile',10,5),
('electrician','mobile',10,5),
('hairdresser','mobile',10,5),
('catering','mobile',10,5),
('cleaning','mobile',10,5),
('gardening','mobile',10,5);
CREATE OR REPLACE FUNCTION private.trade_key(s text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select case
 when v ~ '\m(convenience|corner shops?|convenient stores?)\M' then 'convenience store'
 when v ~ '\m(newsagents?)\M' then 'newsagent'
 when v ~ '\m(mini ?supermarkets?|mini ?markets?)\M' then 'mini supermarket'
 when v ~ '\m(off licen[cs]es?)\M' then 'off licence'
 when v ~ '\m(pharmac(y|ies)|chemists?)\M' then 'pharmacy'
 when v ~ '\m(grocer(s|y|ies)?)\M' then 'grocery'
 when v ~ '\m(baker(y|ies|s)?)\M' then 'bakery'
 when v ~ '\m(butchers?)\M' then 'butcher'
 when v ~ '\m(greengrocers?)\M' then 'greengrocer'
 when v ~ '\m(fishmongers?)\M' then 'fishmonger'
 when v ~ '\m(caf[ée]s?|coffee shops?)\M' then 'cafe'
 when v ~ '\m(fish (and )?chips?( shops?)?)\M' then 'fish and chips'
 when v ~ '\m(sandwich (shops?|bars?))\M' then 'sandwich shop'
 when v ~ '\m(take ?aways?)\M' then 'takeaway'
 when v ~ '\m(hairdressers?|hairdressing|hair salons?|hair stylists?|barbers?( shops?)?|barbershops?)\M' then 'hairdresser'
 when v ~ '\m(nail(s| bars?| salons?)?|beauty salons?)\M' then 'beauty salon'
 when v ~ '\m(laund(e|er)ettes?|laundrettes?|laundromats?)\M' then 'laundrette'
 when v ~ '\m(florists?)\M' then 'florist'
 when v ~ '\m(pet (shops?|stores?))\M' then 'pet shop'
 when v ~ '\m(dry clean(ers?|ing))\M' then 'dry cleaner'
 when v ~ '\m(shoe repairs?|cobblers?)\M' then 'shoe repair'
 when v ~ '\m(hardware (shops?|stores?))\M' then 'hardware shop'
 when v ~ '\m(post offices?)\M' then 'post office'
 when v ~ '\m(charity shops?)\M' then 'charity shop'
 when v ~ '\m(garages?|mot( centres?| testing)?)\M' then 'mechanic'
 when v ~ '\m(gyms?|fitness centres?)\M' then 'gym'
 when v ~ '\m(dog groom(ers?|ing))\M' then 'dog groomer'
 when v ~ '\m(catering|caterers?|caterer)\M' then 'catering'
 when v ~ '\m(plumbing|plumbers?)\M' then 'plumbing'
 when v ~ '\m(electricians?|electrical)\M' then 'electrician'
 when v ~ '\m(baker(y|ies|s)?)\M' then 'bakery'
 when v ~ '\m(mechanics?|car repairs?|vehicle repairs?)\M' then 'mechanic'
 when v ~ '\m(tyres?|tyre fitting)\M' then 'tyres'
 when v ~ '\m(hairdressers?|hairdressing|hair salons?|hair stylists?)\M' then 'hairdresser'
 when v ~ '\m(cleaners?|cleaning)\M' then 'cleaning'
 when v ~ '\m(roofers?|roofing)\M' then 'roofing'
 when v ~ '\m(gardeners?|gardening)\M' then 'gardening'
 else v end from (select btrim(regexp_replace(lower(normalize(s,NFKC)),'[^[:alnum:]]+',' ','g')) v) a
$function$
;

do $check$
begin
 if exists(select from private.trade_queue q join public.businesses b on b.id=q.bid
 where b.business_type in ('physical','mobile') and q.trade is distinct from private.trade_key(b.category))
 or exists(select from private.trade_limits where trade is distinct from private.trade_key(trade))
 then raise exception 'Resolve legacy category aliases before migration'; end if;
 if exists(select from private.trade_queue q join public.businesses b on b.id=q.bid
 join private.local_rules l on l.trade=q.trade and l.kind=b.business_type
 where b.business_type='physical' and q.blocked is null and (b.map_latitude is null or b.map_longitude is null)
 and (b.approved or not exists(select from public.business_review_history h where h.business_id=b.id)))
 then raise exception 'Confirm existing public pins first';end if;
end $check$;
CREATE OR REPLACE FUNCTION private.fill_trade(k text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; block text; rule private.local_rules;
begin
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 for r in select q.bid,q.towns,b.business_type,case when b.business_type='mobile' then c.lat else b.map_latitude end map_latitude,
 case when b.business_type='mobile' then c.lon else b.map_longitude end map_longitude,b.founding_requested,b.location from private.trade_queue q join public.businesses b on b.id=q.bid left join private.service_centres c on c.bid=q.bid
 where q.trade=k and q.blocked is not null and not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid) order by q.ticket loop
  select * into rule from private.local_rules where trade=k and kind=r.business_type;
  if found then

   block:=null;
   if r.map_latitude is null or r.map_longitude is null then
    block:=case when r.business_type='mobile' then 'Confirm service centre' else 'Confirm public premises' end;
   elsif exists(
    select 1 from unnest(r.towns) area(town)
    where (select count(*) from private.trade_queue q join public.businesses b on b.id=q.bid
      left join private.service_centres c on c.bid=q.bid
      cross join lateral (select case when b.business_type='mobile' then c.lat else b.map_latitude end lat,
        case when b.business_type='mobile' then c.lon else b.map_longitude end lon) point
      where q.trade=k and q.bid<>r.bid and q.blocked is null and b.business_type=r.business_type
       and ((r.business_type='mobile' and area.town=any(q.towns)) or
         (point.lat is not null and point.lon is not null and
          7917.6*asin(sqrt(least(1.0,
          sin(radians(point.lat-r.map_latitude)/2)^2+
          cos(radians(point.lat))*cos(radians(r.map_latitude))*
          sin(radians(point.lon-r.map_longitude)/2)^2)))<=rule.miles))
       and ((b.approved and (b.guest_until>now() or b.owner_business or
           (b.payment_status='paid' and b.paid_until>now()) or
           (b.founding_business and b.founding_slot is not null and b.free_until>now())))
         or (not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid)))
     )>=greatest(rule.places,(select places from private.trade_limits where town=area.town and trade=k)))
   then block:=format('Full within %s miles%s',rule.miles,case when r.business_type='mobile' then ' or in a declared town' else '' end);end if;
  else
  select string_agg(town,', ' order by town) into block from (
   select t.town from unnest(r.towns) t(town)
   left join private.trade_limits l on l.town=t.town and l.trade=k
   join (select unnest(q.towns) town from private.trade_queue q join public.businesses b on b.id=q.bid
      where q.trade=k and q.blocked is null and (b.business_type=r.business_type or not exists(select from private.local_rules where trade=k)) and
      ((b.approved and (b.guest_until>now() or b.owner_business or (b.payment_status='paid' and b.paid_until>now()) or (b.founding_business and b.founding_slot is not null and b.free_until>now())))
      or (not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid)))
   ) u on u.town=t.town
   group by t.town,l.places having count(*)>=coalesce(l.places,5)
  ) busy;
  end if;
  if coalesce(block,'') not in ('Confirm public premises','Confirm service centre') and r.founding_requested and
   (select count(*) from public.founding_allocations where area_key=private.founding_town(r.location))+
   (select count(*) from private.trade_queue x join public.businesses y on y.id=x.bid where x.blocked is null and y.founding_requested and not y.approved and private.founding_town(y.location)=private.founding_town(r.location) and not exists(select from public.business_review_history h where h.business_id=y.id))>=50 then block:='Founding offer full'; end if;
  update private.trade_queue set blocked=block,was_waiting=was_waiting or block is not null where bid=r.bid;
 end loop;
end$function$
;
revoke all on function private.fill_trade(text) from public,anon,authenticated;

-- Public storefront coordinates only. A pending applicant cannot set these via registration.
create function private.confirm_local_pin(p_bid uuid,p_lat double precision,p_lon double precision)
returns text language plpgsql security definer set search_path='' as $body$
declare reason text; mode_name text; k text;
begin
 if auth.uid() is null or not exists(select from public.admin_memberships where user_id=auth.uid())
 then raise exception 'Administrator required' using errcode='42501';end if;
 if p_lat is null or p_lon is null or p_lat not between 49 and 61 or p_lon not between -9 and 3
 then raise exception 'Invalid premises coordinates';end if;
 select business_type into mode_name from public.businesses where id=p_bid and not approved and business_type in ('physical','mobile') for update;
 if not found then raise exception 'Pending premises required';end if;
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 select trade into k from private.trade_queue where bid=p_bid and blocked=case when mode_name='mobile' then 'Confirm service centre' else 'Confirm public premises' end;
 if not found
 or exists(select from public.business_review_history where business_id=p_bid)
 then raise exception 'Refresh pending premises';end if;
 if mode_name='mobile' then
  insert into private.service_centres values(p_bid,p_lat,p_lon);
 else
 update public.businesses set map_latitude=p_lat,map_longitude=p_lon where id=p_bid;
 end if;
 perform private.fill_trade(k);
 select blocked into strict reason from private.trade_queue where bid=p_bid;
 return coalesce(reason,'Reserved for review');
end $body$;
create function public.confirm_local_pin(p_bid uuid,p_lat double precision,p_lon double precision)
returns text language sql security invoker set search_path='' as $body$
 select private.confirm_local_pin(p_bid,p_lat,p_lon)
$body$;
revoke all on function public.confirm_local_pin(uuid,double precision,double precision),private.confirm_local_pin(uuid,double precision,double precision) from public,anon,authenticated;
grant execute on function public.confirm_local_pin(uuid,double precision,double precision),private.confirm_local_pin(uuid,double precision,double precision) to authenticated;

create function private.advert_rules(p_trade text,p_kind text,p_miles numeric,p_places integer)
returns jsonb language plpgsql security definer set search_path='' as $fn$
begin
 if auth.uid() is null or not exists(select from public.admin_memberships where user_id=auth.uid())
 then raise exception 'Administrator required' using errcode='42501';end if;
 if num_nonnulls(p_trade,p_kind,p_miles,p_places)>0 then
  if num_nonnulls(p_trade,p_kind,p_miles,p_places)<>4 or round(p_miles,2)<>p_miles then raise exception 'Incomplete rule'; end if;
  perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
  update private.local_rules set miles=p_miles,places=p_places where trade=p_trade and kind=p_kind;
  if not found then raise exception 'Unknown category';end if;
  perform private.fill_trade(p_trade);
 end if;
 return (select jsonb_agg(l order by kind desc,trade) from private.local_rules l);
end $fn$;
create function public.advert_rules(p_trade text default null,p_kind text default null,p_miles numeric default null,p_places integer default null)
returns jsonb language sql security invoker set search_path='' as $$
 select private.advert_rules(p_trade,p_kind,p_miles,p_places)
$$;
revoke all on function private.advert_rules(text,text,numeric,integer),public.advert_rules(text,text,numeric,integer) from public,anon,authenticated;
grant execute on function private.advert_rules(text,text,numeric,integer),public.advert_rules(text,text,numeric,integer) to authenticated;
select private.fill_trade(t.trade) from (select distinct trade from private.local_rules) t;
commit;
