#!/usr/bin/env bash
# Builds a signed update archive and appcast.xml for GitHub Releases.
# Usage: Scripts/release_update.sh            (uses version.env)
# Then upload dist/OpenPassword-<version>.zip and dist/appcast.xml to the
# GitHub release tagged v<version> in eliasconrad/openpassword.
# The appcast is signed with the EdDSA key stored in the Keychain (account "openpassword").
# Public releases should be Developer ID signed and notarized (APP_IDENTITY=...).
set -euo pipefail
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"
source "$ROOT/version.env"
REPO=${REPO:-eliasconrad/openpassword}

# Fail closed: public updates must be Developer ID signed and notarized.
# ALLOW_ADHOC_RELEASE=1 builds a local test feed only; never upload it.
if [[ "${ALLOW_ADHOC_RELEASE:-0}" != "1" ]]; then
  if [[ -z "${APP_IDENTITY:-}" || "${SIGNING_MODE:-}" == "adhoc" ]]; then
    echo "ERROR: set APP_IDENTITY to a Developer ID Application identity for a release." >&2
    exit 1
  fi
  if [[ -z "${NOTARY_PROFILE:-}" && ( -z "${ASC_KEY_ID:-}" || -z "${ASC_ISSUER_ID:-}" || -z "${ASC_PRIVATE_KEY_PATH:-}" ) ]]; then
    echo "ERROR: set NOTARY_PROFILE, or ASC_KEY_ID + ASC_ISSUER_ID + ASC_PRIVATE_KEY_PATH, for a release." >&2
    exit 1
  fi
fi

"$ROOT/Scripts/package_app.sh" release
codesign --verify --deep --strict "$ROOT/OpenPassword.app"

if [[ "${ALLOW_ADHOC_RELEASE:-0}" != "1" ]]; then
  SIGNATURE_INFO=$(codesign -dvv "$ROOT/OpenPassword.app" 2>&1)
  [[ "$SIGNATURE_INFO" == *"Runtime Version"* ]] || { echo "ERROR: hardened runtime missing." >&2; exit 1; }
  NOTARIZE_ZIP=$(mktemp -d)/OpenPassword-notarize.zip
  ditto -c -k --keepParent "$ROOT/OpenPassword.app" "$NOTARIZE_ZIP"
  if [[ -n "${NOTARY_PROFILE:-}" ]]; then
    NOTARY_AUTH=(--keychain-profile "$NOTARY_PROFILE")
  else
    NOTARY_AUTH=(--key "$ASC_PRIVATE_KEY_PATH" --key-id "$ASC_KEY_ID" --issuer "$ASC_ISSUER_ID")
  fi
  xcrun notarytool submit "$NOTARIZE_ZIP" "${NOTARY_AUTH[@]}" --wait
  xcrun stapler staple "$ROOT/OpenPassword.app"
  spctl -a -vv -t exec "$ROOT/OpenPassword.app"
fi

DIST="$ROOT/dist"
mkdir -p "$DIST"
ZIP="$DIST/OpenPassword-${MARKETING_VERSION}.zip"
rm -f "$ZIP"
ditto -c -k --sequesterRsrc --keepParent "$ROOT/OpenPassword.app" "$ZIP"

GENERATE_APPCAST=$(find "$ROOT/.build/artifacts" -path '*Sparkle/bin/generate_appcast' -type f | head -1)
if [[ -z "$GENERATE_APPCAST" ]]; then
  echo "ERROR: Sparkle generate_appcast not found. Run swift build first." >&2
  exit 1
fi
"$GENERATE_APPCAST" --account openpassword \
  --download-url-prefix "https://github.com/${REPO}/releases/download/v${MARKETING_VERSION}/" \
  "$DIST"

grep -q "sparkle-signatures" "$DIST/appcast.xml" || { echo "ERROR: appcast.xml has no feed signature." >&2; exit 1; }
grep -q "sparkle:edSignature" "$DIST/appcast.xml" || { echo "ERROR: update archive is not EdDSA signed." >&2; exit 1; }

echo "Upload to release v${MARKETING_VERSION}: $ZIP and $DIST/appcast.xml"
