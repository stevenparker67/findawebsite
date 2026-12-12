# Invoice handler adapter tests

Executed copied adapter logic with mocked dependencies: eight checks passed (sandbox no writes, unpaid rejection, wrong currency rejection, mode mismatch rejection, missing mapping retry 503, invalid mapping rejection, failed event ignored, fictional live event invokes mock entitlement writer once). No actual live event, database write or webhook delivery. Validator and normalization tested separately; real integration, signature verification, suspension protection and renewal clock advance remain pending.
