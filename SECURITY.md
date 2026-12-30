# Security policy

OpenPassword is a local-first password manager. I take every report seriously.

## Use at your own risk

OpenPassword is free, open-source software and comes with **no warranty**. I work hard to
keep it safe, but no software is free of bugs, and OpenPassword has not had an independent
security audit yet.

If your Mac is hacked, your vault is attacked, your secrets leak or you lose data, I and the
other contributors are not liable for that damage, as far as the law allows. You use
OpenPassword at your own risk. Keep your own backup of everything important. The legal text
is in sections 15 ("Disclaimer of Warranty") and 16 ("Limitation of Liability") of the
[license](LICENSE).

## What leaves your Mac

Nothing from your vault. There is no OpenPassword server and no account. The app connects to
the internet for exactly two things: the update check on GitHub (can be turned off) and the
breach check with Have I Been Pwned (off until you turn it on; it sends only the first 5
characters of a SHA-1 hash). The agent server and the browser extension use only `127.0.0.1`.
If you ever see OpenPassword connect anywhere else, please report it as a security issue.

## Report a vulnerability

- Use GitHub private vulnerability reporting on the repository (Security, then Report a vulnerability).
- Do not open a public issue for security problems.

Please include the affected version, steps to reproduce, and the impact. We aim to
acknowledge reports within 3 working days.

## Scope

This policy covers the macOS app, the local MCP server and bridge, the CLI, and the
vault format in this repository. The OpenPassword Cloud service has its own policy.

Out of scope: vulnerabilities that require an attacker to already control your unlocked
macOS user session, and issues in third-party libraries without a demonstrated impact.

## What we do

- Never log secret values in audit records, telemetry, or error messages.
- Ship the app with a Content Security Policy, no remote content, and no Web Inspector.
- Keep the agent server on loopback only, with hashed, expiring tokens.
- Publish security advisories after a fix.

## Known limitations in 0.2.2 (Public Beta)

- No independent security audit yet.
- **Browser extension:** once you turn on browser support, the extension can fill and copy
  logins without a Touch ID prompt for each fill (like other password manager extensions).
  The native host refuses to run unless a browser signed by its maker (Chrome, Brave, Edge,
  Arc, Vivaldi, Opera) starts it. The pairing secret is a file readable only by your macOS
  user, so malware that already runs as your user could read it and request logins. The same
  malware could also start the host and then replace itself with a signed browser to pass
  the parent check. Turn
  off browser support in Settings > Browser if you do not use the extension.
- Agents over MCP are limited by their token and your rules. Leases marked "allow while
  locked" stay in memory until they expire. While locked, they follow the Deny rules that
  existed when the vault locked (time windows and daily limits); a rule you add or change
  later applies after the next unlock. Use "End all agent sessions" to revoke them at once.
- Secrets are decrypted into app memory while unlocked. The macOS WebView receives only
  redacted snapshots.
- Touch ID is a LocalAuthentication gate in the app; keys are not bound to the Secure Enclave.
- Sync is through a folder you choose; there is no OpenPassword server. Team sharing is not
  included yet.
