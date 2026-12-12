#!/usr/bin/env bash
set -euo pipefail
# Requires a fresh disposable local PostgreSQL instance. Never use production credentials.
# Creates and destroys a randomly named local test database.
unset PGHOST PGHOSTADDR PGDATABASE PGSERVICE PGSERVICEFILE PGPORT PGUSER PGPASSWORD
db="suspension_test_${RANDOM}_${RANDOM}"
createdb -h /var/run/postgresql "$db"
trap 'dropdb -h /var/run/postgresql "$db"' EXIT
psql -X -h /var/run/postgresql -d "$db" -v ON_ERROR_STOP=1 -f SUSPENSION-ISOLATED-FIXTURE.sql
{ sed '$d' SUSPENSION-AUTH-INTEGRATED-DRAFT.sql; cat SUSPENSION-ISOLATED-ASSERTIONS.sql; printf '\nrollback;\n'; } | psql -X -h /var/run/postgresql -d "$db" -v ON_ERROR_STOP=1
