\set ON_ERROR_STOP on
-- Synthetic disposable database, mirroring the actual public.businesses SELECT
-- policies read on 19 Dec 2026. Never execute this fixture on the live database.
begin;
create role anon;
create role authenticated;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth to authenticated;
create table public.admin_memberships(user_id uuid primary key);
insert into public.admin_memberships values ('00000000-0000-4000-8000-000000000001');
alter table public.admin_memberships enable row level security;
grant select on public.admin_memberships to authenticated;
create policy own_membership on public.admin_memberships for select to authenticated using (user_id=auth.uid());
create table public.businesses(
 id uuid primary key default gen_random_uuid(), business_name text not null,
 approved boolean not null, owner_business boolean, payment_status text, paid_until timestamptz,
 founding_business boolean, founding_slot integer, free_until timestamptz,
 guest_months integer, guest_until timestamptz
);
alter table public.businesses enable row level security;
grant select on public.businesses to anon,authenticated;
-- Exact production SELECT predicates (no production rows or credentials).
create policy "Read approved businesses" on public.businesses for select to anon,authenticated
 using (approved AND (owner_business OR ((payment_status = 'paid'::text) AND (paid_until > now())) OR (founding_business AND (founding_slot IS NOT NULL) AND (free_until > now())) OR ((guest_months = ANY (ARRAY[3, 6])) AND (guest_until > now()))));
create policy admin_read_pending_businesses on public.businesses for select to authenticated
 using ((approved IS FALSE) AND (EXISTS ( SELECT 1 FROM admin_memberships WHERE (admin_memberships.user_id = ( SELECT auth.uid() AS uid)))));
insert into businesses(business_name,approved,owner_business,payment_status,paid_until,founding_business,founding_slot,free_until,guest_months,guest_until)
values
('owner',true,true,null,null,false,null,null,null,null),
('paid active',true,false,'paid',now()+interval '1 day',false,null,null,null,null),
('paid expired',true,false,'paid',now()-interval '1 second',false,null,null,null,null),
('paid boundary',true,false,'paid',now(),false,null,null,null,null),
('failed payment',true,false,'failed',now()+interval '1 day',false,null,null,null,null),
('founding active',true,false,null,null,true,1,now()+interval '1 day',null,null),
('founding expired',true,false,null,null,true,2,now()-interval '1 second',null,null),
('founding boundary',true,false,null,null,true,3,now(),null,null),
('founding no slot',true,false,null,null,true,null,now()+interval '1 day',null,null),
('guest 3 active',true,false,null,null,false,null,null,3,now()+interval '1 day'),
('guest 6 active',true,false,null,null,false,null,null,6,now()+interval '1 day'),
('guest expired',true,false,null,null,false,null,null,3,now()-interval '1 second'),
('guest boundary',true,false,null,null,false,null,null,6,now()),
('guest invalid length',true,false,null,null,false,null,null,12,now()+interval '1 day'),
('pending',false,false,'paid',now()+interval '1 day',false,null,null,null,null),
('no entitlement',true,false,null,null,false,null,null,null,null);
set role anon;
do $$ begin
 if (select array_agg(business_name order by business_name) from public.businesses where approved)
 is distinct from array['founding active','guest 3 active','guest 6 active','owner','paid active'] then
   raise exception 'Incorrect anonymous visibility';
 end if;
 begin
  update businesses set free_until=now()+interval '1 year' where business_name='founding expired';
  raise exception 'Anonymous can extend expired listing';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',true);
do $$ begin
 if (select array_agg(business_name order by business_name) from public.businesses)
 is distinct from array['founding active','guest 3 active','guest 6 active','owner','paid active'] then
   raise exception 'Incorrect ordinary signed-in visibility';
 end if;
 begin
  update businesses set guest_until=now()+interval '1 year';
  raise exception 'Ordinary user can extend expired listing';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',true);
do $$ begin
 if not exists(select 1 from businesses where business_name='pending') then raise exception 'Admin pending access broken'; end if;
 if (select array_agg(business_name order by business_name) from public.businesses where approved)
 is distinct from array['founding active','guest 3 active','guest 6 active','owner','paid active'] then
  raise exception 'Admin public search exposes expired or unapproved listings'; end if;
end $$;
reset role;
select 'PASS: active owner, paid, founding, 3 and 6 month invitations visible; expired, boundary, unpaid, invalid, and pending entries excluded from public search' as result;
rollback;
