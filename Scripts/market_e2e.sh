#!/bin/bash
# The app's MarketClient against the real Worker, locally: starts `wrangler dev` (local D1 and R2 on the external volume), runs
# MarketE2ETests in the simulator, stops the server and removes its state. Nothing leaves this Mac.
set -euo pipefail
cd "$(dirname "$0")/.."
VOL=/Volumes/BOKKIFilterWork
[ -d "$VOL" ] || { echo "Mount $VOL first (see AGENTS.md)"; exit 1; }
PORT=8799
STATE="$VOL/server/e2e-state"
LOG="$VOL/tmp/e2e-wrangler.log"
export TMPDIR="$VOL/tmp/"
rm -rf "$STATE"; mkdir -p "$STATE"
cd server
npx wrangler d1 migrations apply bokki-market --local --persist-to "$STATE" >/dev/null
npx wrangler dev --port "$PORT" --persist-to "$STATE" \
  --var ADMIN_TOKEN:0123456789abcdef0123456789abcdef0123 --var IP_SALT:e2e --var ALLOW_UNVERIFIED_UNLOCK:1 >"$LOG" 2>&1 &
SERVER=$!
cleanup() { kill "$SERVER" 2>/dev/null || true; pkill -f "wrangler dev --port $PORT" 2>/dev/null || true; rm -rf "$STATE" "$LOG"; }
trap cleanup EXIT
for _ in $(seq 1 40); do curl -s -o /dev/null "http://127.0.0.1:$PORT/v1/filters" && break; sleep 1; done
cd ..
TEST_RUNNER_BOKKI_E2E_URL="http://127.0.0.1:$PORT" Scripts/dev.sh unit -only-testing:BOKKIFilterTests/MarketE2ETests
