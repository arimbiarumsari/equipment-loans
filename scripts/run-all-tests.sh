#!/usr/bin/env bash
# Runs every test and saves a log of each one in docs/evidence/logs/ (evidence files).
cd "$(dirname "$0")/.."
mkdir -p docs/evidence/logs
run() {  # name script
  echo; echo "################ $1 ################"
  "$2" 2>&1 | tee "docs/evidence/logs/$1.log"
  return "${PIPESTATUS[0]}"
}
STATUS=0
run 01-functional      ./scripts/test-api.sh              || STATUS=1
run 02-persistence     ./scripts/test-persistence.sh      || STATUS=1
run 03-failure-recovery ./scripts/test-failure-recovery.sh || STATUS=1
run 04-security        ./scripts/test-security.sh         || STATUS=1
echo; [ "$STATUS" -eq 0 ] && echo "ALL TESTS PASSED" || echo "SOME TESTS FAILED (see logs above)"
exit "$STATUS"
