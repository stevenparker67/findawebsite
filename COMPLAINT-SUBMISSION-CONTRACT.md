# Secure complaint submission contract — pending implementation

Public endpoint accepts business UUID, category, and plain-text details (1–2000 characters). No client-supplied business name, status, source identity or timestamps are trusted.

Server verifies current listing eligibility and derives business name from database. Anonymous direct table writes remain forbidden. Return a generic acknowledgement without exposing internal records. Use server-side request size limits and abuse controls; do not reject a report solely because another report exists. Never automatically suspend advertising.

Source signals must be privacy-preserving, server-derived, short-lived and treated as imperfect (shared networks and changing devices). Do not store raw IP addresses in complaint records. Do not require customers to reveal unnecessary personal information. Define retention and access controls before deployment.

## Acceptance tests
- [ ] Valid listed business and genuine concern accepted.
- [ ] Invalid or expired listing rejected without exposing private records.
- [ ] Oversized or invalid category rejected.
- [ ] Client cannot forge status or business identity.
- [ ] Duplicate and burst signals flagged privately, without suspension.
- [ ] Separate legitimate reports remain possible.
- [ ] Anonymous complaint reads and direct writes denied.
- [ ] Owner approval required for separate advertising enforcement.
- [ ] Retention, privacy notice and appeal workflow reviewed.

No public endpoint enabled until tests pass.
