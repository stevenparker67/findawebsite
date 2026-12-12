# Isolated PostgreSQL CI results

Run 49009897457: success. Run 49010033953: success. Expanded assertions cover deleted session, stale TOTP and removed owner, in addition to original suspension and replay checks.

Mock auth only; real Supabase sessions, RLS access, concurrency, owner enrollment and dashboard integration remain unverified. No production deployment.

Run 49010199797: success. Effective function, column and table permission assertions passed for anon, authenticated and service_role in the disposable fixture. Production grants and actual API calls remain unverified.

Run 49010358769: success. Anonymous-role RLS assertions passed for active paid visibility, suspension hiding, authorized reinstatement and expiry hiding. Isolated fixture only; production search and founding entitlement cases remain to be verified.

Run 49010593396: success. Founding business anonymous-role visibility, suspension, reinstatement and expiry assertions passed in isolated PostgreSQL. Production integration remains pending.
