# Feedback review staging
Completes the existing private beta feedback inbox. The visitor form is unchanged.
Administrators can mark a report reviewed, show reviewed reports, and reopen a report.
No third-party notifications or public deployment. The new database column and policy
are intentionally staged, not applied to the production project.

Before publishing: run the disposable database and browser tests, then create and
apply the reviewed feedback-review migration to the target database. Deploy the
frontend only after the migration is confirmed. Batch this with other launch work.
The standalone SQL file is kept outside the automatic migrations directory until
migration tooling is available. Never use the test fixture against production.
