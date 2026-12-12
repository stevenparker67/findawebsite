# Complaint decision database tests

12 December 2026 — rollback-only synthetic test.

- PASS: simulated non-admin rejected.
- PASS: incomplete evidence/response review rejected.
- PASS: investigation and dismissal saved with exactly two history entries.
- PASS: final status dismissed.
- PASS: closed case cannot be reopened through existing decision function.

Pending: browser/API end-to-end tests, administrator read isolation, abuse detection and coordinated reports, appeal/reopening workflow, security advisor review. No real complaints or advertising affected.
