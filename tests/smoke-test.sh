#!/usr/bin/env bash
# ============================================================
# smoke-test.sh  -  checks a deployed VanillaPura app end to end
#
# Usage:  tests/smoke-test.sh https://<app-url>
# Needs:  DEMO_STAFF_PASSWORD and DEMO_LEADERSHIP_PASSWORD in the environment
#         (the deploy pipeline reads them from Key Vault).
#
# Runs after every deployment. Any failed check exits non-zero and
# fails the pipeline.
# ============================================================
set -uo pipefail

BASE_URL="${1:?Usage: smoke-test.sh <base-url>}"
BASE_URL="${BASE_URL%/}"
: "${DEMO_STAFF_PASSWORD:?}" "${DEMO_LEADERSHIP_PASSWORD:?}"

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
failures=0

pass() { echo "  PASS  $1"; }
fail() { echo "  FAIL  $1"; failures=$((failures + 1)); }

# status <name> <expected> <curl args...>
status() {
  local name="$1" expected="$2"; shift 2
  local code
  code=$(curl -s -o "$WORK/body" -w '%{http_code}' --max-time 30 "$@")
  if [[ "$code" == "$expected" ]]; then pass "$name (HTTP $code)"; else fail "$name (expected $expected, got $code)"; fi
}

login() {   # login <jar> <email> <password>
  curl -s -o "$WORK/body" -D "$WORK/headers" -w '%{http_code}' --max-time 30 \
       -c "$1" -H 'Content-Type: application/json' \
       -d "{\"email\":\"$2\",\"password\":\"$3\"}" "$BASE_URL/api/auth/login"
}

echo "Smoke testing $BASE_URL"

# 1. Wait for the app (Container Apps scales to zero, so the first request can be slow)
for attempt in $(seq 1 20); do
  code=$(curl -s -o "$WORK/body" -w '%{http_code}' --max-time 30 "$BASE_URL/api/health/db" || true)
  [[ "$code" == "200" ]] && break
  echo "  waiting for the app (attempt $attempt, HTTP $code)"; sleep 15
done
if [[ "$code" == "200" ]] && grep -q '"database":"connected"' "$WORK/body"; then
  pass "Health check: app is up and connected to PostgreSQL"
else
  fail "Health check: app or database not reachable (HTTP $code)"
  echo "Smoke test failed: app never became healthy"; exit 1
fi

# 2. Front end is served
status "Front end loads" 200 "$BASE_URL/"

# 3. Anonymous users are blocked from data
status "Signed-out request to inventory is rejected" 401 "$BASE_URL/api/inventory"

# 4. Staff sign-in and role checks
code=$(login "$WORK/staff" staff@vanillapura.test "$DEMO_STAFF_PASSWORD")
[[ "$code" == "200" ]] && pass "Staff sign-in (HTTP 200)" || fail "Staff sign-in (HTTP $code)"
if grep -qi '^set-cookie: vp_auth=.*secure' "$WORK/headers" && grep -qi '^set-cookie: vp_auth=.*httponly' "$WORK/headers" \
   && grep -qi '^set-cookie: vp_auth=.*samesite=strict' "$WORK/headers"; then
  pass "Login cookie is Secure, HttpOnly and SameSite=Strict"
else
  fail "Login cookie is missing Secure, HttpOnly or SameSite=Strict"
fi
status "Staff can view inventory" 200 -b "$WORK/staff" "$BASE_URL/api/inventory"
status "Staff is blocked from leadership dashboard data" 403 -b "$WORK/staff" "$BASE_URL/api/dashboard/kpis"

# 5. Leadership sign-in and role checks
code=$(login "$WORK/lead" leadership@vanillapura.test "$DEMO_LEADERSHIP_PASSWORD")
[[ "$code" == "200" ]] && pass "Leadership sign-in (HTTP 200)" || fail "Leadership sign-in (HTTP $code)"
status "Leadership can load dashboard KPIs" 200 -b "$WORK/lead" "$BASE_URL/api/dashboard/kpis"
status "Leadership can read the sync log" 200 -b "$WORK/lead" "$BASE_URL/api/sync/runs"
status "Leadership cannot change stock" 403 -b "$WORK/lead" -X PUT -H 'Content-Type: application/json' \
       -d '{"newQuantity":1,"reason":"smoke test"}' "$BASE_URL/api/inventory/1"

# 6. Wrong password is rejected
code=$(login "$WORK/bad" staff@vanillapura.test "not-the-password")
[[ "$code" == "401" ]] && pass "Wrong password rejected (HTTP 401)" || fail "Wrong password (expected 401, got $code)"

echo
if (( failures > 0 )); then echo "Smoke test FAILED: $failures check(s) failed"; exit 1; fi
echo "Smoke test passed: all checks OK"
