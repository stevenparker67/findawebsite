-- Prospective limit: two founding reservations per local trade/town.
-- Preserve granted allocations and pending reservations already accepted under
-- the previous policy. Waiting applications compete under the new limit.
-- The existing shared advisory lock serializes queue reservations and approvals.
-- The separate overall founding cap, online-only policy, payment gate and
-- administrator authorization remain unchanged.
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
  -- Existing granted founding allocations and confirmed pending reservations count.
  -- No new founding reservation can take a third place in any matched local town.
  -- Online-only registrations have no local trade towns and keep their shared area cap.
  if block is null and r.founding_requested and exists (
    select 1 from unnest(r.towns) t(town)
    where (select count(*) from private.trade_queue q join public.businesses b on b.id=q.bid
      where q.trade=k and t.town=any(q.towns) and q.bid<>r.bid
        and (b.founding_slot is not null or (q.blocked is null and b.founding_requested and not b.approved
          and not exists(select 1 from public.business_review_history h where h.business_id=b.id))))>=2
  ) then block:='Two free founding places already reserved or allocated for this trade in a matched town'; end if;
  if r.founding_requested and
   (select count(*) from public.founding_allocations where area_key=private.founding_town(r.location))+
   (select count(*) from private.trade_queue x join public.businesses y on y.id=x.bid where x.blocked is null and y.founding_requested and not y.approved and private.founding_town(y.location)=private.founding_town(r.location) and not exists(select from public.business_review_history h where h.business_id=y.id))>=50 then block:='Founding offer full'; end if;
  update private.trade_queue set blocked=block,was_waiting=was_waiting or block is not null where bid=r.bid;
 end loop;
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
  'founding_cap',2,
  'founding_taken',(select count(*) from private.trade_queue q join public.businesses b on b.id=q.bid where q.trade=k and t=any(q.towns)
    and (b.founding_slot is not null or (q.blocked is null and b.founding_requested and not b.approved
    and not exists(select 1 from public.business_review_history h where h.business_id=b.id)))),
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
