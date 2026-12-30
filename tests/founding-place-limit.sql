-- Isolated regression: uses temporary tables and a temporary copy of the queue function.
-- No business applications, approvals, payments or registration alerts are created.
begin;
create temp table businesses(id int primary key, founding_requested bool, location text, approved bool default false, guest_until timestamptz, owner_business bool default false, payment_status text default 'unpaid', paid_until timestamptz, founding_business bool default false, founding_slot int, free_until timestamptz);
create temp table trade_queue(bid int primary key,ticket int,trade text,towns text[],blocked text default 'checking',was_waiting bool default false);
create temp table trade_limits(town text,trade text,places int);
create temp table business_review_history(business_id int);
create temp table founding_allocations(area_key text,slot int);
CREATE OR REPLACE FUNCTION pg_temp.fill_trade(k text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r record; block text;
begin
 perform pg_advisory_xact_lock(hashtextextended('founding-quota-test-only',0));
 for r in select q.bid,q.towns,b.founding_requested,b.location from pg_temp.trade_queue q join pg_temp.businesses b on b.id=q.bid
 where q.trade=k and q.blocked is not null and not b.approved and not exists(select from pg_temp.business_review_history h where h.business_id=q.bid) order by q.ticket loop
  select string_agg(town,', ' order by town) into block from (
   select t.town from unnest(r.towns) t(town)
   left join pg_temp.trade_limits l on l.town=t.town and l.trade=k
   join (select unnest(q.towns) town from pg_temp.trade_queue q join pg_temp.businesses b on b.id=q.bid
      where q.trade=k and q.blocked is null and
      ((b.approved and (b.guest_until>now() or b.owner_business or (b.payment_status='paid' and b.paid_until>now()) or (b.founding_business and b.founding_slot is not null and b.free_until>now())))
      or (not b.approved and not exists(select from pg_temp.business_review_history h where h.business_id=q.bid)))
   ) u on u.town=t.town
   group by t.town,l.places having count(*)>=coalesce(l.places,5)
  ) busy;
  -- Existing granted founding allocations and confirmed pending reservations count.
  -- No new founding reservation can take a third place in any matched local town.
  -- Online-only registrations have no local trade towns and keep their shared area cap.
  if block is null and r.founding_requested and exists (
    select 1 from unnest(r.towns) t(town)
    where (select count(*) from pg_temp.trade_queue q join pg_temp.businesses b on b.id=q.bid
      where q.trade=k and t.town=any(q.towns) and q.bid<>r.bid
        and (b.founding_slot is not null or (q.blocked is null and b.founding_requested and not b.approved
          and not exists(select 1 from pg_temp.business_review_history h where h.business_id=b.id))))>=2
  ) then block:='Two free founding places already reserved or allocated for this trade in a matched town'; end if;
  if r.founding_requested and
   (select count(*) from pg_temp.founding_allocations where area_key=private.founding_town(r.location))+
   (select count(*) from pg_temp.trade_queue x join pg_temp.businesses y on y.id=x.bid where x.blocked is null and y.founding_requested and not y.approved and private.founding_town(y.location)=private.founding_town(r.location) and not exists(select from pg_temp.business_review_history h where h.business_id=y.id))>=50 then block:='Founding offer full'; end if;
  update pg_temp.trade_queue set blocked=block,was_waiting=was_waiting or block is not null where bid=r.bid;
 end loop;
end$function$
;
insert into pg_temp.businesses (id,founding_requested,location) values (1,true,'Bristol'),(2,true,'Bristol'),(3,true,'Bristol'),(4,false,'Bristol'),(5,false,'Bristol'),(6,false,'Bristol'),(7,false,'Bristol'),(8,true,'Bath'),(9,true,'Bath, Bristol'),(10,true,'Bristol'),(11,true,'UK Online'),(12,true,'UK Online'),(13,true,'UK Online'),(14,true,'York'),(15,true,'York'),(16,true,'York'),(17,true,'York'),(18,true,'Leeds'),(19,true,'Leeds'),(20,true,'Leeds');
insert into pg_temp.trade_queue(bid,ticket,trade,towns) values
(1,1,'plumbing',array['bristol']),(2,2,'plumbing',array['bristol']),(3,3,'plumbing',array['bristol']),(4,4,'plumbing',array['bristol']),(5,5,'plumbing',array['bristol']),(6,6,'plumbing',array['bristol']),(7,7,'plumbing',array['bristol']),(8,8,'plumbing',array['bath']),(9,9,'plumbing',array['bath','bristol']),(10,10,'bakery',array['bristol']),(11,11,'UK Online',array[]::text[]),(12,12,'UK Online',array[]::text[]),(13,13,'UK Online',array[]::text[]),(14,14,'plumbing',array['york']),(15,15,'plumbing',array['york']),(16,16,'plumbing',array['york']),(17,17,'plumbing',array['york']),(18,18,'plumbing',array['leeds']),(19,19,'plumbing',array['leeds']),(20,20,'plumbing',array['leeds']);
-- pre-existing reserved pending and expired granted founding places.
update pg_temp.trade_queue set blocked=null where bid in (14,15,16,18,19);
update pg_temp.businesses set approved=true,founding_business=true,founding_slot=id,free_until=now()-interval '1 day' where id in (18,19);
select pg_temp.fill_trade('plumbing');
select pg_temp.fill_trade('bakery');
select pg_temp.fill_trade('UK Online');
do $test$ begin
 if (select array_agg(bid order by bid) from pg_temp.trade_queue where blocked is null) is distinct from array[1,2,4,5,6,8,10,11,12,13,14,15,16,18,19] then raise exception 'Founding capacity regression'; end if;
 if not exists(select 1 from pg_temp.trade_queue where bid=3 and blocked like 'Two free founding%') then raise exception 'Third founding request not correctly labelled'; end if;
 if not exists(select 1 from pg_temp.trade_queue where bid=9 and blocked is not null) then raise exception 'Mobile overlap was not blocked'; end if;
 if not exists(select 1 from pg_temp.trade_queue where bid=20 and blocked like 'Two free founding%') then raise exception 'Expired founding allocations did not count'; end if;
end $test$;
rollback;
