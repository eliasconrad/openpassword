# Third-party notices and asset status

## OpenCode interface (MIT)

The web UI reuses stylesheets, components and icon sprite symbols from the OpenCode
Console and the OpenCode UI package (`packages/ui`, `packages/console`) of
https://github.com/anomalyco/opencode. The console lived in that MIT-licensed
repository until November 2026 (commit 3efbdad965 removed it). The current UI package is
still MIT. Files: `Sources/OpenPassword/Resources/Web/assets/*.css`, the icon sprite in
`Sources/OpenPassword/Resources/Web/index.html`, `sprite.html` and `viewboxes.js`.

MIT License, Copyright (c) 2025 opencode. Full text: `LICENSES/OpenCode-MIT.txt`.

"OpenCode" is a name of its owner. OpenPassword does not use the OpenCode logo or name as
its own brand.

## Fonts (SIL Open Font License 1.1)

- **Inter** (`assets/inter-*.woff2`), Copyright (c) 2016 The Inter Project Authors.
  License: `LICENSES/Inter-OFL.txt`.
- **OpenMono** (`assets/openmono-*.woff2`), Anomaly's typeface built on Iosevka.
  License: `LICENSES/OpenMono-OFL.txt`.

## Website icons

No third-party brand logos ship with OpenPassword. Items show a letter tile made from the
website's domain. The approval popup shows the icon of an agent's app only when that app
is installed on the Mac, read at runtime from macOS.

## Open source components used at runtime

- Apple system frameworks: SwiftUI, WebKit, CryptoKit, CommonCrypto (libSystem),
  Security, LocalAuthentication, Network, UserNotifications.
- **Sparkle** 2.x (https://github.com/sparkle-project/Sparkle), MIT License, for signed
  auto-updates. Copyright (c) 2006-2013 Andy Matuschak and contributors.
- **EFF Large Wordlist** (`Resources/Web/assets/wordlist.txt`) for memorable passwords,
  by the Electronic Frontier Foundation, licensed under CC BY 3.0 US
  (https://www.eff.org/dice).
- **2fa.directory** site list (`Resources/Web/assets/twofactor.json`, reduced to domain,
  methods and setup link), MIT License, Copyright (c) 2021 2factorauth and contributors
  (https://github.com/2factorauth/twofactorauth). Full text: `LICENSES/2fa-directory-MIT.txt`.

## Research references (not bundled code)

- 1Password 8: public security design white paper and feature research. No 1Password
  code, assets, or secrets are included.
- Proton Pass: public source (GPL-3.0) and documentation, studied for structure. No
  Proton code or assets are included.
- OpenCode Console: interface design reference (see asset status above).
