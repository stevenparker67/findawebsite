# Nationwide directory search staging
This fixes the single-response listing limit without changing public visibility or
payment rules. Search uses ordered UUID keyset pages of up to 500 approved,
RLS-visible rows. Only the first query requests an exact count, so a small
directory needs one request. If a lower API cap is set, the search still proceeds.
Expired/unavailable listings are not fetched, and a failed page fails the whole
search instead of showing an inaccurate partial result. A superseded search
stops paging and cannot replace current results.

Tests: synthetic 1,207 rows (1,205 visible), reduced API cap, favourite filters,
failed/duplicate pages, superseded search, and browser regression. Disposable
Postgres fixture uses the actual SELECT policies inspected on 19 December 2026.
No production data or config has been changed. This still downloads visible
directory metadata for local matching; server-side indexed lookup is a future
scalability optimization, not part of the launch requirement.
