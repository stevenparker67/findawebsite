# Isolated PostgreSQL CI results

Run 49009897457: success. Run 49010033953: success. Expanded assertions cover deleted session, stale TOTP and removed owner, in addition to original suspension and replay checks.

Mock auth only; real Supabase sessions, RLS access, concurrency, owner enrollment and dashboard integration remain unverified. No production deployment.

Run 49010199797: success. Effective function, column and table permission assertions passed for anon, authenticated and service_role in the disposable fixture. Production grants and actual API calls remain unverified.
