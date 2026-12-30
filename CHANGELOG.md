# Changelog

> Public Beta. Known limits are listed in `SECURITY.md`.

## 0.2.2 - Security fixes (30 December 2026)

- **Leases while locked:** a lease kept while the vault is locked now follows your Deny rules,
  including time windows and daily limits. Before, these rules were not checked while locked.
- **Agent edits:** the approval for `update_item` shows the old and new value of each changed
  field (for example a changed website URL), never cut. Agent edits are limited in size and must be one line.
- **`/health`:** the local port now answers only `{"status":"ok"}`. It no longer shows the lock
  state or the number of leases.

## 0.2.1 - Public Beta (29 December 2026)

### Polish

- **Agents page:** finds AI apps and command-line agents on this Mac, connect and revoke per agent.
- **New item flow:** category picker (⌘N) and the generator inside the form.
- **Keyboard:** ⌘1-8 and ⌘, open pages (hold ⌘ to see them), context ⌘N/⌘R/⌘E, ⇧⌘C copies
  the password, arrows move the list, / filters, ? lists all shortcuts.
- **Empty states and first run:** every empty list has a next step; an empty vault opens on
  "Your vault is ready" and shows no score until the first item.
- **Faster UI:** screens are patched in place. Measured re-render 141.7 -> 21.0 ms and
  navigation 173.9 -> 147.6 ms over 18 screens (docs/polish/NOTES.md).

## Feature parity work (29 December 2026)

### Added

- **2FA directory:** the 2fa.directory list (MIT, about 2,450 domains) is bundled. Watchtower
  flags missing 2FA only on sites that offer one-time codes, links each site's setup guide,
  and the score takes 10 points for each such login.
- **Home Agents card:** agent uses in the last 7 days, active tokens and open leases.
- **Item types:** Wi-Fi, bank account, software license, server, database, document.
- **File attachments** (max 25 MB each), each sealed with its own key.
- **Browser extension (Chromium, MV3)** with native messaging host: autofill on the exact
  site or its subdomains, save and update logins, generator, one-time codes, passkeys
  (WebAuthn ES256, approved with Touch ID or password). First pairing needs approval in
  the app.
- **Sharing:** an encrypted `.opshare` file plus a separate share code, with an expiry.
- **Recovery code:** one-time code that, with the Secret Key, sets a new master password.
  All keys rotate when it is used, replaced or removed.
- **Sync between Macs** through a folder (iCloud Drive, Dropbox). Only encrypted files go
  there. Per-item merge, delete tombstones, key changes follow. No server.
- **Travel Mode:** vaults not marked safe for travel move into an encrypted archive kept
  off the Mac, with their activity, leases and breach results.
- **Vaults** can be created, renamed and deleted (empty only).
- **macOS AutoFill** (`OpenPassword AutoFill.appex`): logins above password fields in
  Safari and in apps, the QuickType bar, and one-time codes on macOS 15. Logins saved for
  the website come first; a different login needs one more click. Locked vault: the sheet
  waits for unlock in the app. Pairing secret in a team-only Keychain group. Developer ID
  builds only. Settings > Browser > Safari and apps turns it on (one click on macOS 15).
- **Extension:** card and address fill (cards need Touch ID or password), keyboard
  navigation, "Continue as" on the next step of a sign-in, hide on a site. Fills only
  fields the user can see (Chrome's occlusion check, opacity, clipping, hit test), and
  only the fields shown when the menu opened. No address fill into a frame from another
  website.

### Changed

- **Team page removed.** It showed sample members and roles that nothing enforced. Shared
  team vaults need a server and come with OpenPassword Cloud. One-item sharing (`.opshare`
  file plus code) and folder sync are real and stay.
- Sidebar glow sits on the window behind the panel, so it has no hard edge at the sidebar.
- Empty views show one message; two-field form rows fill the row; Account shows the real
  version; vault rows label the "Safe for travel" switch.
- `release_update.sh` can notarize with an App Store Connect API key.

### Verified

- 0.2.1 Developer ID build notarized by Apple (status Accepted), stapled, Gatekeeper:
  "Notarized Developer ID".
- `swift test`: 86 tests, 0 failures. They cover these features at the store level,
  including tamper, wrong-code, expiry, retired-key and rollback cases, and the AutoFill
  channel (pairing, client separation, website rules, locked vault).
- Extension in Chrome for Testing 159 (headless), `Tests/browser/run.sh`: 15 of 15 checks
  pass (fill, lookalike refusal, page scripts cannot fill, keyboard, multi-step, cards,
  addresses, hidden and third-party-frame fields stay empty, http refusal, hidden site).
- Signed Developer ID build: signature valid, macOS accepts the AutoFill entitlements,
  `pluginkit` registers the extension. A signed probe reads the team Keychain group; an
  unsigned program gets `errSecMissingEntitlement`.
- Browser host flow end to end with the real binaries (fill, refusal on lookalike
  domains, save, passkey create and sign-in).

### Not verified

- The extension ran only in headless Chrome for Testing, not in your own browser.
- macOS AutoFill was not used in Safari or an app: it needs a notarized build in
  /Applications and the switch in System Settings. The sheet was not seen on screen.
- The new Settings sections (Vaults, Sync, Travel Mode), the share and recovery dialogs,
  and the item editor for the new types were not seen on screen.
- Sync between two real Macs over iCloud Drive (tests use two data folders on one Mac).
- Real Touch ID for passkeys and browser pairing.

## 0.2.1 - 29 December 2026 (public beta candidate)

### Added

- **Onboarding.** Seven animated steps: welcome, why OpenPassword, master password (live
  strength meter, passphrase suggestion), vault creation, Secret Key reveal, quick unlock,
  and next steps (import, connect an agent, first item).
- **Logo and app icon.** New OpenPassword mark (open shackle, caret keyhole) in blue.
- **Quick unlock with the Mac login password** on Macs without Touch ID.
- **Update now.** Signed updates download in the background; a blue badge installs and
  restarts. Ignored updates install on quit.
- **Settings** rebuilt on the OpenCode Console settings layout. Local usage events
  (`events.jsonl`, nothing leaves the Mac) with a switch in Settings → Privacy.

### Verified

- Onboarding: every step rendered in the debug app; vault creation and the Secret Key step
  worked end to end with a throwaway data folder.
- Update: a 0.2.0 build found 0.2.1 on a local signed feed, showed Update now, and was
  0.2.1 with a valid signature after quit.

### Not verified

- Real Touch ID prompt, clicking Update now, approval panel on two monitors and its
  2-minute timeout, import and export from start to end, live breach check.

## 0.2.0 - 29 December 2026

OpenVault becomes OpenPassword. This release implements the P0 release hardening and
most of the P1 plan, including agent rules inspired by the OpenCode Console rules page.

### Added

- **Secret Key (2SKD).** Generated 26-character Secret Key stored in the Keychain. PBKDF2
  output is XORed with HKDF(Secret Key, vault ID). Recovery sheet export, Secret Key copy,
  manual Secret Key entry on the lock screen.
- **Key hierarchy.** Random root key wrapped by the password + Secret Key master key. One
  random 256-bit key per vault. Items sealed individually with AES-256-GCM under their
  vault key, authenticated with vault ID, item ID, type, and version.
- **Envelope v2.** Authenticated header, KDF parameter checks, fail-closed KDF. Changing
  the master password only re-wraps the root key.
- **Hardened files.** Data folder `0700`, vault file `0600`.
- **Touch ID unlock** with Keychain-stored root key, LocalAuthentication prompt, automatic
  lock on sleep, display sleep, screen lock, and user switch, real system idle detection.
- **Clipboard hardening.** `org.nspasteboard.ConcealedType`, auto-clear timer that survives
  lock, immediate clear on lock and quit.
- **Agent tokens.** Templates (metadata, use-only, create and rotate, full access with
  reveal), expiry, hashed storage, vault scope, lease cap, allow-while-locked, revoke.
- **Agent tools.** `request_lease`, `release_lease`, `reveal_secret`, `generate_password`,
  `create_login`, `create_password`, `create_api_key`, `update_item`, `rotate_secret`,
  `trash_item`; metadata-only `get_item` and `get_api_key`.
- **Use-only leases.** Environment injection through `openpassword run`, retained leases
  while locked, expiry, revoke, panic lock, `/leases/<id>/env` endpoint.
- **Agent rules.** OpenCode-style Rules page and engine: Allow/Ask/Deny effects, agent
  scope, action scope, vault scope, time windows (including overnight), daily limits.
  Deny beats Ask. Rules are evaluated before every MCP tool call and lease use.
- **Approval cards (native, background).** Centered floating panel shown from the menu bar even when the main window is closed. Agent/app avatar, request details, agent reasoning marked AI-generated, warning, risk, duration choices, Deny/Approve, Touch ID / Mac password / master password confirmation for every approval, error handling, 120 s timeout. (Some paths are unverified; see handoff review.)
- **Menu bar background mode.** Keep in Menu Bar (default on), status menu with Open, Lock, End All Agent Sessions, pending count, Quit.
- **Auto-lock.** Default 15 minutes, based on real system idle time only.
- **Activity timeline.** Redacted, hash-chained activity log with actor kind, outcome,
  reason, tool, client, rule, fields, duration. Item detail Activity section, Agent
  activity page with live leases, filters, CSV export, End all agent sessions.
- **`openpassword-mcp` stdio bridge** and **`openpassword` CLI**, bundled in
  `OpenPassword.app/Contents/Helpers`.
- **Import and export.** 1Password 1PUX, unencrypted Bitwarden JSON, OpenPassword JSON, CSV
  import with preview; encrypted backup, CSV, and JSON export with warnings and confirmation.
- **Watchtower.** Breach checks with HIBP k-anonymity (opt-in, explicit button), unsecured
  http:// sites, plus existing weak, reused, age, and missing-2FA checks.
- **Generator.** Rules type (required character classes, ambiguous filter) and ambiguous
  filter for random passwords.
- **TOTP.** SHA-1, SHA-256, SHA-512; 6 and 8 digits; period; `otpauth://` import.
- **Web UI hardening.** Redacted snapshots, on-demand secret fetch, Content Security Policy,
  local icons only, no Web Inspector in release, navigation restricted to the bundled Web
  folder.
- **Open source foundation.** AGPL-3.0 LICENSE, NOTICE, TRADEMARK, SECURITY, CONTRIBUTING,
  CLA, THIRD_PARTY_NOTICES, CHANGELOG.
- **Rename.** OpenPassword app, bundle `eu.eliasconrad.openpassword`, vault `vault.opv`,
  Keychain service `eu.eliasconrad.openpassword`, MCP server name `openpassword`.

### Changed

- First run no longer seeds demo data or agent tokens. Sample items are an optional toggle
  on the setup screen and use hashed, documented demo token secrets only in test/demo mode.
- Master password minimum is 10 characters with at least Fair strength.
- Team page is clearly labeled as preview data and is not enforced.
- Release builds ignore test environment variables (`OPENPASSWORD_PASSWORD`,
  `OPENPASSWORD_SECRET_KEY`, `OPENPASSWORD_DEMO`, `OPENPASSWORD_AUTO_APPROVE`, debug JS/page,
  system idle bypass, biometric bypass). Only `OPENPASSWORD_DATA_DIR` is honored.
- Removed the release approval bypass and remote favicon lookups.

### Known gaps

- Not notarized yet (requires a Developer ID Application certificate).
- Asset license review pending for OpenCode Console CSS, fonts, sprite, and bundled brand logos.
- No independent security audit yet.
- Still a single-file store, not SQLite.
- Proxy-mode leases, browser autofill, passkeys, SSH agent, cloud sync, real team sharing,
  and mobile apps are P2/P3.
