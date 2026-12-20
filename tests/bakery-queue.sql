-- Only in a new disposable PostgreSQL database.
create schema private;
create schema auth;
create role anon;
create role authenticated;
grant usage on schema private to authenticated;
create function auth.uid() returns uuid language sql as $$select nullif(current_setting('test.uid',true),'')::uuid$$;
create table public.admin_memberships(user_id uuid);
create table public.business_review_history(business_id uuid);
create table public.founding_allocations(area_key text);
create table public.businesses(id uuid primary key default gen_random_uuid(), business_type text default 'physical',category text default 'Bakery',location text default 'Alpha',approved bool default false,founding_requested bool default true,owner_business bool default false,guest_months int,guest_until timestamptz,payment_status text default 'unpaid',paid_until timestamptz,free_until timestamptz,founding_business bool default false,founding_slot int,map_latitude float8,map_longitude float8);
create table private.trade_queue(bid uuid primary key,ticket bigint generated always as identity,trade text,towns text[],plan text,blocked text,was_waiting bool default false);
create table private.trade_limits(town text,trade text,places int,primary key(town,trade));
create function private.place_key(text) returns text language sql as $$select lower($1)$$;
create function private.founding_town(text) returns text language sql as $$select lower($1)$$;
create function private.trade_towns(text,text) returns text[] language sql as $$select array[lower($2)]$$;
\ir trade-baseline.sql
create trigger queue_listing after insert on public.businesses for each row execute function private.queue_listing();
create trigger check_trade_approval before update of approved on public.businesses for each row when(new.approved and not old.approved) execute function private.check_trade_approval();
\ir ../staging/bakery-queue.sql
insert into public.admin_memberships values ('10000000-0000-4000-8000-000000000001');
set app.listing_plan='founding';
do $$
declare candidate uuid; spare uuid; first_id uuid; result text;
begin
 assert not has_function_privilege('anon','public.confirm_local_pin(uuid,float8,float8)','execute');
 assert has_function_privilege('authenticated','public.confirm_local_pin(uuid,float8,float8)','execute');
 insert into public.businesses default values returning id into candidate;
 assert (select blocked='Confirm public premises' from private.trade_queue where bid=candidate);
 begin
  perform public.confirm_local_pin(candidate,51.5,0);
  raise exception 'non-admin accepted';
 exception when insufficient_privilege then null; end;
 begin
  update public.businesses set approved=true where id=candidate;
  raise exception 'approval bypass';
 exception when raise_exception then if sqlerrm<>'Trade waiting list' then raise;end if; end;
 perform set_config('test.uid','10000000-0000-4000-8000-000000000001',true);
 first_id:=candidate;
 for i in 1..5 loop
  if i>1 then insert into public.businesses default values returning id into candidate;end if;
  result:=public.confirm_local_pin(candidate,51.5+i*.0001,0);
  assert result='Reserved for review',result;
 end loop;
 insert into public.businesses(location) values('Beta') returning id into candidate;
 assert public.confirm_local_pin(candidate,51.501,0)like 'Full within%';
 insert into public.businesses default values returning id into spare;
 assert public.confirm_local_pin(spare,51.54,0)='Reserved for review';
 insert into public.businesses(business_type) values('mobile') returning id into spare;
 assert (select blocked is null from private.trade_queue where bid=spare);
 insert into public.businesses(location) values('Beta') returning id into spare;
 assert public.confirm_local_pin(spare,51.501,0)like 'Full within%';
 insert into public.business_review_history values(first_id);
 perform private.fill_trade('bakery');
 assert (select blocked is null from private.trade_queue where bid=candidate);
 assert (select blocked is not null from private.trade_queue where bid=spare);
 perform private.trade_dashboard('Beta','Bakery',6);
 assert (select blocked is null from private.trade_queue where bid=spare);
 insert into public.founding_allocations select 'full' from generate_series(1,50);
 insert into public.businesses(location) values('Full') returning id into spare;
 assert public.confirm_local_pin(spare,53,0)='Founding offer full';
 insert into public.businesses(category) select 'Plumbing' from generate_series(1,6);
 assert (select count(*)=1 from private.trade_queue where trade='plumbing' and blocked is not null);
 raise notice 'PASS: pin review, role checks, local quota, mobile separation, ticket order, release, increase, founding cap and other trades';
end $$;
do $$
declare a uuid; b uuid; c uuid; k record;
begin
 begin
  perform public.advert_rules('pharmacy','physical',2,1);
  raise exception 'non-admin edit';
 exception when insufficient_privilege then null; end;
 perform set_config('test.uid','10000000-0000-4000-8000-000000000001',true);
 assert jsonb_array_length(public.advert_rules())=35;
 for k in select * from private.local_rules loop
  assert private.trade_key(k.trade)=k.trade,k.trade;
 end loop;
 assert private.trade_key('Dry cleaners')='dry cleaner';
 assert private.trade_key('Coffee shops')='cafe';
 assert private.trade_key('Fish & Chip Shop')='fish and chips';
 assert private.trade_key('Mobile hairdressers')='hairdresser';
 assert private.trade_key('Off-licences')='off licence';
 assert private.trade_key('Pharmacies')='pharmacy';
 perform public.advert_rules('convenience store','physical',0.5,1);
 insert into public.businesses(category) values('Corner Shop') returning id into a;
 perform public.confirm_local_pin(a,52,0);
 insert into public.businesses(category,location) values('Convenience stores','Another') returning id into b;
 assert public.confirm_local_pin(b,52.005,0) like 'Full within%';
 insert into public.businesses(category) values('Convenience Store') returning id into c;
 assert public.confirm_local_pin(c,52.01,0)='Reserved for review';
 perform public.advert_rules('convenience store','physical',0.2,1);
 assert (select blocked is null from private.trade_queue where bid=b);
 perform public.advert_rules('hairdresser','mobile',10,1);
 insert into public.businesses(category,business_type) values('Mobile Hairdresser','mobile') returning id into a;
 assert public.confirm_local_pin(a,53,0)='Reserved for review';
 assert (select map_latitude is null and map_longitude is null from public.businesses where id=a);
 insert into public.businesses(category,business_type,location) values('Hairdresser','mobile','Other') returning id into b;
 assert public.confirm_local_pin(b,53.1,0) like 'Full within%';
 insert into public.businesses(category,business_type,location) values('Hairdresser','mobile','Third') returning id into c;
 assert public.confirm_local_pin(c,53.2,0)='Reserved for review';
 insert into public.businesses(category) values('Barber') returning id into c;
 assert public.confirm_local_pin(c,53,0)='Reserved for review';
 assert not has_table_privilege('authenticated','private.service_centres','select');
 begin
  perform public.advert_rules('hairdresser','mobile',0,1);
  raise exception 'invalid radius';
 exception when check_violation then null;end;
 raise notice 'PASS: category keys, cross-town shops, rule edits, mobile separation and privacy';
end $$;
