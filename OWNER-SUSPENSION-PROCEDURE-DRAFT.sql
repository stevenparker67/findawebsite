-- Draft only; requires suspension schema and verified owner enrollment.
begin;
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
rollback;
