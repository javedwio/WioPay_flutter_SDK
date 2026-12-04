#!/usr/bin/env bash
# Runs the Wio Store sample on an iOS simulator against Wio Pay UAT.
#
#   1. cp merchant_server/.env.example merchant_server/.env   # add credentials
#   2. ./run_ios.sh                                            # from example/
#
# Starts the merchant server (localhost:4100, this Mac only), boots an iPhone
# simulator and runs the app. Ctrl+C (or `q` in flutter) stops everything.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
UAT_GATEWAY="https://bureaumeauat-acq-apigw.creditpluspinelabs.com"
MERCHANT_PORT=4100
FLUTTER_VERSION="3.38.5"

say()  { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
fail() { printf '\033[1;31mError:\033[0m %s\n' "$*" >&2; exit 1; }

# ── 1. Tools ────────────────────────────────────────────────────────────────
say "Checking tools"

command -v node >/dev/null || fail "Node.js not found. Install Node 20+ (brew install node)."
NODE_MAJOR="$(node -p 'process.versions.node.split(".")[0]')"
[ "$NODE_MAJOR" -ge 20 ] || fail "Node $NODE_MAJOR found; Node 20+ is needed (for --env-file)."

# Use Xcode even if xcode-select still points at the Command Line Tools.
if ! xcodebuild -version >/dev/null 2>&1 && [ -d /Applications/Xcode.app/Contents/Developer ]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
if ! xcodebuild -version >/dev/null 2>&1; then
  fail "Xcode is not ready. Run:
    sudo xcode-select -s /Applications/Xcode.app/Contents/Developer
    sudo xcodebuild -license accept
    sudo xcodebuild -runFirstLaunch"
fi

if command -v fvm >/dev/null; then
  FLUTTER=(fvm spawn "$FLUTTER_VERSION")
elif command -v flutter >/dev/null; then
  FLUTTER=(flutter)
else
  fail "Flutter not found. Install Flutter $FLUTTER_VERSION+ (or fvm)."
fi

command -v pod >/dev/null || fail "CocoaPods not found. Install it: brew install cocoapods"

# ── 2. Credentials ──────────────────────────────────────────────────────────
ENV_FILE="$HERE/merchant_server/.env"
[ -f "$ENV_FILE" ] || fail "Missing $ENV_FILE
  cp merchant_server/.env.example merchant_server/.env  and add the UAT credentials."
grep -qE '^WIOPAY_USERNAME=.+' "$ENV_FILE" || fail "WIOPAY_USERNAME is empty in $ENV_FILE"
grep -qE '^WIOPAY_API_KEY=.+'  "$ENV_FILE" || fail "WIOPAY_API_KEY is empty in $ENV_FILE"
chmod 600 "$ENV_FILE"

# ── 3. Merchant server ──────────────────────────────────────────────────────
if lsof -nP -iTCP:"$MERCHANT_PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  fail "Port $MERCHANT_PORT is already in use. Stop that process and retry."
fi

say "Starting merchant server on 127.0.0.1:$MERCHANT_PORT (→ UAT gateway)"
LOG="$HERE/merchant_server/server.log"
# Shell env wins over --env-file, so the gateway URL below always applies.
( cd "$HERE/merchant_server" &&
  WIOPAY_BASE_URL="$UAT_GATEWAY" PORT="$MERCHANT_PORT" HOST=127.0.0.1 \
  exec node --env-file=.env server.js ) >"$LOG" 2>&1 &
SERVER_PID=$!
trap 'kill "$SERVER_PID" 2>/dev/null || true' EXIT

for _ in $(seq 1 20); do
  curl -fsS "http://127.0.0.1:$MERCHANT_PORT/health" >/dev/null 2>&1 && break
  kill -0 "$SERVER_PID" 2>/dev/null || fail "Merchant server exited. See $LOG"
  sleep 0.5
done

STATUS="$(curl -s -o /dev/null -w '%{http_code}' -X POST "http://127.0.0.1:$MERCHANT_PORT/wiopay/session")"
[ "$STATUS" = "200" ] || fail "Merchant server could not get a Wio Pay token (HTTP $STATUS).
  Check the credentials in $ENV_FILE and network access to $UAT_GATEWAY. Log: $LOG"
say "Merchant server OK (Wio Pay token issued)"

# ── 4. Simulator ────────────────────────────────────────────────────────────
say "Selecting an iPhone simulator"
UDID="$(xcrun simctl list devices booted | grep -E 'iPhone' | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
if [ -z "$UDID" ]; then
  UDID="$(xcrun simctl list devices available | grep -E 'iPhone' | grep -oE '[0-9A-F-]{36}' | head -1 || true)"
  [ -n "$UDID" ] || fail "No iPhone simulator found. Install an iOS runtime:
    xcodebuild -downloadPlatform iOS"
  xcrun simctl boot "$UDID"
fi
open -a Simulator
say "Using simulator $(xcrun simctl list devices | grep "$UDID" | sed -E 's/ *\(.*//; s/^ *//')"

# ── 5. App ──────────────────────────────────────────────────────────────────
cd "$HERE/store_app"
say "Fetching packages"
"${FLUTTER[@]}" pub get

say "Building and launching the app (first build takes a few minutes)"
# The simulator shares this Mac's network, so localhost reaches the merchant
# server. The app calls the UAT gateway directly; no proxy is needed on iOS.
"${FLUTTER[@]}" run -d "$UDID" \
  --dart-define=WIOPAY_BASE_URL="$UAT_GATEWAY" \
  --dart-define=MERCHANT_SERVER_URL="http://localhost:$MERCHANT_PORT"
