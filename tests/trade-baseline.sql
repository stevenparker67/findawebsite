CREATE OR REPLACE FUNCTION private.fill_trade(k text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; block text;
begin
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 for r in select q.bid,q.towns,b.founding_requested,b.location from private.trade_queue q join public.businesses b on b.id=q.bid
 where q.trade=k and q.blocked is not null and not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid) order by q.ticket loop
  select string_agg(town,', ' order by town) into block from (
   select t.town from unnest(r.towns) t(town)
   left join private.trade_limits l on l.town=t.town and l.trade=k
   join (select unnest(q.towns) town from private.trade_queue q join public.businesses b on b.id=q.bid
      where q.trade=k and q.blocked is null and
      ((b.approved and (b.guest_until>now() or b.owner_business or (b.payment_status='paid' and b.paid_until>now()) or (b.founding_business and b.founding_slot is not null and b.free_until>now())))
      or (not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid)))
   ) u on u.town=t.town
   group by t.town,l.places having count(*)>=coalesce(l.places,5)
  ) busy;
  if r.founding_requested and
   (select count(*) from public.founding_allocations where area_key=private.founding_town(r.location))+
   (select count(*) from private.trade_queue x join public.businesses y on y.id=x.bid where x.blocked is null and y.founding_requested and not y.approved and private.founding_town(y.location)=private.founding_town(r.location) and not exists(select from public.business_review_history h where h.business_id=y.id))>=50 then block:='Founding offer full'; end if;
  update private.trade_queue set blocked=block,was_waiting=was_waiting or block is not null where bid=r.bid;
 end loop;
end$function$
;
CREATE OR REPLACE FUNCTION private.queue_listing()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare k text; p text; areas text[];
begin
 if new.business_type is null then return new;end if;
 if new.business_type='online' then
   if not new.founding_requested or new.owner_business or new.approved then return new;end if;
   perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
   -- No town-specific trade quotas. Only the shared founding limit applies.
   insert into private.trade_queue(bid,trade,towns,plan,blocked)
     values(new.id,'UK Online',array[]::text[],'founding','checking');
   perform private.fill_trade('UK Online');
   return new;
 end if;
 k:=private.trade_key(new.category);areas:=private.trade_towns(new.business_type,new.location);
 if coalesce(length(k),0)=0 or cardinality(areas)=0 then raise exception 'Trade and town required';end if;
 p:=case when new.founding_requested then 'founding' else coalesce(nullif(current_setting('app.listing_plan',true),''),'paid') end;
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 insert into private.trade_queue(bid,trade,towns,plan,blocked) values(new.id,k,areas,p,'checking');
 perform private.fill_trade(k);
 if new.approved then raise exception 'Use the approval workflow for new local listings';end if;
 if coalesce(current_setting('app.listing_plan',true),'')='' and exists(select from private.trade_queue where bid=new.id and blocked is not null) then raise exception 'Refresh registration to join the free waiting list';end if;
 return new;
end$function$
;
CREATE OR REPLACE FUNCTION private.check_trade_approval()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare k text;
begin
 if new.guest_months is not null then
   if new.guest_until is null or new.guest_until<=now() then raise exception 'Invalid guest expiry';end if;
   if new.business_type='online' then return new;end if;
 end if;
 if new.business_type is null or (new.business_type='online' and new.owner_business) then return new; end if;
 if new.business_type='online' and not new.founding_requested then
   if new.payment_status is distinct from 'paid' then raise exception 'Awaiting payment';end if;
   return new;
 end if;
 if new.guest_months is null and not new.founding_requested and not new.owner_business and new.payment_status<>'paid' then raise exception 'Awaiting payment';end if;
 select trade into k from private.trade_queue where bid=new.id;
 if k is null then raise exception 'Missing trade reservation';end if;
 perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
 if exists(select from private.trade_queue where bid=new.id and blocked is not null) then raise exception 'Trade waiting list';end if;
 return new;
end$function$
;
CREATE OR REPLACE FUNCTION private.trade_dashboard(p_town text DEFAULT NULL::text, p_trade text DEFAULT NULL::text, p_limit integer DEFAULT NULL::integer)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare k text; t text; pending jsonb; limits jsonb;
begin
 if auth.uid() is null or not exists(select from public.admin_memberships where user_id=auth.uid()) then raise exception 'Administrator required' using errcode='42501';end if;
 if p_limit is null and p_town is not null and p_trade is not null then
  k:=private.trade_key(p_trade);t:=private.place_key(p_town);
  return jsonb_build_object('town',t,'trade',k,'places',coalesce((select places from private.trade_limits l where l.trade=k and l.town=t),5),
  'taken',(select count(*) from private.trade_queue q join public.businesses b on b.id=q.bid where q.trade=k and t=any(q.towns) and q.blocked is null and ((b.approved and (b.guest_until>now() or b.owner_business or (b.payment_status='paid' and b.paid_until>now()) or (b.founding_business and b.founding_slot is not null and b.free_until>now()))) or (not b.approved and not exists(select from public.business_review_history h where h.business_id=q.bid)))),
  'waiting',(select count(*) from private.trade_queue q where q.trade=k and t=any(q.towns) and q.blocked is not null and not exists(select from public.business_review_history h where h.business_id=q.bid)));
 end if;
 if p_limit is not null then
  k:=private.trade_key(p_trade); t:=private.place_key(p_town);
  if coalesce(length(t),0)<2 or coalesce(length(k),0)<1 or p_limit<=5 or t like '%,%' then raise exception 'Invalid increase';end if;
  perform pg_advisory_xact_lock(hashtextextended('trade-queue-v1',0));
  insert into private.trade_limits(town,trade,places) values(t,k,p_limit)
    on conflict(town,trade) do update set places=excluded.places where private.trade_limits.places<excluded.places;
  if not found then raise exception 'Increase only';end if;
  perform private.fill_trade(k);
  return jsonb_build_object('town',t,'trade',k,'places',p_limit);
 end if;
 for k in select distinct q.trade from private.trade_queue q where q.blocked is not null order by q.trade loop perform private.fill_trade(k);end loop;
 select coalesce(jsonb_agg(x order by x.created_at,x.ticket),'[]') into pending from (
  select b.id,b.business_name,b.website,b.email,b.category,b.location,b.business_type,b.description,b.public_phone,b.service_24_hours,b.photo_jpeg is not null as has_photo,b.founding_requested,b.guest_months,b.payment_status,b.created_at,q.trade,q.ticket,q.plan,q.blocked,q.was_waiting
  from public.businesses b left join private.trade_queue q on b.id=q.bid
  where (b.guest_months is not null or q.bid is not null or b.founding_requested or b.payment_status='paid') and not b.approved and not exists(select from public.business_review_history h where h.business_id=b.id)
 ) x;
 select coalesce(jsonb_agg(l order by l.town,l.trade),'[]') into limits from private.trade_limits l;
 return jsonb_build_object('applications',pending,'limits',limits);
end$function$
;
CREATE OR REPLACE FUNCTION private.trade_key(s text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO ''
AS $function$
 select case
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
