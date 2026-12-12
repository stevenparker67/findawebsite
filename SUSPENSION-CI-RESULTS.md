# Isolated PostgreSQL CI results

Run 49009897457: success. Run 49010033953: success. Expanded assertions cover deleted session, stale TOTP and removed owner, in addition to original suspension and replay checks.

Mock auth only; real Supabase sessions, RLS access, concurrency, owner enrollment and dashboard integration remain unverified. No production deployment.
