\set ON_ERROR_STOP on
-- Disposable Postgres fixture: never run this file against the live project.
create role anon;
create role authenticated;
create schema auth;
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
grant usage on schema auth to authenticated;
create table public.admin_memberships (user_id uuid primary key);
insert into public.admin_memberships values ('00000000-0000-4000-8000-000000000001');
alter table public.admin_memberships enable row level security;
grant select on public.admin_memberships to authenticated;
create policy own_membership on public.admin_memberships for select to authenticated using (user_id=auth.uid());
create table public.beta_feedback (
 id uuid primary key default gen_random_uuid(), created_at timestamptz not null default now(),
 town text not null, topic text not null, outcome text not null, comments text not null default ''
);
alter table public.beta_feedback enable row level security;
create policy submit_feedback on public.beta_feedback for insert to anon,authenticated with check (true);
create policy review_feedback on public.beta_feedback for select to authenticated using
(exists (select 1 from public.admin_memberships where user_id=(select auth.uid())));
grant insert (town,topic,outcome,comments) on public.beta_feedback to anon,authenticated;
grant select on public.beta_feedback to authenticated;
\ir feedback-review.sql
set role anon;
insert into public.beta_feedback(town,topic,outcome,comments) values ('Dartford','map','suggestion','test');
do $$ begin
 begin
  insert into public.beta_feedback(town,topic,outcome,comments,reviewed) values ('York','map','suggestion','test',true);
  raise exception 'Anonymous client can set reviewed';
 exception when insufficient_privilege then null; end;
 begin
  perform reviewed from public.beta_feedback;
  raise exception 'Anonymous client can read feedback';
 exception when insufficient_privilege then null; end;
 begin
  update public.beta_feedback set reviewed=true;
  raise exception 'Anonymous client can change status';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
set role authenticated;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000002',false);
do $$ declare affected int; begin
 if (select count(*) from public.beta_feedback)<>0 then raise exception 'Non-admin read'; end if;
 update public.beta_feedback set reviewed=true; get diagnostics affected=row_count;
 if affected<>0 then raise exception 'Non-admin update'; end if;
 begin
  insert into public.beta_feedback(town,topic,outcome,comments,reviewed) values ('York','map','suggestion','test',true);
  raise exception 'Non-admin can fake reviewed';
 exception when insufficient_privilege then null; end;
end $$;
select set_config('request.jwt.claim.sub','00000000-0000-4000-8000-000000000001',false);
do $$ declare affected int; begin
 if (select count(*) from public.beta_feedback where not reviewed)<>1 then raise exception 'New feedback missing'; end if;
 update public.beta_feedback set reviewed=true; get diagnostics affected=row_count;
 if affected<>1 or (select count(*) from public.beta_feedback where reviewed)<>1 then raise exception 'Review failed'; end if;
 update public.beta_feedback set reviewed=false; get diagnostics affected=row_count;
 if affected<>1 or (select count(*) from public.beta_feedback where not reviewed)<>1 then raise exception 'Reopen failed'; end if;
 begin
  update public.beta_feedback set comments='changed';
  raise exception 'Administrator can alter submitted text';
 exception when insufficient_privilege then null; end;
end $$;
reset role;
select 'PASS: anonymous and non-admin access blocked; admin review/reopen works; submitted text cannot be altered' as result;
