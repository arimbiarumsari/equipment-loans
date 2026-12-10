#!/usr/bin/env bash
# Failure / recovery test.  Usage: ./scripts/test-failure-recovery.sh
set -uo pipefail
cd "$(dirname "$0")/.."
BASE="${BASE:-http://localhost:8080}"
FAIL=0
code() { curl -s -m 4 -o /dev/null -w '%{http_code}' "$@" 2>/dev/null || true; }
wait_health() {  # seconds -> echoes seconds waited, returns 0 if healthy
  local start=$SECONDS
  while [ $((SECONDS - start)) -lt "$1" ]; do
    [ "$(code "$BASE/health")" = "200" ] && { echo $((SECONDS - start)); return 0; }
    sleep 2
  done
  echo $((SECONDS - start)); return 1
}
result() { if [ "$1" = ok ]; then echo "PASS  $2"; else echo "FAIL  $2"; FAIL=1; fi; }

echo "=== Failure / recovery test | $(date -u +%FT%TZ) ==="
wait_health 60 > /dev/null || { echo "FAIL  stack is not healthy before the test"; exit 1; }
BEFORE=$(curl -s -m 5 "$BASE/equipment" | python3 -c 'import sys,json; print(len(json.load(sys.stdin)))')
echo "Items in database before test: $BEFORE"

echo; echo "--- Scenario A: API process crashes (SIGKILL on the container's main process) ---"
echo "(docker kill/stop count as a MANUAL stop and disable the restart policy, so a real crash is simulated)"
PID=$(docker inspect -f '{{.State.Pid}}' "$(docker compose ps -q api)")
sudo kill -9 "$PID"
echo "HTTP code right after the crash: $(code "$BASE/health")  (000 = no connection)"
if SECS=$(wait_health 90); then
  result ok "api restarted automatically by 'restart: unless-stopped' in ${SECS}s"
else
  echo "api did not restart by itself; recovering manually"; docker compose up -d --no-build api
  wait_health 60 > /dev/null && result bad "api needed MANUAL recovery" || result bad "api did not recover"
fi
echo "restart count: $(docker inspect -f '{{.RestartCount}}' "$(docker compose ps -q api)" 2>/dev/null)"

echo; echo "--- Scenario B: database container stops (docker compose stop db) ---"
docker compose stop db
sleep 3
echo "GET /health          -> $(code "$BASE/health") (expected 503)"
echo "GET /equipment       -> $(code "$BASE/equipment") (expected 503)"
[ "$(code "$BASE/equipment")" = "503" ] && result ok "API degrades gracefully (503, no crash)" \
                                         || result bad "API did not return 503 while DB is down"
docker compose start db
if SECS=$(wait_health 90); then
  result ok "API healthy again ${SECS}s after the database came back"
else
  result bad "API did not recover after the database came back"
fi
AFTER=$(curl -s -m 5 "$BASE/equipment" | python3 -c 'import sys,json; print(len(json.load(sys.stdin)))' 2>/dev/null || echo "?")
echo "Items in database after test: $AFTER"
[ "$BEFORE" = "$AFTER" ] && result ok "no data lost ($BEFORE = $AFTER)" || result bad "item count changed ($BEFORE -> $AFTER)"

echo; docker compose ps
echo; [ "$FAIL" -eq 0 ] && echo "=== Result: RECOVERY OK ===" || echo "=== Result: RECOVERY FAILED ==="
exit "$FAIL"
