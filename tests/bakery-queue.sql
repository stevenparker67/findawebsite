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
create function private.trade_key(text) returns text language sql as $$select lower($1)$$;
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
 assert not has_function_privilege('anon','public.confirm_bakery_pin(uuid,float8,float8)','execute');
 assert has_function_privilege('authenticated','public.confirm_bakery_pin(uuid,float8,float8)','execute');
 insert into public.businesses default values returning id into candidate;
 assert (select blocked='Confirm public premises' from private.trade_queue where bid=candidate);
 begin
  perform public.confirm_bakery_pin(candidate,51.5,0);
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
  result:=public.confirm_bakery_pin(candidate,51.5+i*.0001,0);
  assert result='Reserved for review',result;
 end loop;
 insert into public.businesses(location) values('Beta') returning id into candidate;
 assert public.confirm_bakery_pin(candidate,51.501,0)='Bakery places full within one mile';
 insert into public.businesses default values returning id into spare;
 assert public.confirm_bakery_pin(spare,51.54,0)='Reserved for review';
 insert into public.businesses(business_type) values('mobile') returning id into spare;
 assert (select blocked is null from private.trade_queue where bid=spare);
 insert into public.businesses(location) values('Beta') returning id into spare;
 assert public.confirm_bakery_pin(spare,51.501,0)='Bakery places full within one mile';
 insert into public.business_review_history values(first_id);
 perform private.fill_trade('bakery');
 assert (select blocked is null from private.trade_queue where bid=candidate);
 assert (select blocked is not null from private.trade_queue where bid=spare);
 perform private.trade_dashboard('Beta','Bakery',6);
 assert (select blocked is null from private.trade_queue where bid=spare);
 insert into public.founding_allocations select 'full' from generate_series(1,50);
 insert into public.businesses(location) values('Full') returning id into spare;
 assert public.confirm_bakery_pin(spare,53,0)='Founding offer full';
 insert into public.businesses(category) select 'Plumbing' from generate_series(1,6);
 assert (select count(*)=1 from private.trade_queue where trade='plumbing' and blocked is not null);
 raise notice 'PASS: pin review, role checks, local quota, mobile separation, ticket order, release, increase, founding cap and other trades';
end $$;
