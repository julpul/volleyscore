#!/usr/bin/env bash
# Smoke test: proves that a *running* VolleyScore instance works end to end.
# Used in CI after `docker compose up`, and by hand after deploying to AWS or Kubernetes.
#
# Usage: ./scripts/smoke_test.sh [BASE_URL]        default: http://localhost:8000
#        RETRIES=60 ./scripts/smoke_test.sh http://my-host

set -euo pipefail   # stop on any error, on unset variables, and on failures inside pipes

BASE_URL="${1:-http://localhost:8000}"
RETRIES="${RETRIES:-30}"

log()  { printf '[smoke] %s\n' "$*"; }
fail() { printf '[smoke] FAIL: %s\n' "$*" >&2; exit 1; }

log "target: $BASE_URL"

# 1. Wait until the service says it is ready (database connected).
for attempt in $(seq 1 "$RETRIES"); do
  if curl -fsS "$BASE_URL/ready" > /dev/null 2>&1; then
    log "ready after $attempt attempt(s)"
    break
  fi
  if [ "$attempt" -eq "$RETRIES" ]; then
    fail "service not ready after $RETRIES attempts"
  fi
  sleep 2
done

# 2. Create a match and read it back.
created=$(curl -fsS -X POST "$BASE_URL/matches" \
  -H 'Content-Type: application/json' \
  -d '{"home_team":"Warsaw Eagles","away_team":"Krakow Hawks","home_sets":3,"away_sets":1}') \
  || fail "POST /matches failed"
match_id=$(printf '%s' "$created" | python3 -c 'import json, sys; print(json.load(sys.stdin)["id"])')
log "created match id=$match_id"

curl -fsS "$BASE_URL/matches/$match_id" | grep -q '"winner":"Warsaw Eagles"' \
  || fail "GET /matches/$match_id returned an unexpected winner"

# 3. Stats must include the match we just created (a home win).
#    Not an exact number: a live instance may already hold other matches.
curl -fsS "$BASE_URL/stats" | python3 -c '
import json, sys
stats = json.load(sys.stdin)
assert stats["matches"] >= 1 and stats["home_wins"] >= 1, stats
assert stats["matches"] == stats["home_wins"] + stats["away_wins"], stats
' || fail "GET /stats returned unexpected numbers"

# 4. Validation must reject an impossible score.
code=$(curl -s -o /dev/null -w '%{http_code}' -X POST "$BASE_URL/matches" \
  -H 'Content-Type: application/json' \
  -d '{"home_team":"A","away_team":"B","home_sets":3,"away_sets":3}')
[ "$code" = "422" ] || fail "invalid score should return 422, got $code"

# 5. Metrics are exposed for Prometheus.
curl -fsS "$BASE_URL/metrics" | grep -q '^http_requests_total' \
  || fail "/metrics does not expose http_requests_total"

# 6. Clean up after ourselves.
curl -fsS -X DELETE "$BASE_URL/matches/$match_id" -o /dev/null || fail "DELETE failed"

log "all checks passed"
