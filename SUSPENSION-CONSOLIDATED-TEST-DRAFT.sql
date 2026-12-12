-- Consolidated rollback-only test draft. Do not run against production.
-- Requires existing businesses table, policies and private schema.
begin;
-- Draft only. Not deployed. Owner authorization workflow must be implemented before activation.

alter table public.businesses add column suspended boolean not null default false;
-- Existing public registration column allowlist excludes suspended.
alter policy "Submit business registration" on public.businesses
with check (approved=false and payment_status='unpaid' and founding_business=false and free_until is null and founding_slot is null and paid_until is null and suspended=false);
alter policy "Read approved businesses" on public.businesses
using (approved=true and suspended=false and ((payment_status='paid' and paid_until>now()) or (founding_business=true and founding_slot is not null and free_until>now())));
-- Explicitly deny direct column writes by public and payment roles.
revoke insert(suspended), update(suspended) on public.businesses from public, anon, authenticated, service_role;
-- Verify inherited/table privileges separately. Review every other SELECT policy and endpoint.
-- No suspension RPC yet: owner identity, evidence and audit history required.


-- Draft only; requires suspension schema and verified owner enrollment.

create table private.suspension_owners (user_id uuid primary key references auth.users(id));
create table private.suspension_history (
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses(id) on delete restrict,
 owner_id uuid not null,
 previous_state boolean not null,
 new_state boolean not null,
 reason text not null check (length(btrim(reason)) between 1 and 2000),
 created_at timestamptz not null default now(),
 check(previous_state <> new_state)
);
alter table private.suspension_owners enable row level security;
alter table private.suspension_history enable row level security;
revoke all on private.suspension_owners, private.suspension_history from public, anon, authenticated, service_role;
create function private.decide_suspension(p_business uuid,p_suspend boolean,p_reason text)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid := auth.uid(); old_state boolean;
begin
 if actor is null or not exists(select 1 from private.suspension_owners where user_id=actor) then raise exception 'Not authorized'; end if;
 if p_suspend is null or p_reason is null or length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select suspended into old_state from public.businesses where id=p_business for update;
 if not found then raise exception 'Business not found'; end if;
 if old_state=p_suspend then raise exception 'No state change'; end if;
 insert into private.suspension_history(business_id,owner_id,previous_state,new_state,reason) values(p_business,actor,old_state,p_suspend,btrim(p_reason));
 update public.businesses set suspended=p_suspend where id=p_business;
end; $$;
revoke all on function private.decide_suspension(uuid,boolean,text) from public, anon, authenticated, service_role;
-- No public wrapper or owner enrollment yet. Evidence and response review, session verification,
-- owner identity confirmation and permission tests required before enabling any invocation.


-- Standalone development draft; requires owner procedure and suspension schema.
-- Private investigation records must be created by a separately authorized review workflow.

create table private.suspension_investigations (
 id uuid primary key default gen_random_uuid(),
 business_id uuid not null references public.businesses(id) on delete restrict,
 proposed_state boolean not null,
 evidence_assessment text not null check(length(btrim(evidence_assessment)) between 1 and 4000),
 response_assessment text not null check(length(btrim(response_assessment)) between 1 and 4000),
 response_opportunity boolean not null,
 exception_reason text,
 reviewed_at timestamptz not null default now(),
 consumed_at timestamptz,
 check(response_opportunity or coalesce(length(btrim(exception_reason)),0)>0)
);
alter table private.suspension_investigations enable row level security;
revoke all on private.suspension_investigations from public,anon,authenticated,service_role;
-- Replace original draft procedure before any exposure.
drop function private.decide_suspension(uuid,boolean,text);
alter table private.suspension_history add column investigation_id uuid not null unique references private.suspension_investigations(id);
create function private.decide_suspension(p_business uuid,p_investigation uuid,p_suspend boolean,p_reason text)
returns void language plpgsql security definer set search_path='' as $$
declare actor uuid := auth.uid(); old_state boolean; review private.suspension_investigations%rowtype;
begin
 if actor is null or not exists(select 1 from private.suspension_owners where user_id=actor) then raise exception 'Not authorized'; end if;
 if p_suspend is null or p_reason is null or length(btrim(p_reason)) not between 1 and 2000 then raise exception 'Decision and reason required'; end if;
 select * into review from private.suspension_investigations where id=p_investigation for update;
 if not found or review.business_id is distinct from p_business or review.proposed_state is distinct from p_suspend or review.consumed_at is not null then raise exception 'Invalid investigation'; end if;
 select suspended into old_state from public.businesses where id=p_business for update;
 if not found or old_state=p_suspend then raise exception 'Invalid state change'; end if;
 insert into private.suspension_history(business_id,owner_id,previous_state,new_state,reason,investigation_id) values(p_business,actor,old_state,p_suspend,btrim(p_reason),p_investigation);
 update public.businesses set suspended=p_suspend where id=p_business;
 update private.suspension_investigations set consumed_at=now() where id=p_investigation;
end; $$;
revoke all on function private.decide_suspension(uuid,uuid,boolean,text) from public,anon,authenticated,service_role;

-- Not executable as a combined migration until prerequisite drafts are consolidated.
-- No public wrapper, owner enrollment or investigation writer yet. Text presence is not evidence quality.

rollback;
