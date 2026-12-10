#!/usr/bin/env bash
# Persistence test: data must survive container restart and container re-creation.
# Run from the repo root on the Cloud9/EC2 host. Usage: ./scripts/test-persistence.sh
set -uo pipefail
cd "$(dirname "$0")/.."
BASE="${BASE:-http://localhost:8080}"
FAIL=0

wait_health() {
  for _ in $(seq 1 45); do
    curl -sf -m 3 "$BASE/health" > /dev/null && return 0
    sleep 2
  done
  return 1
}
has_item() { curl -s -m 5 "$BASE/equipment" | grep -q "$1"; }
result() { if [ "$1" = ok ]; then echo "PASS  $2"; else echo "FAIL  $2"; FAIL=1; fi; }

echo "=== Persistence test | $(date -u +%FT%TZ) ==="
wait_health || { echo "FAIL  API not healthy before the test"; exit 1; }

MARK="persist-$(date +%s)"
RESP=$(curl -s -m 10 -X POST "$BASE/equipment" -H 'Content-Type: application/json' \
       -d "{\"name\":\"$MARK\",\"category\":\"TEST\"}")
ID=$(printf '%s' "$RESP" | python3 -c 'import sys,json; print(json.load(sys.stdin)["id"])')
echo "Created test item: id=$ID name=$MARK"
has_item "$MARK" && result ok "item exists before restart" || result bad "item exists before restart"

echo; echo "--- Scenario 1: docker compose restart (containers restarted) ---"
docker compose restart
wait_health || { echo "FAIL  API did not come back"; exit 1; }
has_item "$MARK" && result ok "item still present after restart" || result bad "item still present after restart"

echo; echo "--- Scenario 2: docker compose down + up (containers DELETED, volume kept) ---"
docker volume ls | grep pgdata
docker compose down
echo "containers after down:"; docker ps -a --format 'table {{.Names}}\t{{.Status}}'
docker compose up -d --no-build
wait_health || { echo "FAIL  API did not come back"; exit 1; }
has_item "$MARK" && result ok "item still present after containers were re-created" \
                 || result bad "item still present after containers were re-created"

curl -s -m 5 -o /dev/null -X DELETE "$BASE/equipment/$ID"
echo; [ "$FAIL" -eq 0 ] && echo "=== Result: PERSISTENCE OK ===" || echo "=== Result: PERSISTENCE FAILED ==="
exit "$FAIL"
