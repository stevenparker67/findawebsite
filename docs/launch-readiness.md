# Find UK Business launch readiness

Updated 26 December 2026. Target: complete the beta app for 27 December, with public launch planned for 2027. Paid registrations remain paused. No paid services or real payment tests were authorised.

Use this checklist to avoid repeating verified work. A checked item means the stated check passed, not that every related scenario is complete.

## Founding listings and access

- [x] Public directory exposes only approved, currently eligible listings; the two new approved listings were visible under the anonymous database role and the pending applicant remained hidden.
- [x] First 50 eligible small independent businesses per main location receive 12 months free; the existing allocation and expiry controls remain in place.
- [x] Administrator approval now requires a separate ownership and eligibility confirmation with a recorded reason. Repository change 7458127 and database migration require_founding_eligibility_review_evidence.
- [x] Rolled-back database test denied missing and empty evidence and confirmed valid evidence allocated a slot. No applicant or allocation changed during the test.
- [x] Anonymous and ordinary signed-in roles cannot read registration emails, write approval or expiry fields, or update/insert/delete business records directly.
- [x] Ordinary signed-in role was denied review history, approval and private discovery reports.
- [ ] Remaining security regression coverage: authenticated cross-business operations, guest expiry, all privileged RPCs, full secret scan and live public browser testing.
- [ ] Resolve remaining application-specific verification issues separately from development.

## Payments

- [x] Paid registrations remain paused in registration and database flow, with no live payments or subscriptions recorded at this review.
- [x] Legacy webhook fails safely on unexpected successful live checkout instead of changing listing payment state. Isolated test cases covered test checkout, live checkout, invalid signature, unsupported method, unrelated event, invalid listing reference, unpaid checkout and storage failure. Deployed edge function version 14; actual endpoint GET returned 405 and invalid signature returned 400.
- [x] Anonymous and ordinary signed-in users cannot write to sandbox payment ledger RPCs.
- [x] Rolled-back isolated billing ledger test verified the monthly introductory offer, annual plan, both checkout/invoice event orders, duplicate and conflicting events, monthly renewal, expiry boundaries, and rejection of a 99p renewal. No real payments or permanent test records.
- [ ] Complete sandbox Stripe webhook delivery end to end, especially cancellation and failed-renewal events. The isolated ledger test is not a Stripe delivery test.
- [ ] Prepare and verify live-mode equivalents before enabling paid registration. Never take real payments during sandbox testing.

## Map

- [x] Nationwide essential places dataset: 361,747 mapped records; sports dataset: 143,635 records. Coverage is incomplete and depends on OpenStreetMap.
- [x] Checked essential and sports tiles in Bristol, Cardiff, Edinburgh, Belfast and Manchester; all ten tile counts matched their manifest and all coordinates were in the correct tile.
- [ ] Live mobile map interaction, category selection, local search/radius, geolocation, directions links and postcode/town centre smoke tests.

## Dashboard, email and public pages

- [x] Admin dashboard and private listing activity reporting exist. Expiry reminders have a private delivery register and launch-gated queue.
- [x] Rolled-back database tests verified website clicks, views, phone taps and valid mapped directions, denied activity for pending listings or unmapped directions, and confirmed private report issuance, accurate statistics, invalid code denial and revoked code denial. No test activity, location or report codes were saved.
- [ ] Verify the public click/view counters and private report page in the live browser UI.
- [ ] Verify automatic registration alerts and reminder delivery without emailing real businesses during a simulated test.
- [x] Terms and privacy draft updated to reflect free periods, no automatic free-to-paid conversion, paused paid registration, public contact fields and map services. Registration now has a notice linking to terms and privacy before submission.
- [ ] Confirm final operator/contact details, lawful bases, actual retention schedule, international transfers, refund/cancellation terms and ICO requirements. Legal pages remain development drafts until reviewed.
- [ ] Complete keyboard, contrast, mobile layout and accessibility checks.
- [x] Verified current public deployment of Admin, terms, privacy and registration pages on the custom domain. Live public REST API returned both approved listings, hid the pending applicant and denied private email access.
- [ ] Complete main search UI, registration navigation and map interaction smoke tests on mobile.

## Launch promotion

- [ ] Confirm launch date and remove preview language only when launch gates are met.
- [ ] Prepare no-cost launch promotion, including Daily Shipped, and measure referral results. No submissions yet.
