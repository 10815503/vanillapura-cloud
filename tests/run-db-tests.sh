#!/usr/bin/env bash
# ============================================================
# run-db-tests.sh  -  automated database tests
#
# Builds a fresh test database with the same script the deployment uses
# (scripts/db-setup.sh), then runs every tests/sql/test_*.sql file.
# Any failed check stops the run with a non-zero exit code, which fails
# the CI pipeline.
#
# Needs a PostgreSQL superuser connection in PGHOST/PGUSER/PGPASSWORD.
# In GitHub Actions this is a throwaway postgres:16 service container.
# ============================================================
set -euo pipefail
cd "$(dirname "$0")/.."

export PGSSLMODE="${PGSSLMODE:-disable}"
TEST_DB="${TEST_DB:-vanillapura_test}"
APP_DB_PASSWORD="test-app-$(openssl rand -hex 8)"
DEMO_STAFF_PASSWORD="test-staff-$(openssl rand -hex 8)"
DEMO_LEADERSHIP_PASSWORD="test-lead-$(openssl rand -hex 8)"
export APP_DB_PASSWORD DEMO_STAFF_PASSWORD DEMO_LEADERSHIP_PASSWORD

psql -X -q -d postgres -c "DROP DATABASE IF EXISTS $TEST_DB" -c "CREATE DATABASE $TEST_DB"
PGDATABASE="$TEST_DB" scripts/db-setup.sh > /dev/null

# Running setup a second time must be safe (it runs on every deployment)
PGDATABASE="$TEST_DB" scripts/db-setup.sh > /dev/null
echo "Setup ran twice without errors (idempotent)"

for f in tests/sql/test_*.sql; do
  echo "--- $f"
  psql -X -q -v ON_ERROR_STOP=1 -d "$TEST_DB" \
       -v staff_password="$DEMO_STAFF_PASSWORD" -f "$f" 2>&1 \
    | sed -e 's/^psql:[^ ]* NOTICE:  //' -e '/^DO$/d' -e '/^SET$/d' -e '/^RESET$/d'
done

echo "All database tests passed"
