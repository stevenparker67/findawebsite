\set ON_ERROR_STOP on
create role anon nologin;
create role authenticated nologin;
create schema private;
grant usage on schema private to anon,authenticated;
create table public.businesses (
 id uuid primary key, business_name text, website text, email text, category text, location text,
 business_type text, public_phone text, service_24_hours boolean, description text,
 founding_requested boolean, guest_months integer, photo_jpeg text
);
create table private.guest_invites (digest bytea primary key, used_by uuid, used_at timestamptz, expires_at timestamptz, months integer);
create table private.trade_queue (bid uuid,blocked text);
create table private.fixture_discovery (src text, application boolean);
create function private.discovery_count(src text, application boolean) returns void language sql as $$
 insert into private.fixture_discovery values(src,application);
$$;
create function private.fixture_queue() returns trigger language plpgsql as $$
begin
 if new.business_name like 'Waiting%' then
 insert into private.trade_queue values(new.id,'fixture full');
 end if;return new;
end $$;
create trigger simulate_queue after insert on public.businesses for each row execute function private.fixture_queue();
CREATE OR REPLACE FUNCTION private.apply_listing(p_data jsonb, p_plan text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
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
end$function$;
CREATE OR REPLACE FUNCTION public.apply_listing(p_data jsonb, p_plan text)
 RETURNS text
 LANGUAGE sql
 SET search_path TO ''
RETURN private.apply_listing(p_data, p_plan);
revoke all on function public.apply_listing(jsonb,text), private.apply_listing(jsonb,text) from public;
grant execute on function public.apply_listing(jsonb,text), private.apply_listing(jsonb,text) to anon,authenticated;
\i /tmp/registration-retry.sql
create function public.fixture_application(id uuid, name text default 'Test Bakery') returns jsonb language sql as $$
select jsonb_build_object('id',id,'business_name',name,'website','https://example.org','email','fixture@example.org',
'category','Bakery','location','Fixture Town','business_type','physical','public_phone',null,
'service_24_hours',false,'description','Synthetic test only','founding_requested',true)
$$;
insert into private.guest_invites(digest,expires_at,months)
values(sha256(convert_to('synthetic-guest-invite','UTF8')),now()+interval '1 day',3),
(sha256(convert_to('synthetic-guest-rejected','UTF8')),now()+interval '1 day',6);
set role anon;
do $test$
declare a jsonb:=public.fixture_application('10000000-0000-4000-8000-000000000001')||'{"discovery_source":"google"}'::jsonb; g jsonb;
begin
 if public.apply_listing(a,'founding') <> 'received' then raise exception 'Initial submission failed';end if;
 if public.apply_listing(a,'founding') <> 'received' then raise exception 'Retry failed';end if;
 begin
  perform public.apply_listing(a||'{"description":"altered"}'::jsonb,'founding');
  raise exception 'Changed submission accepted';
 exception when raise_exception then
  if sqlerrm <> 'Application retry does not match original request' then raise;end if;
 end;
 a:=public.fixture_application('10000000-0000-4000-8000-000000000002','Waiting Bakery');
 if public.apply_listing(a,'founding') <> 'waiting' or public.apply_listing(a,'founding') <> 'waiting' then raise exception 'Waiting receipt failed';end if;
 g:=public.fixture_application('10000000-0000-4000-8000-000000000003')||jsonb_build_object('invite','synthetic-guest-invite');
 if public.apply_listing(g,'guest3') <> 'received' or public.apply_listing(g,'guest3') <> 'received' then raise exception 'Guest receipt failed';end if;
 begin
  perform public.apply_listing(g||'{"id":"10000000-0000-4000-8000-000000000004"}'::jsonb,'guest3');
  raise exception 'Used invite accepted';
 exception when raise_exception then
  if sqlerrm <> 'Invalid or expired invitation' then raise;end if;
 end;
 g:=public.fixture_application('10000000-0000-4000-8000-000000000005')||jsonb_build_object('invite','synthetic-guest-rejected');
 begin
  perform public.apply_listing(g||'{"description":""}'::jsonb,'guest6');
  raise exception 'Invalid details accepted';
 exception when raise_exception then
  if sqlerrm <> 'Check the application details' then raise;end if;
 end;
 if public.apply_listing(g,'guest6') <> 'received' then raise exception 'Rollback did not restore invite';end if;
 begin
  perform public.apply_listing(public.fixture_application('10000000-0000-4000-8000-000000000006'),'monthly');
  raise exception 'Paid plans accidentally enabled';
 exception when raise_exception then
  if sqlerrm not like 'Paid registration is temporarily paused%' then raise;end if;
 end;
 begin
  perform * from private.application_receipts;
  raise exception 'Private receipts readable';
 exception when insufficient_privilege then null;end;
 begin
  delete from private.application_receipts;
  raise exception 'Private receipts deletable';
 exception when insufficient_privilege then null;end;
end $test$;
reset role;
do $assert$
begin
 if (select count(*) from private.fixture_discovery where src='google' and application)<>1 then raise exception 'Referral counted more than once or lost';end if;
 if (select count(*) from public.businesses)<>4 or
 (select count(*) from private.application_receipts where state is not null)<>4 or
 (select count(*) from private.guest_invites where used_by is not null)<>2 then
 raise exception 'Unexpected duplicate, incomplete receipt, or invitation';
 end if;
end $assert$;
-- Receipts follow listing deletion; no copied application fields or raw invite.
delete from public.businesses where id='10000000-0000-4000-8000-000000000001';
do $$begin if exists(select from private.application_receipts where business_id='10000000-0000-4000-8000-000000000001') then raise exception 'Receipt retained';end if;end$$;
select 'PASS: replay, changed-payload rejection, waiting, guest reuse, rollback, paid pause and private receipt permissions';
