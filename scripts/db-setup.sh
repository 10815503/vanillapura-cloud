#!/usr/bin/env bash
# ============================================================
# db-setup.sh  -  sets up or updates the VanillaPura database
#
# Safe to run on every deployment:
#   * first run: creates the tables (01) and loads the simulated store (02)
#   * every run: installs/updates the sync function (04) and the
#     least-privilege app role (05)
#
# Required environment variables:
#   PGHOST, PGUSER, PGPASSWORD, PGDATABASE   server admin connection
#   APP_DB_PASSWORD                          password for vanillapura_app
#   DEMO_STAFF_PASSWORD, DEMO_LEADERSHIP_PASSWORD   demo sign-in passwords
# Optional: PGSSLMODE (default: require)
# ============================================================
set -euo pipefail

: "${PGHOST:?}" "${PGUSER:?}" "${PGPASSWORD:?}" "${PGDATABASE:?}"
: "${APP_DB_PASSWORD:?}" "${DEMO_STAFF_PASSWORD:?}" "${DEMO_LEADERSHIP_PASSWORD:?}"
export PGSSLMODE="${PGSSLMODE:-require}"
export PGOPTIONS="${PGOPTIONS:--c client_min_messages=warning}"

DB_DIR="$(cd "$(dirname "$0")/../database" && pwd)"
PSQL=(psql -v ON_ERROR_STOP=1 -X -q)

echo "Connecting to $PGHOST / $PGDATABASE as $PGUSER"

has_schema=$("${PSQL[@]}" -tA -c "SELECT to_regclass('public.products') IS NOT NULL")
if [[ "$has_schema" != "t" ]]; then
  echo "First deployment: creating tables and loading the simulated store"
  "${PSQL[@]}" -f "$DB_DIR/01_schema.sql"
  "${PSQL[@]}" -v staff_password="$DEMO_STAFF_PASSWORD" \
               -v leadership_password="$DEMO_LEADERSHIP_PASSWORD" \
               -f "$DB_DIR/02_seed_simulated_store.sql"
else
  echo "Tables already exist: keeping existing data"
fi

echo "Installing the sync function"
"${PSQL[@]}" -f "$DB_DIR/04_sync_function.sql"

echo "Configuring the least-privilege app role"
"${PSQL[@]}" -v app_password="$APP_DB_PASSWORD" -f "$DB_DIR/05_app_role.sql"

echo "Database setup complete"
