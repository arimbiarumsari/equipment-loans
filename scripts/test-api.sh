#!/usr/bin/env bash
# Functional test of every endpoint, including error cases.
# Usage: ./scripts/test-api.sh [BASE_URL]      (default http://localhost:8080)
set -uo pipefail
BASE="${1:-http://localhost:8080}"
PASS=0; FAIL=0

check() {  # name expected actual
  if [ "$2" = "$3" ]; then echo "PASS  $1 (got $3)"; PASS=$((PASS+1))
  else echo "FAIL  $1 (expected $2, got $3)"; FAIL=$((FAIL+1)); fi
}
req() {  # method path [json]  -> sets CODE and BODY
  local out
  if [ -n "${3:-}" ]; then
    out=$(curl -s -m 10 -w '\n%{http_code}' -X "$1" "$BASE$2" -H 'Content-Type: application/json' -d "$3")
  else
    out=$(curl -s -m 10 -w '\n%{http_code}' -X "$1" "$BASE$2")
  fi
  CODE=$(printf '%s' "$out" | tail -n1)
  BODY=$(printf '%s' "$out" | sed '$d')
}
jget() { python3 -c "import sys,json; print(json.load(sys.stdin).get('$1'))" 2>/dev/null || echo "?"; }

echo "=== Functional test | target: $BASE | $(date -u +%FT%TZ) ==="

req GET /health;                                   check "GET /health" 200 "$CODE"; echo "      $BODY"
req POST /equipment '{"name":"Proyektor Epson","category":"AV"}'
check "POST /equipment (create)" 201 "$CODE"; echo "      $BODY"
ID=$(printf '%s' "$BODY" | jget id)

req GET /equipment;                                check "GET /equipment (list)" 200 "$CODE"
req GET "/equipment/$ID";                          check "GET /equipment/$ID (detail)" 200 "$CODE"
check "new item status is 'available'" available "$(printf '%s' "$BODY" | jget status)"

req PUT "/equipment/$ID" '{"status":"borrowed","borrower":"Budi"}'
check "PUT borrow item" 200 "$CODE"
check "status is now 'borrowed'" borrowed "$(printf '%s' "$BODY" | jget status)"
check "borrower is 'Budi'" Budi "$(printf '%s' "$BODY" | jget borrower)"

req PUT "/equipment/$ID" '{"status":"available"}'
check "PUT return item" 200 "$CODE"
check "borrower cleared after return" None "$(printf '%s' "$BODY" | jget borrower)"

# --- negative cases ---
req POST /equipment '{"name":"Tanpa kategori"}';   check "POST missing field -> 400" 400 "$CODE"
req PUT "/equipment/$ID" '{"status":"hilang"}';    check "PUT invalid status -> 400" 400 "$CODE"
req PUT "/equipment/$ID" '{"status":"borrowed"}';  check "PUT borrowed without borrower -> 400" 400 "$CODE"
req GET /equipment/999999;                         check "GET unknown id -> 404" 404 "$CODE"

req DELETE "/equipment/$ID";                       check "DELETE item" 204 "$CODE"
req GET "/equipment/$ID";                          check "GET after delete -> 404" 404 "$CODE"
req DELETE "/equipment/$ID";                       check "DELETE again -> 404" 404 "$CODE"

echo "=== Result: $PASS passed, $FAIL failed ==="
[ "$FAIL" -eq 0 ]
