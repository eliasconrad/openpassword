#!/bin/bash
# Runs the extension end to end: Chrome for Testing (headless) + extension + native host +
# debug app with demo data in a throwaway folder. Needs Node and network on the first run.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"
HERE="$ROOT/Tests/browser"
WORK="$(mktemp -d)"
APP_PID=""
trap '[ -n "$APP_PID" ] && kill "$APP_PID" 2>/dev/null; rm -rf "$WORK"' EXIT
cd "$HERE"
[ -d node_modules/puppeteer-core ] || npm install --silent
CHROME_DIR="$HERE/.chrome"
[ -d "$CHROME_DIR" ] || npx -y @puppeteer/browsers install chrome@stable --path "$CHROME_DIR" >/dev/null
CHROME="$(find -L "$CHROME_DIR" -path "*Google Chrome for Testing.app/Contents/MacOS/Google Chrome for Testing" | head -1)"
cd "$ROOT"
swift build >/dev/null
BIN="$(swift build --show-bin-path)"
if curl -s -m 1 http://127.0.0.1:47820/health >/dev/null; then echo "Port 47820 is in use. Quit OpenPassword first." >&2; exit 2; fi
mkdir -p "$WORK/data"
# A fresh random Secret Key and password for this throwaway vault (never stored anywhere).
TEST_KEY="OP-$(python3 -c 'import secrets;print("".join(secrets.choice("23456789ABCDEFGHJKLMNPQRSTUVWXYZ") for _ in range(26)))')"
TEST_PASS="$(python3 -c 'import secrets;print(secrets.token_urlsafe(18))')"
OPENPASSWORD_DATA_DIR="$WORK/data" OPENPASSWORD_PASSWORD="$TEST_PASS" OPENPASSWORD_DEMO=1 OPENPASSWORD_AUTO_APPROVE=1 \
  OPENPASSWORD_IGNORE_SYSTEM_IDLE=1 OPENPASSWORD_SECRET_KEY="$TEST_KEY" "$BIN/OpenPassword" --background >"$WORK/app.log" 2>&1 &
APP_PID=$!
for _ in $(seq 1 30); do curl -s -m 1 http://127.0.0.1:47820/health >/dev/null && break; sleep 0.5; done
OPENPASSWORD_TEST_ANY_BROWSER=1 OPENPASSWORD_DATA_DIR="$WORK/data" node "$HERE/run.mjs" "$CHROME" "$ROOT/Extension/chromium" "$WORK/profile" "$BIN/OpenPasswordBrowserHost" "$HERE/pages"
