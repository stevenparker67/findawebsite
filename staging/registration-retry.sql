-- STAGED ONLY. Apply in launch week before publishing the new registration form.
begin;
do $guard$
begin
 if pg_catalog.encode(pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.pg_get_functiondef('private.apply_listing(jsonb,text)'::regprocedure),'UTF8')),'hex') <> 'da7038366e65d3cb1795f1dce2ca256617ef61f18fc72dcf9dea2f1db266b964' then
  raise exception 'Registration RPC changed since this migration was prepared; review before applying';
 end if;
end $guard$;
create table private.application_receipts (
 business_id uuid primary key references public.businesses(id) on delete cascade deferrable initially deferred,
 request_hash bytea not null check(octet_length(request_hash)=32),
 state text check(state in ('received','waiting'))
);
alter table private.application_receipts enable row level security;
revoke all on table private.application_receipts from public, anon, authenticated;
CREATE OR REPLACE FUNCTION private.apply_listing(p_data jsonb, p_plan text)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare v_id uuid:=(p_data->>'id')::uuid;
 v_hash bytea:=pg_catalog.sha256(pg_catalog.convert_to(pg_catalog.jsonb_build_array(p_plan,p_data)::text,'UTF8'));
 prior private.application_receipts%rowtype;
 v_state text;
begin
 if v_id is null then raise exception 'Application ID required'; end if;
 -- This insert is an atomic claim. A racing retry waits on the same primary key.
 insert into private.application_receipts(business_id,request_hash) values(v_id,v_hash)
 on conflict (business_id) do nothing;
 if not found then
   select * into prior from private.application_receipts where business_id=v_id;
   if not found or prior.request_hash is distinct from v_hash or prior.state is null then
     raise exception 'Application retry does not match original request';
   end if;
   return prior.state;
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

 if exists(select from private.trade_queue where bid=v_id and blocked is not null) then v_state:='waiting'; else v_state:='received'; end if;
 update private.application_receipts set state=v_state where business_id=v_id;
 return v_state;
end$function$;
commit;
