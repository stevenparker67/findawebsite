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
behavior uses mock responses. Actual new sandbox Checkout Session creation is
blocked until Stripe's test Tax Settings have a confirmed head-office address;
no tax registration or account setting has been changed. Stripe Tax has no
registrations in the sandbox. Production use also needs secure admin-side
offer minting, actual webhooks and a launch review; unused introductory
reservations are not automatically released in this implementation.
