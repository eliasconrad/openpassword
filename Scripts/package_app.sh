#!/usr/bin/env bash
set -euo pipefail

CONF=${1:-release}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
cd "$ROOT"

APP_NAME=${APP_NAME:-OpenPassword}
BUNDLE_ID=${BUNDLE_ID:-eu.eliasconrad.openpassword}
MACOS_MIN_VERSION=${MACOS_MIN_VERSION:-14.0}
MENU_BAR_APP=${MENU_BAR_APP:-0}
SIGNING_MODE=${SIGNING_MODE:-}
APP_IDENTITY=${APP_IDENTITY:-}

if [[ -f "$ROOT/version.env" ]]; then
  source "$ROOT/version.env"
else
  MARKETING_VERSION=${MARKETING_VERSION:-0.1.0}
  BUILD_NUMBER=${BUILD_NUMBER:-1}
fi

ARCH_LIST=( ${ARCHES:-} )
if [[ ${#ARCH_LIST[@]} -eq 0 ]]; then
  HOST_ARCH=$(uname -m)
  ARCH_LIST=("$HOST_ARCH")
fi

for ARCH in "${ARCH_LIST[@]}"; do
  swift build -c "$CONF" --arch "$ARCH"
done

APP="$ROOT/${APP_NAME}.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

# Convert Icon.icon to Icon.icns if present (requires iconutil).
ICON_SOURCE="$ROOT/Icon.icon"
ICON_TARGET="$ROOT/Icon.icns"
if [[ -f "$ICON_SOURCE" ]]; then
  iconutil --convert icns --output "$ICON_TARGET" "$ICON_SOURCE"
fi

LSUI_VALUE="false"
if [[ "$MENU_BAR_APP" == "1" ]]; then
  LSUI_VALUE="true"
fi

# Auto-update feed (Sparkle). Both values are required for updates to run.
# UPDATE_FEED_URL: HTTPS URL of appcast.xml, for example a GitHub Releases asset.
# UPDATE_PUBLIC_KEY: EdDSA public key printed by Sparkle's generate_keys.
UPDATE_FEED_URL=${UPDATE_FEED_URL:-https://github.com/eliasconrad/openpassword/releases/latest/download/appcast.xml}
# Public half of the EdDSA key; the private half stays in the maintainer's Keychain (account "openpassword").
UPDATE_PUBLIC_KEY=${UPDATE_PUBLIC_KEY:-SUPSKmSUZXvAyjonKyqzWpYlirl5+p1juXecvhVibRY=}
UPDATE_PLIST=""
if [[ -n "$UPDATE_FEED_URL" && -n "$UPDATE_PUBLIC_KEY" ]]; then
  UPDATE_PLIST="    <key>SUFeedURL</key><string>${UPDATE_FEED_URL}</string>
    <key>SUPublicEDKey</key><string>${UPDATE_PUBLIC_KEY}</string>
    <key>SURequireSignedFeed</key><true/>
    <key>SUVerifyUpdateBeforeExtraction</key><true/>
    <key>SUEnableAutomaticChecks</key><true/>
    <key>SUAutomaticallyUpdate</key><true/>
    <key>SUAllowsAutomaticUpdates</key><true/>
    <key>SUScheduledCheckInterval</key><integer>14400</integer>"
else
  echo "NOTE: UPDATE_FEED_URL or UPDATE_PUBLIC_KEY not set; this build will not auto-update." >&2
fi

BUILD_TIMESTAMP=$(date -u +"%Y-%m-%dT%H:%M:%SZ")
GIT_COMMIT=$(git rev-parse --short HEAD 2>/dev/null || echo "unknown")

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key><string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}</string>
    <key>CFBundleExecutable</key><string>${APP_NAME}</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>${MARKETING_VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key><string>${MACOS_MIN_VERSION}</string>
    <key>LSUIElement</key><${LSUI_VALUE}/>
    <key>CFBundleIconFile</key><string>Icon</string>
    <key>BuildTimestamp</key><string>${BUILD_TIMESTAMP}</string>
    <key>GitCommit</key><string>${GIT_COMMIT}</string>
${UPDATE_PLIST}
</dict>
</plist>
PLIST

build_product_path() {
  local name="$1"
  local arch="$2"
  # Swift 6.3+ uses the unified build directory layout.
  if [[ -f ".build/out/Products/$CONF/$name" ]]; then
    echo ".build/out/Products/$CONF/$name"
    return
  fi
  case "$arch" in
    arm64|x86_64) echo ".build/${arch}-apple-macosx/$CONF/$name" ;;
    *) echo ".build/$CONF/$name" ;;
  esac
}

verify_binary_arches() {
  local binary="$1"; shift
  local expected=("$@")
  local actual
  actual=$(lipo -archs "$binary")
  local actual_count expected_count
  actual_count=$(wc -w <<<"$actual" | tr -d ' ')
  expected_count=${#expected[@]}
  if [[ "$actual_count" -ne "$expected_count" ]]; then
    echo "ERROR: $binary arch mismatch (expected: ${expected[*]}, actual: ${actual})" >&2
    exit 1
  fi
  for arch in "${expected[@]}"; do
    if [[ "$actual" != *"$arch"* ]]; then
      echo "ERROR: $binary missing arch $arch (have: ${actual})" >&2
      exit 1
    fi
  done
}

install_binary() {
  local name="$1"
  local dest="$2"
  local binaries=()
  for arch in "${ARCH_LIST[@]}"; do
    local src
    src=$(build_product_path "$name" "$arch")
    if [[ ! -f "$src" ]]; then
      echo "ERROR: Missing ${name} build for ${arch} at ${src}" >&2
      exit 1
    fi
    binaries+=("$src")
  done
  if [[ ${#ARCH_LIST[@]} -gt 1 ]]; then
    lipo -create "${binaries[@]}" -output "$dest"
  else
    cp "${binaries[0]}" "$dest"
  fi
  chmod +x "$dest"
  verify_binary_arches "$dest" "${ARCH_LIST[@]}"
}

install_binary "$APP_NAME" "$APP/Contents/MacOS/$APP_NAME"
# Helper binaries live in Contents/Helpers so "openpassword" cannot collide with
# the main executable name "OpenPassword" on case-insensitive volumes.
mkdir -p "$APP/Contents/Helpers"
install_binary "OpenPasswordCLI" "$APP/Contents/Helpers/openpassword"
install_binary "OpenPasswordMCP" "$APP/Contents/Helpers/openpassword-mcp"
install_binary "OpenPasswordBrowserHost" "$APP/Contents/Helpers/openpassword-browser-host"

# macOS AutoFill extension (Safari and password fields in apps). It needs a Developer ID
# signature and the provisioning profiles for the AutoFill entitlement (see signing/README.md);
# ad-hoc builds leave it out, because macOS kills restricted entitlements without a profile.
TEAM_ID=${TEAM_ID:-W767M6TSQ7}
PROFILE_DIR=${PROFILE_DIR:-$ROOT/signing}
APPEX_NAME="OpenPassword AutoFill.appex"
WITH_AUTOFILL=0
if [[ "$SIGNING_MODE" != "adhoc" && -n "$APP_IDENTITY" && -f "$PROFILE_DIR/app.provisionprofile" && -f "$PROFILE_DIR/autofill.provisionprofile" ]]; then
  WITH_AUTOFILL=1
  APPEX="$APP/Contents/PlugIns/$APPEX_NAME"
  mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
  install_binary "OpenPasswordAutoFill" "$APPEX/Contents/MacOS/OpenPasswordAutoFill"
  cp "$PROFILE_DIR/autofill.provisionprofile" "$APPEX/Contents/embedded.provisionprofile"
  cp "$PROFILE_DIR/app.provisionprofile" "$APP/Contents/embedded.provisionprofile"
  cat > "$APPEX/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>OpenPassword AutoFill</string>
    <key>CFBundleDisplayName</key><string>OpenPassword</string>
    <key>CFBundleIdentifier</key><string>${BUNDLE_ID}.autofill</string>
    <key>CFBundleExecutable</key><string>OpenPasswordAutoFill</string>
    <key>CFBundlePackageType</key><string>XPC!</string>
    <key>CFBundleShortVersionString</key><string>${MARKETING_VERSION}</string>
    <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
    <key>LSMinimumSystemVersion</key><string>${MACOS_MIN_VERSION}</string>
    <key>CFBundleIconFile</key><string>Icon</string>
    <key>NSExtension</key>
    <dict>
        <key>NSExtensionPointIdentifier</key><string>com.apple.authentication-services-credential-provider-ui</string>
        <key>NSExtensionPrincipalClass</key><string>CredentialProviderViewController</string>
        <key>NSExtensionAttributes</key>
        <dict>
            <key>ASCredentialProviderExtensionCapabilities</key>
            <dict>
                <key>ProvidesPasswords</key><true/>
                <key>ProvidesOneTimeCodes</key><true/>
            </dict>
            <key>ASCredentialProviderExtensionShowsConfigurationUI</key><true/>
        </dict>
    </dict>
</dict>
</plist>
PLIST
fi

# Bundle app resources (if any).
APP_RESOURCES_DIR="$ROOT/Sources/$APP_NAME/Resources"
if [[ -d "$APP_RESOURCES_DIR" ]]; then
  cp -R "$APP_RESOURCES_DIR/." "$APP/Contents/Resources/"
fi

# SwiftPM resource bundles are emitted next to the built binary.
PREFERRED_BUILD_DIR="$(dirname "$(build_product_path "$APP_NAME" "${ARCH_LIST[0]}")")"
SWIFTPM_BUNDLE="${PREFERRED_BUILD_DIR}/${APP_NAME}_${APP_NAME}.bundle"
if [[ -d "$SWIFTPM_BUNDLE" ]]; then
  cp -R "$SWIFTPM_BUNDLE" "$APP/Contents/Resources/"
fi

# Embed frameworks if any exist in the build folder.
FRAMEWORK_DIRS=(".build/out/Products/$(tr '[:lower:]' '[:upper:]' <<< "${CONF:0:1}")${CONF:1}" ".build/$CONF" ".build/${ARCH_LIST[0]}-apple-macosx/$CONF")
for dir in "${FRAMEWORK_DIRS[@]}"; do
  if compgen -G "${dir}/*.framework" >/dev/null; then
    cp -R "${dir}/"*.framework "$APP/Contents/Frameworks/"
    chmod -R a+rX "$APP/Contents/Frameworks"
    install_name_tool -add_rpath "@executable_path/../Frameworks" "$APP/Contents/MacOS/$APP_NAME"
    break
  fi
done

if [[ -f "$ICON_TARGET" ]]; then
  cp "$ICON_TARGET" "$APP/Contents/Resources/Icon.icns"
fi
if [[ "$WITH_AUTOFILL" == "1" && -f "$ICON_TARGET" ]]; then
  cp "$ICON_TARGET" "$APPEX/Contents/Resources/Icon.icns"
fi

# Ensure contents are writable before stripping attributes and signing.
chmod -R u+w "$APP"

# Strip extended attributes to prevent AppleDouble files that break code sealing.
xattr -cr "$APP"
find "$APP" -name '._*' -delete

ENTITLEMENTS_DIR="$ROOT/.build/entitlements"
DEFAULT_ENTITLEMENTS="$ENTITLEMENTS_DIR/${APP_NAME}.entitlements"
mkdir -p "$ENTITLEMENTS_DIR"

APP_ENTITLEMENTS=${APP_ENTITLEMENTS:-$DEFAULT_ENTITLEMENTS}
if [[ "$WITH_AUTOFILL" == "1" && "$APP_ENTITLEMENTS" == "$DEFAULT_ENTITLEMENTS" ]]; then
  # The app keeps the AutoFill pairing secret in this team's Keychain access group and tells
  # macOS which logins exist (credential identity store).
  cat > "$APP_ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.application-identifier</key><string>${TEAM_ID}.${BUNDLE_ID}</string>
    <key>com.apple.developer.team-identifier</key><string>${TEAM_ID}</string>
    <key>com.apple.developer.authentication-services.autofill-credential-provider</key><true/>
    <key>keychain-access-groups</key><array><string>${TEAM_ID}.${BUNDLE_ID}</string></array>
</dict>
</plist>
PLIST
elif [[ "$APP_ENTITLEMENTS" == "$DEFAULT_ENTITLEMENTS" || ! -f "$APP_ENTITLEMENTS" ]]; then
  # Rewritten every time, so an ad-hoc build never picks up the AutoFill entitlements.
  cat > "$APP_ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <!-- Add entitlements here if needed. -->
</dict>
</plist>
PLIST
fi

if [[ "$SIGNING_MODE" == "adhoc" || -z "$APP_IDENTITY" ]]; then
  CODESIGN_ARGS=(--force --sign "-")
else
  CODESIGN_ARGS=(--force --timestamp --options runtime --sign "$APP_IDENTITY")
fi

# Sign inside-out. Sparkle's nested helpers follow the order in Sparkle's
# "Sandboxing and code signing" docs; Downloader.xpc keeps its entitlements.
sign_frameworks() {
  local fw
  for fw in "$APP/Contents/Frameworks/"*.framework; do
    [[ -d "$fw" ]] || continue
    local v="$fw/Versions/B"
    if [[ -d "$v/XPCServices/Installer.xpc" ]]; then
      codesign "${CODESIGN_ARGS[@]}" "$v/XPCServices/Installer.xpc"
    fi
    if [[ -d "$v/XPCServices/Downloader.xpc" ]]; then
      codesign "${CODESIGN_ARGS[@]}" --preserve-metadata=entitlements "$v/XPCServices/Downloader.xpc"
    fi
    [[ -f "$v/Autoupdate" ]] && codesign "${CODESIGN_ARGS[@]}" "$v/Autoupdate"
    [[ -d "$v/Updater.app" ]] && codesign "${CODESIGN_ARGS[@]}" "$v/Updater.app"
    codesign "${CODESIGN_ARGS[@]}" "$fw"
  done
}
sign_frameworks

# Helper command-line tools (CLI, MCP bridge, browser native messaging host).
for helper in "$APP/Contents/Helpers/"*; do
  [[ -f "$helper" ]] && codesign "${CODESIGN_ARGS[@]}" --identifier "eu.eliasconrad.openpassword.$(basename "$helper")" "$helper"
done

if [[ "$WITH_AUTOFILL" == "1" ]]; then
  APPEX_ENTITLEMENTS="$ENTITLEMENTS_DIR/OpenPasswordAutoFill.entitlements"
  cat > "$APPEX_ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.application-identifier</key><string>${TEAM_ID}.${BUNDLE_ID}.autofill</string>
    <key>com.apple.developer.team-identifier</key><string>${TEAM_ID}</string>
    <key>com.apple.developer.authentication-services.autofill-credential-provider</key><true/>
    <key>com.apple.security.app-sandbox</key><true/>
    <key>keychain-access-groups</key><array><string>${TEAM_ID}.${BUNDLE_ID}</string></array>
    <key>com.apple.security.network.client</key><true/>
</dict>
</plist>
PLIST
  codesign "${CODESIGN_ARGS[@]}" --entitlements "$APPEX_ENTITLEMENTS" "$APPEX"
fi

codesign "${CODESIGN_ARGS[@]}" \
  --entitlements "$APP_ENTITLEMENTS" \
  "$APP"

echo "Created $APP"
