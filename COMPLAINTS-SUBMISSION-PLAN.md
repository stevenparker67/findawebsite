# Secure complaint submission — implementation gate
Public submission remains disabled until abuse controls are tested.
- Use a server-side endpoint, never a privileged key in browser code.
- Accept only a valid currently listed business UUID, allowed category and 1–2000 character factual description.
- Resolve the business name server-side; do not trust a submitted name.
- Limit request size, enforce rate limits and duplicate suppression, and assess a free anti-bot challenge before enabling anonymous submissions.
- Do not store raw IP addresses unnecessarily; define retention and privacy notice before launch.
- Return a generic acknowledgement, never complaint details or internal status.
- Keep direct anonymous database insert/select/update/delete blocked.
- Never automatically suspend a listing based on a complaint.
- Test valid, invalid, oversized, repeated and unauthorised requests; test administrator access separately.
- No live deployment or paid service without approval.

## Approved malicious-report safeguards
- [ ] Test fictional rival businesses submitting false, repeated and coordinated reports.
- [ ] Flag suspicious patterns for human assessment, without assuming guilt or treating duplicate reports as independent evidence.
- [ ] Assess evidence and allow a fair business response before final enforcement.
- [ ] Restrict demonstrated reporting abuse proportionately, with safeguards against blocking genuine complaints.
- [ ] Never suspend advertising automatically based on complaint volume.

## Owner approval and joint review
- [ ] Private, permission-controlled complaint review with assistant support when explicitly requested by owner; disclose only necessary information.
- [ ] Owner explicitly approves each advertising suspension; complaint decisions alone cannot suspend listings.
- [ ] Record evidence, business response, reason, owner identity and decision in audit history.
- [ ] Test unauthorized suspension attempts and appeals before launch.
