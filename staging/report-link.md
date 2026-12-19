# Simpler private listing reports
The existing administrator action issues the existing seven-day report code
and replaces the previous code. The admin now copies an owner message with a
direct link containing the same bearer code in the URL fragment. No change
to database report permissions, expiry or revocation; the owner can still
paste a code manually. The admin must verify the owner before sharing.
Nothing is sent automatically.

The report page removes the fragment from the current address/history entry
before sending the credential to the existing report RPC in a POST body.
The existing no-referrer, no-store, strict script policy and private-page
rules remain. No code or figures are written to local/session storage.
A failed request keeps the code in the password field, for the same-page
retry; success, invalid/expired access, close or page exit clear it.
A link is a bearer credential just like the original code: forwarding it
allows someone else to view those figures until expiry or revocation.
Do not share it publicly, and do not embed it in analytics or URL-shorteners.
Use the existing staging/deployment process; no migration is needed.
