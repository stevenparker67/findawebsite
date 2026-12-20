# Local advertising limits · staging only

This replaces the unpublished bakery pilot. Apply registration-retry.sql before bakery-queue.sql on a full isolated copy first. Publish the paired register and reviews pages together with their matching backend and refreshed CSP hashes. Never install test fixtures. The migration checks the original trade functions, existing category keys and missing public pins. Resolve mismatches before rollout.

## Starting settings

All 35 category and service-type combinations start at five places. Everyday shops use half a mile, frequent visits one mile, occasional visits 2.5 miles and eight mobile trades 10 miles. The admin category selector controls each independently across the UK. Existing higher town settings take precedence for applications in that town. Other categories keep town limits. Online listings and the separate founding cap of 50 retain their own rules.

## Reviewing an application

Check the suggested category against the business. Free text can still miss an alias. Confirm the physical shop entrance against its public address. For mobile applicants, confirm a public landmark in the main town they serve. Never use a home address. Mobile service centres are private and do not extend customer search coverage. Existing mobile reservations without a centre count by town until verified centres are backfilled. Saved points require manual correction and a capacity check if wrong.

Active listings and pending reservations count. The distance is measured in a straight line from each applicant, across town boundaries. It does not guarantee a particular journey length. For mobile applicants, each declared town is checked against the union of nearby businesses and those serving that town, counting each once. All towns need space. Town totals alone cannot measure local capacity.

Changes affect new and waiting applications. No existing reservation is displaced. Saving a pin, changing a rule or refreshing the dashboard rechecks the queue in ticket order for eligible applicants. Approval is still separate. No automatic promotion email is sent. Essential map data uses its own dataset.

## Release checks

The disposable fixture uses the original trade key and queue functions with simulated auth, simplified tables and town matching. Verify full-schema constraints, actual area expansion, legacy mobile centres, administrator permissions, concurrent approvals and registration receipts together before publishing. Review broad category labels, public pins and existing town overrides.
