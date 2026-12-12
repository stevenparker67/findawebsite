-- Draft only: review and test before applying to Supabase.
begin;
create table public.complaint_decision_history (
 id uuid primary key default gen_random_uuid(),
 complaint_id uuid not null references public.business_complaints(id) on delete restrict,
 reviewer_id uuid not null,
 previous_status text not null check(previous_status in ('new','investigating','awaiting_response','resolved','dismissed')),
 next_status text not null check(next_status in ('investigating','awaiting_response','resolved','dismissed')),
 reason text not null check(char_length(trim(reason)) between 1 and 2000),
 evidence_reviewed boolean not null default false,
 response_considered boolean not null default false,
 created_at timestamptz not null default now(),
 check(next_status not in ('resolved','dismissed') or (evidence_reviewed and response_considered))
);
alter table public.complaint_decision_history enable row level security;
revoke all on public.complaint_decision_history from public, anon, authenticated;
grant select on public.complaint_decision_history to authenticated;
create policy complaint_history_admin_read on public.complaint_decision_history for select to authenticated using (exists(select 1 from public.admin_memberships where user_id=(select auth.uid())));
create index complaint_history_case_idx on public.complaint_decision_history(complaint_id,created_at);
commit;
-- No client writes. Future authorised transaction must lock complaint,
-- validate transition, append history and update status atomically.
-- Advertising suspension remains a separate decision.
