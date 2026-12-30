#!/usr/bin/env bash
# Polish audit: opens every screen of a DEBUG build in a throwaway vault, records render time and
# the polish rubric per screen, and saves one screenshot per screen.
#   Scripts/polish/run_audit.sh <label> [demo|empty]
# Output: docs/polish/runs/<label>-<mode>.json and docs/polish/shots/<label>-<mode>/<screen>.png
set -euo pipefail
LABEL=${1:?label}; MODE=${2:-demo}
ROOT=$(cd "$(dirname "$0")/../.." && pwd); cd "$ROOT"
swift build >/dev/null
BIN="$(swift build --show-bin-path)/OpenPassword"
TMP=$(mktemp -d); OUT="$TMP/report.json"
SHOTS="docs/polish/shots/$LABEL-$MODE"; mkdir -p "$SHOTS" docs/polish/runs
DEMO=0; [ "$MODE" = demo ] && DEMO=1
list_windows() { swift "$ROOT/Scripts/polish/windows.swift" 2>/dev/null || true; }
BEFORE=$(list_windows)
OPENPASSWORD_DATA_DIR="$TMP/data" OPENPASSWORD_DEMO=$DEMO OPENPASSWORD_PASSWORD='Correct-Horse-42!' \
OPENPASSWORD_IGNORE_SYSTEM_IDLE=1 OPENPASSWORD_DEBUG_OUT="$OUT" \
OPENPASSWORD_DEBUG_JS="$(cat "${AUDIT_JS:-Scripts/polish/audit.js}")" "$BIN" >"$TMP/app.log" 2>&1 &
PID=$!
WIN=""
for _ in $(seq 1 60); do sleep 0.25; WIN=$(list_windows | grep -vxF "$BEFORE" | head -1 || true); [ -n "$WIN" ] && break; done
if [ -z "$WIN" ] && [ -z "${AUDIT_RETRY:-}" ]; then
  # The first launch after a resource change sometimes shows no window in time: try once more.
  kill $PID 2>/dev/null || true; wait $PID 2>/dev/null || true; sleep 2
  AUDIT_RETRY=1 exec "$0" "$@"
fi
[ -n "$WIN" ] || { echo "no window"; kill $PID; exit 1; }
LAST=""
for _ in $(seq 1 600); do
  [ -f "$OUT" ] && break
  if [ -f "$OUT.step" ]; then
    STEP=$(cat "$OUT.step")
    if [ "$STEP" != "$LAST" ]; then screencapture -x -o -l "$WIN" "$SHOTS/$STEP.png"; LAST=$STEP; fi
  fi
  sleep 0.1
done
kill $PID 2>/dev/null || true; wait $PID 2>/dev/null || true; sleep 1
cp "$OUT" "docs/polish/runs/$LABEL-$MODE.json"
python3 - "docs/polish/runs/$LABEL-$MODE.json" <<'PY'
import json,sys
r=json.load(open(sys.argv[1]))
if 'smoke' in r:
    for t in r['smoke']: print(('PASS ' if t['ok'] else 'FAIL ') + t['name'] + ('' if t['ok'] else '  ' + t.get('error', '')))
    print(f"SMOKE {r['passed']}/{r['total']}"); sys.exit(0 if r['passed'] == r['total'] else 1)
print(f"{'screen':22} {'ms':>7} {'nav':>7} {'score':>5}  trans empty load hints focus nodes")
tot=0
for s in r['screens']:
    tot+=s['score']
    ms='-' if s['renderMs'] is None else f"{s['renderMs']:.2f}"
    nv='-' if s.get('navMs') is None else f"{s['navMs']:.2f}"
    print(f"{s['name']:22} {ms:>7} {nv:>7} {s['score']:>5}  {str(s['transition'])[0]:>5} {s['plainEmpty']:>5} {s['plainLoading']:>4} {(str(s['hints'])+('' if s['hintsOK'] else '!')):>5} {str(s['focusOK'])[0]:>5} {s['nodes']:>5}")
print(f"TOTAL {tot}/{5*len(r['screens'])}")
PY
