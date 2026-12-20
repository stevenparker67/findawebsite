# Physical bakery pilot, 20 December 2026

Unpublished. Run registration-retry.sql first. Check the paired pages, original
trigger definitions and any existing map pins before applying bakery-queue.sql.
Do not install tests or fixtures. No approved listing is removed or reallocated.
The migration stops for existing reserved physical bakeries with missing pins.
Check existing verified public locations before launch. The existing trade_key
determines category membership. Confirm the application is classified correctly.
Only the physical bakery category uses this rollout.

For a new bakery the original registration trigger holds the request at
"Confirm public premises". The applicant receives an acknowledgement.
An administrator confirms the public storefront pin against the business
address, never a residential location. The pin can appear publicly after
approval. A saved pin is locked through this tool. Incorrect pins need manual
correction and a capacity recheck before approval. Unverified requests do
not reserve a place. Ticket order applies to eligible applications on each
queue refresh. The existing dashboard refresh or limit increase runs fill_trade.
Approval still requires the existing checks and the founding cap stays separate.

Count active and reserved physical bakeries within one straight-line mile of
the proposed pin across town boundaries. This is a candidate-centred check,
not a guarantee about every possible circle or walking route. Default five.
The applicant town sets the threshold, so an increase affects future and waiting
applications for that town, including its separate mobile quota. Existing mobile
service areas still use declared towns/regions. No mobile travel-mile setting yet.
Online and other trades retain the previous rules. The nearby search filter
is independent. Further categories and editable distances require a separate review.

Validation uses disposable PostgreSQL and mocked browser requests. No production
accounts, registrations or outgoing messages. The fixture mirrors the four queue
functions and stubs town/category normalization and the surrounding schema.
Before rollout test the full registration receipt, live-schema constraints,
administrator workflow and concurrent approvals together in an isolated copy.
