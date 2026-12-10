#!/usr/bin/env bash
# Security checks. Usage: ./scripts/test-security.sh
set -uo pipefail
cd "$(dirname "$0")/.."
BASE="${BASE:-http://localhost:8080}"
FAIL=0
pass() { echo "PASS  $1"; }
fail() { echo "FAIL  $1"; FAIL=1; }
code() { curl -s -m 5 -o /dev/null -w '%{http_code}' "$@" 2>/dev/null || true; }

echo "=== Security test | $(date -u +%FT%TZ) ==="

echo; echo "--- 1. Secrets are not in the repository ---"
if git rev-parse --git-dir > /dev/null 2>&1; then
  TRACKED=$(git ls-files | grep -E '(^|/)\.env($|\.)|\.pem$|\.save$' | grep -v '\.env\.example$' || true)
  [ -z "$TRACKED" ] && pass "no .env / .pem / .save files are tracked by git" || fail "tracked secret-like files: $TRACKED"
  if git grep -nIE 'ASIA[A-Z0-9]{12,}|AKIA[A-Z0-9]{12,}|aws_secret_access_key *=|aws_session_token *=' -- . ':!scripts/test-security.sh' > /dev/null; then
    fail "AWS credential pattern found in working tree"
  else pass "no AWS credential patterns in the working tree"; fi
  if git log --all -p 2>/dev/null | grep -qE 'ASIA[A-Z0-9]{12,}|AKIA[A-Z0-9]{12,}'; then
    fail "AWS access key pattern found in git history"
  else pass "no AWS access key patterns in git history"; fi
else
  echo "SKIP  not a git repository"
fi

echo; echo "--- 2. Network exposure on the host ---"
docker ps --format 'table {{.Names}}\t{{.Ports}}'
if ss -ltn 2>/dev/null | grep -q ':5432 '; then fail "PostgreSQL port 5432 is listening on the host"
else pass "PostgreSQL port 5432 is NOT published on the host"; fi
if docker port "$(docker compose ps -q db)" 2>/dev/null | grep -q .; then fail "db has a published port mapping"
else pass "docker reports no published port mapping for the db container"; fi
if (exec 3<>/dev/tcp/127.0.0.1/5432) 2>/dev/null; then fail "TCP connect to localhost:5432 succeeded"
else pass "TCP connect to localhost:5432 is refused"; fi

echo; echo "--- 3. Container hardening ---"
UID_API=$(docker compose exec -T api id -u 2>/dev/null | tr -d '\r')
[ -n "$UID_API" ] && [ "$UID_API" != "0" ] && pass "api container runs as non-root (uid $UID_API)" || fail "api container runs as root (rebuild and push the new image)"

echo; echo "--- 4. Injection and input validation ---"
PAYLOAD="x'); DROP TABLE equipment;--"
C=$(code -X POST "$BASE/equipment" -H 'Content-Type: application/json' \
     -d "{\"name\":\"$PAYLOAD\",\"category\":\"SEC\"}")
[ "$C" = "201" ] && pass "SQL-injection string stored as plain text (HTTP $C)" || fail "unexpected status $C for injection string"
[ "$(code "$BASE/equipment")" = "200" ] && pass "table 'equipment' still exists after injection attempt" || fail "table appears to be broken"
[ "$(code "$BASE/equipment/1%20OR%201=1")" = "404" ] && pass "injection in URL path rejected (404)" || fail "URL injection not rejected"
LONG=$(python3 -c 'print("A"*300)')
[ "$(code -X POST "$BASE/equipment" -H 'Content-Type: application/json' -d "{\"name\":\"$LONG\",\"category\":\"X\"}")" = "400" ] \
  && pass "oversized input rejected (400)" || fail "oversized input not rejected"
[ "$(code -X POST "$BASE/equipment" -H 'Content-Type: application/json' -d 'not json')" = "400" ] \
  && pass "malformed JSON rejected (400)" || fail "malformed JSON not rejected"
# remove test rows created above
for id in $(curl -s -m 5 "$BASE/equipment" | python3 -c 'import sys,json; [print(r["id"]) for r in json.load(sys.stdin) if r["category"]=="SEC"]' 2>/dev/null); do
  curl -s -m 5 -o /dev/null -X DELETE "$BASE/equipment/$id"
done

echo; echo "--- 5. Instance information for the external test (do this from your laptop) ---"
TOKEN=$(curl -s -m 3 -X PUT http://169.254.169.254/latest/api/token -H 'X-aws-ec2-metadata-token-ttl-seconds: 60' 2>/dev/null)
PUBIP=$(curl -s -m 3 -H "X-aws-ec2-metadata-token: $TOKEN" http://169.254.169.254/latest/meta-data/public-ipv4 2>/dev/null)
echo "Instance public IP: ${PUBIP:-unknown}"
echo "From your laptop run:  curl -m 5 http://${PUBIP:-<IP>}:8080/health   (expected: timeout, port blocked by the Security Group)"
echo "                       curl -m 5 http://${PUBIP:-<IP>}:5432          (expected: timeout / connection refused)"

echo; [ "$FAIL" -eq 0 ] && echo "=== Result: SECURITY CHECKS PASSED ===" || echo "=== Result: SECURITY CHECKS FAILED ==="
exit "$FAIL"
