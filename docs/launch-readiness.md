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
- [x] Rolled-back regression tests confirmed unauthorized users cannot invoke eight additional admin RPCs, forge approval/owner/payment/expiry fields through registration, use a paid or guest invitation bypass, or overwrite an existing listing ID. Active guest listing visible, expired and pending guest listings hidden.
- [x] Scanned all 33 current repository source/configuration/documentation files identified from the public Git tree for common private key, Stripe, Supabase, GitHub, AWS and JWT credential patterns. No matches found. This does not cover deleted history or credentials outside the repository.
- [x] Reviewed all 15 public-schema RPC entry points callable by visitor or signed-in roles and remaining security advisors. Registration validates core fields and has a similar-mobile-submission burst guard (third similar mobile application inside ten minutes is blocked); guest invitations are single-use, paid enrollment paused, and pending listings require admin review. Report tokens are 64 characters, hashed and time-limited. Public activity counts are estimates, not verified unique people: anonymous callers can repeat valid activity/discovery requests, and non-mobile applications do not have a general anti-bot throttle. Monitor unusual traffic during beta; stronger bot protection is a future risk-control decision, not a completed capability.
- [x] Moved the two discovery SECURITY DEFINER routines into private schema behind SECURITY INVOKER public wrappers (migration `isolate_discovery_privileged_functions`). Rolled-back tests before and after deployment verified anonymous discovery count, invalid channel ignored, anonymous and non-admin report denied, admin report returned. No permanent test activity. Security advisers now show no exposed SECURITY DEFINER warnings; 27 informational RLS-without-policy tables were verified to deny table grants for anonymous and signed-in roles. One warning remains: leaked password protection requires a paid Supabase plan (https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection); no upgrade authorised.
- [ ] Resolve remaining application-specific verification issues separately from development.

## Payments

- [x] Paid registrations remain paused in registration and database flow, with no live payments or subscriptions recorded at this review.
- [x] Legacy webhook fails safely on unexpected successful live checkout instead of changing listing payment state. Isolated test cases covered test checkout, live checkout, invalid signature, unsupported method, unrelated event, invalid listing reference, unpaid checkout and storage failure. Deployed edge function version 14; actual endpoint GET returned 405 and invalid signature returned 400.
- [x] Anonymous and ordinary signed-in users cannot write to sandbox payment ledger RPCs.
- [x] Rolled-back isolated billing ledger test verified the monthly introductory offer, annual plan, both checkout/invoice event orders, duplicate and conflicting events, monthly renewal, expiry boundaries, and rejection of a 99p renewal. No real payments or permanent test records.
- [x] Independently matched 21 previously received sandbox lifecycle events to Stripe delivery-success records: 10 subscription updates, 8 paid invoices, 2 cancellations, and 1 failed invoice. All matched events were test-mode and had no pending webhooks. Cancelled paid subscriptions retained access within the original period; failed invoice was unconfirmed with no paid access. Isolated ledger tests remain separate evidence.
- [ ] Prepare and verify live-mode equivalents before enabling paid registration. Never take real payments during sandbox testing.

## Map

- [x] Nationwide essential places dataset: 361,747 mapped records; sports dataset: 143,635 records. Coverage is incomplete and depends on OpenStreetMap.
- [x] Checked essential and sports tiles in Bristol, Cardiff, Edinburgh, Belfast and Manchester; all ten tile counts matched their manifest and all coordinates were in the correct tile.
- [x] GitHub Actions synthetic browser testing (commit 23278002, run 51932059672) passed favourites, half/one-mile filters, nearest physical premises, online/mobile results, town centring, exact map radius, nearest places, marker navigation, sports filtering, phone/desktop sizing and JavaScript error checks.
- [x] Read-only browser smoke test against the live domain at 390×844 verified the Bristol directory, location permission, map town centre, pharmacy filter, 5-mile radius, nearest results and public postcode service. Base-map image downloads and all non-read requests were blocked. GitHub Actions run 51932809586 passed.
- [ ] Optional final acceptance on Steven’s own phone/tablet; the automated viewport simulates phone dimensions.

## Dashboard, email and public pages

- [x] Admin dashboard and private listing activity reporting exist. Expiry reminders have a private delivery register and launch-gated queue.
- [x] Rolled-back database tests verified website clicks, views, phone taps and valid mapped directions, denied activity for pending listings or unmapped directions, and confirmed private report issuance, accurate statistics, invalid code denial and revoked code denial. No test activity, location or report codes were saved.
- [x] GitHub browser suite exercised the private report page with simulated response, closing the report and verifying displayed website count at four viewport widths. Live counter and report database tests are recorded above.
- [ ] Live report page access smoke test with an authorised report code (avoid generating real report codes unnecessarily).
- [x] Registration alerts: 46 queued, 46 marked sent, zero pending. Latest three alert subjects matched the Gmail Sent and Inbox copies and sole intended recipient.
- [x] Expiry automation enabled. Database reminder stage now matches exact UK calendar days 30, 7 and 1, plus post-expiry stage. Nine date tests passed, including British Summer Time; rollback tests verified preparation, finalisation, duplicate denial and active/pending/expired guest visibility. No test emails sent or permanent test records created.
- [ ] Verify first real expiry email once a genuine listing becomes due.
- [x] Terms and privacy draft updated to reflect free periods, no automatic free-to-paid conversion, paused paid registration, public contact fields and map services. Registration now has a notice linking to terms and privacy before submission.
- [x] Owner explicitly confirmed the business address for public use. Terms and privacy now contain the operator name and contact address. Privacy draft explains the intended lawful bases, email service and retention criteria.
- [ ] Confirm final retention schedule and international transfer safeguards, refund/cancellation terms before paid enrolment and ICO obligations. Legal pages remain development drafts until reviewed.
- [x] Seven public/admin pages passed static accessibility checks (document language, viewport, unique IDs, labelled controls, image alternative text and named buttons). Homepage has keyboard skip link and main landmark; homepage/registration focus indicators and input borders improved (border contrast 3.71:1), and small-screen grids/padding adjusted. GitHub browser regression passed four viewport widths (320, 360, 768, 1366 px); it checked keyboard skip navigation, all seven page journeys and both mobile region confirmation outcomes, no horizontal overflow and no JavaScript errors. Run 51932059689, commit 23278002.
- [ ] Full screen-reader/assistive technology and real-device accessibility checks remain.
- [x] Verified current public deployment of Admin, terms, privacy and registration pages on the custom domain. Live public REST API returned both approved listings, hid the pending applicant and denied private email access.
- [x] GitHub Pages deployment succeeded and current custom-domain homepage and registration returned the new accessibility markup. Browser tests use isolated responses and are distinct from live phone tests.
- [x] Live browser smoke test passed registration navigation and back-to-home, with no JavaScript errors or form submissions.
- [x] Directory category regression: registered Foot care matches Health rather than Home & Garden, home-care services remain in Health, genuine home retailers remain in Home & Garden, and free-text searches still match descriptions. Browser suites 51933934712 and 51933934728 and Pages deployment 51933932850 passed; updated category logic verified on the custom domain (commit dc9553b).

## Launch promotion

- [ ] Confirm launch date and remove preview language only when launch gates are met.
- [x] Prepared £0 launch promotion plan (below), including a referral measurement plan. No submissions or spending. Actual results can only be measured once promotion starts.

### No-cost launch promotion plan

Publish only after public-launch gates are met. Keep paid advertising paused if live billing is not ready.

- Daily Shipped: https://dailyshipped.com/submit — free listing verified on 26 December. Sign-in required, editorial review, one listing per site. Use the canonical domain, existing logo and accurate product summary; verify ownership if needed. Do not submit while preview-only.
- Product Hunt: https://help.producthunt.com/en/articles/17734646-8-launch-faq-and-myths — free maker submission verified on 26 December. Use an existing verified personal account, product URL, name, tagline, description, launch tag, logo and at least one actual screenshot. Homepage placement is not guaranteed.
- Facebook and Pinterest: reuse the existing posts/QR artwork and replace any outdated GitHub Pages URLs with https://findukbusiness.co.uk/. Publish to existing accounts only, without paid boosts.
- Suggested launch tagline: Find UK businesses, everyday essentials and local places in one app.
- Suggested description: Find UK Business helps people discover independent UK businesses and nearby essentials using category and location search, nationwide map data and direct website links. Businesses can apply for a listing; applications are reviewed before publication. The first 50 eligible independent businesses in each area may qualify for 12 months of free advertising. Coverage varies by area.
- Measurement: record baseline and then 7-day and 30-day opted-in visits and applications in the existing admin discovery report, plus approved listings. Use `https://findukbusiness.co.uk/?utm_source=facebook` for Facebook, `?utm_source=qr` for QR and `?utm_source=other` where external sites allow tagged links. Pinterest and external directories currently share the “Other websites” bucket; use any platform-provided outbound click reports to distinguish them, rather than claiming precise attribution. Counts are consent-based estimates and not unique-user counts. No tracking expansion or paid ads.
- Actual publication and referral review: wait for public launch; no launch directory submission or social post has been made by this review.
