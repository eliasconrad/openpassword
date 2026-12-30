#!/usr/bin/env bash
# Writes the Chrome native messaging host manifest for OpenPassword into every supported
# Chromium browser: Chrome, Arc, Brave, Edge, Chromium.
#
# Usage:
#   Scripts/install_browser_host.sh [--host PATH] [--all] [--root DIR] [--uninstall]
#     --host PATH   host binary (default: OpenPassword.app/Contents/Helpers/openpassword-browser-host,
#                   then /Applications/OpenPassword.app/..., then the debug build)
#     --all         write for every browser, also when the browser is not installed
#     --root DIR    write under DIR instead of ~/Library/Application Support (for tests)
#     --uninstall   remove the manifests
set -euo pipefail

ROOT=$(cd "$(dirname "$0")/.." && pwd)
HOST_NAME="eu.eliasconrad.openpassword"
# Follows from the fixed "key" in Extension/chromium/manifest.json.
EXTENSION_ID="iemgdemcbododambidbpkaccobmfbdmf"
SUPPORT="$HOME/Library/Application Support"
HOST=""
ALL=0
UNINSTALL=0

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) HOST="$2"; shift 2 ;;
    --all) ALL=1; shift ;;
    --root) SUPPORT="$2"; shift 2 ;;
    --uninstall) UNINSTALL=1; shift ;;
    -h|--help) sed -n '2,12p' "$0"; exit 0 ;;
    *) echo "Unknown option: $1" >&2; exit 2 ;;
  esac
done

if [[ -z "$HOST" ]]; then
  for candidate in \
    "$ROOT/OpenPassword.app/Contents/Helpers/openpassword-browser-host" \
    "/Applications/OpenPassword.app/Contents/Helpers/openpassword-browser-host" \
    "$ROOT/.build/debug/OpenPasswordBrowserHost"; do
    if [[ -x "$candidate" ]]; then HOST="$candidate"; break; fi
  done
fi

# browser id | folder that proves the browser is installed | NativeMessagingHosts folder
BROWSERS=(
  "chrome|Google/Chrome|Google/Chrome/NativeMessagingHosts"
  "arc|Arc|Arc/User Data/NativeMessagingHosts"
  "brave|BraveSoftware/Brave-Browser|BraveSoftware/Brave-Browser/NativeMessagingHosts"
  "edge|Microsoft Edge|Microsoft Edge/NativeMessagingHosts"
  "chromium|Chromium|Chromium/NativeMessagingHosts"
)

if [[ "$UNINSTALL" == "0" ]]; then
  if [[ -z "$HOST" || ! -x "$HOST" ]]; then
    echo "ERROR: host binary not found. Build it (swift build or Scripts/package_app.sh) or pass --host." >&2
    exit 1
  fi
  HOST=$(cd "$(dirname "$HOST")" && pwd)/$(basename "$HOST")
  case "$HOST" in *'"'*|*'\'*) echo "ERROR: host path must not contain quotes or backslashes." >&2; exit 1 ;; esac
fi

count=0
for entry in "${BROWSERS[@]}"; do
  IFS='|' read -r id profile hosts <<<"$entry"
  target="$SUPPORT/$hosts/$HOST_NAME.json"
  if [[ "$UNINSTALL" == "1" ]]; then
    if [[ -f "$target" ]]; then rm -f "$target"; echo "removed  $id"; fi
    continue
  fi
  if [[ "$ALL" == "0" && ! -d "$SUPPORT/$profile" ]]; then
    echo "skipped  $id (not installed)"
    continue
  fi
  mkdir -p "$SUPPORT/$hosts"
  cat > "$target" <<JSON
{
  "allowed_origins": ["chrome-extension://$EXTENSION_ID/"],
  "description": "OpenPassword browser extension host",
  "name": "$HOST_NAME",
  "path": "$HOST",
  "type": "stdio"
}
JSON
  echo "installed $id -> $target"
  count=$((count + 1))
done

if [[ "$UNINSTALL" == "0" ]]; then
  echo "Host: $HOST"
  echo "Wrote $count manifest(s). Load Extension/chromium as an unpacked extension (ID $EXTENSION_ID)."
fi
