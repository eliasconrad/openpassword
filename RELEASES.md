# Releases

## v0.2.1 - Public Beta (2026-12-29)

- Source: branch `polish/2026-12-29-review`, fast-forwarded into `main`.
- Summary: first public release. Local Mac vault, agent access over MCP, browser extension,
  macOS AutoFill, Watchtower, sync folder, Travel Mode, polish pass.
- Migrations: none (local app; vault format v2 unchanged).
- Backup: previous `main` = 78a8ca9 (0.2.0 baseline); previous public build = release v0.2.0.
- Rollback: mark release v0.2.1 as pre-release or delete it so the Sparkle feed falls back,
  and `git revert` on a branch (never force-push). npm: `npm deprecate openpassword@0.2.1 "<reason>"`.
- **Live 2026-12-29 21:55 CET.** Public repo `eliasconrad/openpassword` (new, single clean commit
  e8475c3; full history kept private as `eliasconrad/openpassword-private`). Release v0.2.1 with
  notarized `OpenPassword-0.2.1.zip` and signed `appcast.xml`. Smoke: latest-release API returns
  v0.2.1; download passes Gatekeeper (Notarized Developer ID) and the npm installer's signature
  requirement; feed URL in the app resolves (200). npm `openpassword@0.2.1` published 2026-12-30 08:30 UTC (`latest`); `npx openpassword --help` works.

## v0.2.2 - 2026-12-30

- Source: branch `fix/2026-12-30-security-hardening`.
- Summary: Deny rules (time windows, daily limits) now apply to leases used while locked;
  agent edit approvals show full old and new values with size limits; `/health` shows status
  only. New README, use-at-your-own-risk text in README, CONTRIBUTING and SECURITY.
- Migrations: none (vault format v2 unchanged).
- Public repo recreated with one clean commit (owner request: no co-author lines). Release
  v0.2.1 is gone with the old repo; v0.2.2 is the first release of the new repo.
- Rollback: delete release v0.2.2 and publish the 0.2.1 build again (kept locally), and
  `git revert` on a branch (never force-push).
