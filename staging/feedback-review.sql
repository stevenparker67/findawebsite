-- Staged only: apply as a reviewed migration in the launch batch, before deploying reviews.html.
-- The existing beta_feedback table permits public INSERT of four named fields only,
-- and SELECT for administrators through its current review_feedback policy.
begin;
alter table public.beta_feedback add column reviewed boolean not null default false;
revoke update on public.beta_feedback from public, anon, authenticated;
grant update (reviewed) on public.beta_feedback to authenticated;
create policy update_feedback_review_status on public.beta_feedback
for update to authenticated
using (exists (select 1 from public.admin_memberships where user_id = (select auth.uid())))
with check (exists (select 1 from public.admin_memberships where user_id = (select auth.uid())));
create index beta_feedback_review_queue on public.beta_feedback (reviewed, created_at, id);
commit;
