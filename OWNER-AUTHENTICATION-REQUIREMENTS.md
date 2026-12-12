# Owner authentication requirements

Development specification; not enabled.
- Enroll only the explicitly verified owner's immutable Supabase Auth user UUID in private.suspension_owners through a trusted administrative operation. Never infer ownership from email, display name or user-editable metadata.
- Require authenticated owner membership on every decision, not merely dashboard access. Require recent verified MFA and valid non-revoked session before enabling sensitive actions; verify current Supabase session/MFA APIs before implementation.
- No public enrollment endpoint, no client service key, no owner grant through registration or payment.
- Server-side decision procedure must independently enforce owner identity, investigation gates and atomic history. UI visibility is not authorization.
- Test signed-out, ordinary authenticated, non-owner admin, spoofed metadata, revoked session, insufficient MFA, verified owner, and owner removal. All remain pending actual integration.
- Owner enrollment requires explicit identity confirmation; do not select an existing account by guesswork. No live changes.
