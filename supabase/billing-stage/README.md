# Staged advertising payment validator

This is **not deployed** and is not a migration. It is a pure, fail-closed
validation layer for the future live subscription webhook. No secrets, live
catalogue IDs, real customer records or environment changes are included.

Validated plan rules: monthly GBP 1.99, yearly GBP 14.99, and WELCOME99
only on the first monthly checkout and its matching initial invoice.
Both checkout and initial invoice must refer to the same subscription,
invoice, price and amount. An unrelated renewal cannot create an association.

Call the validator only after Stripe signature verification, using a
server-owned, mode-specific allowlist of payment links, prices and the
promotion-code ID. Retrieve all invoice payments server-side using the
matching Stripe mode/account; only accept the intended single paid
PaymentIntent of the exact GBP amount. Do not substitute an event's
`invoice.paid` status for this evidence. A missing or incomplete payment
list is rejected, not treated as success. When Stripe or storage is temporarily
unavailable, retry processing; do not silently acknowledge lost valid events.

Run `node --test supabase/billing-stage/normalize.test.mjs` from the repository
root. Tests use synthetic IDs and isolated payloads. A genuine sandbox monthly
checkout, matching paid initial invoice and its retrieved invoice payment, plus
a separate genuine recurring invoice with its Stripe payment, were checked
against the validator on 19 December 2026; neither changed production data.

Before integration:
- confirm the actual live catalogue, promotion eligibility/one-redemption
  policy and signing configuration from Stripe (not deploy-time guesses);
- write authenticated/server-owned event ingestion and atomic durable
  deduplication of event, session, invoice and subscription-to-business links;
- verify approval and listing ownership, reject competing links, preserve
  already-paid periods on cancellation/failure, evaluate each paid window
  independently and ensure expiry hides listings; guard against stale events;
- backtest the assembled integration against real sandbox checkout and
  accelerated subsequent renewal, expiry, cancellation and failed-payment
  delivery; audit public access and the existing production data;
- only then review production migration/deployment, rollback and payment
  re-enablement. No payment re-enablement is implied by this branch.

## Sandbox database milestone (19 December 2026)

`isolated-ledger.sql` was installed in a dedicated `billing_stage` schema in
FindAWebsite's existing Supabase project. It does not read or modify production
listings/payments, or the earlier sandbox tables. The service-only RPC accepts
test events only. The SQL regression script ran using synthetic data in a
transaction rolled back at the end; no test rows remain. RLS is enabled on
all four tables, and anonymous/authenticated users lack schema/RPC access.
The sandbox's advisory transaction lock serializes valid event ingestion.

Important: a client-provided business UUID alone is insufficient. The isolated
ledger requires an independent server-authorised checkout session, business
and price association. A production integration must generate and persist
that binding securely before sending the customer to checkout; the current
payment-link flow must not be treated as proof of business ownership.

`handler.mjs` handles signature verification, Stripe payment evidence and
durable response/retry outcomes via injected dependencies.
`commit-adapter.mjs` calls the sandbox-only RPC with a server-held service role
JWT; its HTTP behavior is tested with synthetic responses, not live credentials.
Run all JavaScript tests with `node --test supabase/billing-stage/*.test.mjs`.
The sandbox ledger is deployed; the new webhook handler is not deployed.
Full Stripe-to-handler-to-RPC delivery, concurrent delivery stress testing,
production checkout authorization and production cutover remain pending.

## Authorised checkout issuance (19 December 2026)

The new checkout issuer resolves a short-lived opaque token to an approved
fixture, fixed plan/price, and reserved introductory-offer eligibility. The
server creates a sandbox Checkout Session using a stable idempotency key;
its URL is withheld until the database binds that exact session to the offer.
The database refuses expired/unapproved offers, live session identifiers,
cross-offer reuse and second introductory-offer reservations. The new
`isolated-checkout-offers.sql` schema/RPCs were installed and tested with
rolled-back synthetic records only; public roles cannot call them.
The previous normalizer now accepts server-created sessions with the expected
metadata marker, **subject to the existing independent ledger authorization**.
The old payment-link format remains supported for historical sandbox records.
The issuer and RPC/Stripe adapters are staged, not deployed; their HTTP
behavior uses mock responses. The former automatic-tax checkout blocker was resolved in the sandbox-only
issuer by disabling automatic tax and adaptive pricing on the test session.
No Stripe account Tax Settings or tax registrations were changed. Stripe Tax has no
registrations in the sandbox. Production use also needs secure admin-side
offer minting, actual webhooks and a launch review; unused introductory
reservations are not automatically released in this implementation.


## Genuine authorized sandbox checkout — verified 19 December 2026

- The staged issuer generated a monthly WELCOME99 test checkout from a real
  approved, isolated database offer, using the connected Stripe sandbox API.
  The database bound the exact session before its checkout URL was released.
- Stripe-hosted checkout accepted the official test card; Stripe API confirmed
  session complete, paid, subscription mode, GBP subtotal 199p and total 99p,
  and an actual paid initial invoice plus one successful matching PaymentIntent.
- Actual Stripe checkout.session.completed and invoice.paid events retrieved
  directly from the sandbox passed the existing normalizer and matched on
  subscription, invoice, price and amount. The service-only sandbox ledger
  accepted the invoice first, kept the fixture hidden, then made it visible
  after the matching authorized checkout event. Replays of both were duplicates.
- The existing isolated webhook probe received customer.subscription.created
  (active) and invoice.paid for the same subscription. Paid period: 19 December
  2026 19:07:46 UTC to 19 January 2027 19:07:46 UTC. The fixture remains available
  for lifecycle testing (synthetic listing UUID d98b6519-4386-4ee0-9f44-b4fe1db4b4a3;
  test subscription suffix UssArLwz).
- Full JavaScript regression suite: 77 passed, 0 failed. No production rows,
  live payments, Netlify deployment or production branch changes. An obsolete
  sandbox webhook targeting the production payment table was disabled; the
  isolated sandbox probe remains enabled. No account tax settings changed.

Scope: genuine sandbox checkout and first invoice gate verified. Issuer and
full handler remain staged (not deployed); connected APIs bridged the issuer
and the actual retrieved events into the isolated ledger. HTTP adapter
serialization/idempotency is unit-tested, not verified through a deployed issuer.
Actual full signature-verified handler delivery and automated subscription
renewal/failure/cancellation/expiry reconciliation remain launch gates. Keep
production payments untouched until those pass. Review tax handling before
production, including if VAT status changes.
