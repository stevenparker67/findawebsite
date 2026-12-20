# Combined release candidate — 19 December 2026
This is the prepared pre-launch batch, not permission to publish or take money.
Production main when staging began: 62e986856bebbb0ae7047fab6516fbdd2f3d8f41.
The staging branch includes the existing feedback review, complete nationwide
search paging, lightweight essential-place tiles, location clearing, privacy
and terms drafts, safe registration retries and simpler private activity links.
The 20 December reconciliation preserves current main's consent-based referral
statistics, revised regional registration guidance and rate-limit handling.
The receipt migration guard now matches the current registration RPC and
does not count a referral twice when replaying an identical application.

## Build once before publication
The portable-directory workflow builds the complete stage with the same
command as Netlify, checks the **actual build output**, and makes one
directory-site archive (retained for 3 days). Rebuild at launch if it has
expired or the candidate changes. The archive is NOT deployed by the workflow.
It includes the generated _headers file with all pre-launch security and
privacy headers, plus the existing script integrity hashes. The publish
folder contains no tests, migration scripts, admin preview or repo history.
The global noindex rule stays in place until Steven authorises the real launch;
private admin/report pages must remain noindex/no-store afterwards.

## Existing launch-week sequence
1. Confirm target branch and live project, and review the existing outstanding
   launch gates (particularly ICO/privacy decisions in launch-privacy.md,
   final customer acceptance, and separate payments sandbox readiness).
2. Before publishing the new pages, apply the reviewed feedback-review.sql
   and registration-retry.sql as controlled Supabase migrations. The latter
   verifies the exact original registration RPC signature and source. Stop on
   drift or incompatibility. Verify the schema and permissions without changing
   real applicant records. The SQL tests are disposable fixtures, NOT migrations.
   Keep paid registrations gated off. Preserve the separately authorised
   complimentary expiry reminder configuration; do not send test emails.
3. Confirm the candidate package passed. Publish the combined batch through
   the connected production Git deployment once, only with Steven's approval
   and sufficient remaining Netlify credits. Do not also upload the archive.
   A standalone archive is a fallback, not a second deployment.
4. Perform the agreed launch-week acceptance checks once against the published
   candidate; fix any issue and batch corrections. Remove public noindex only
   at authorised launch, retaining private-page indexing and cache protection.
   Paid sign-ups are a separate explicit cutover after verified sandbox tests.

If a build fails, the current site remains live. If publication later has a
problem, preserve the additive database records and assess a fix-forward
code change before any extra deployment. Do not remove receipt or feedback
data automatically. This candidate does not certify legal compliance or
authorise any payment, email delivery, public indexing, or spending.
