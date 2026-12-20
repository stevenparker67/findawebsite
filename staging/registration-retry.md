# Registration receipt staging
A successful database commit followed by a lost network reply previously made
the next registration generate a different UUID, potentially creating a second
application or reporting a previously consumed guest invitation as expired.

The existing application RPC keeps its validation, invite redemption, capacity
queue and paid-plan pause. The staged additive private receipt table atomically
claims the application UUID inside the same transaction; the SHA-256 of the
exact request and plan binds the receipt to that submission. It contains no
cleartext application fields or invite. A receipt returns only the original
generic outcome, not current approval status or applicant details. Failed
transactions roll back the receipt and invitation redemption, while identical
concurrent calls wait for the first commit. The receipt cascades with business
deletion and is inaccessible directly to anonymous/authenticated clients.

The optional referral source is included only when consent exists at the
initial submission. Identical retries do not count a second application
towards aggregate referral statistics. Rate-limited requests retain the
current server's explicit guidance; a definite rejection permits a new attempt.

The browser holds the exact pending payload in page memory only, locks edits
when the outcome is uncertain, and offers a retry of that same payload. A
definitive validation rejection allows editing and a new attempt. The user is
warned before leaving and asked to contact us before starting again if the page
closes. This does not deduplicate independent sessions or arbitrary new IDs.

During the launch week, verify the exact current RPC against the guarded
migration source before transforming the staged SQL into an authorised
migration. Apply and verify the additive database change first, then publish
the new form together with other staged changes. Do not apply tests to the
live project. Do not enable payments, send emails or submit real registrations.
