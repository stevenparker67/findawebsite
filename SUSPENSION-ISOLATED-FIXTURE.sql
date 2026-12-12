-- Disposable PostgreSQL fixture ONLY. Never execute on production.
-- Run in a fresh empty database before SUSPENSION-AUTH-INTEGRATED-DRAFT.sql.
-- Mock auth functions are NOT real Supabase authentication.
create role anon nologin;
create role authenticated nologin;
create role service_role nologin;
create schema auth;
create schema private;
create table auth.users(id uuid primary key);
create table auth.sessions(id uuid primary key,user_id uuid references auth.users(id));
create table auth.mfa_factors(user_id uuid references auth.users(id),status text,factor_type text);
create function auth.jwt() returns jsonb language sql stable as $$ select coalesce(nullif(current_setting('request.jwt.claims',true),''),'{}')::jsonb $$;
create function auth.uid() returns uuid language sql stable as $$ select (auth.jwt()->>'sub')::uuid $$;
create table public.businesses(id uuid primary key,approved boolean default false,payment_status text default 'unpaid',founding_business boolean default false,founding_slot integer,free_until timestamptz,paid_until timestamptz);
alter table public.businesses enable row level security;
create policy "Submit business registration" on public.businesses for insert to anon,authenticated with check (not approved);
create policy "Read approved businesses" on public.businesses for select to anon,authenticated using (approved);
grant select on public.businesses to anon,authenticated;
grant usage on schema auth to anon,authenticated;
-- Fixture intentionally omits production-only columns and integrations.
-- The consolidated draft rolls back; assertions must be inserted before its final rollback.
