# Contributing to OpenPassword

Thanks for wanting to help. Really. OpenPassword is in beta, and every bug report, idea and pull
request makes it better. This is a password manager, so a few rules keep it trustworthy.

> [!IMPORTANT]
> OpenPassword comes with no warranty. Code you contribute is shared under the same
> AGPL-3.0 license, also without warranty. Neither I nor other contributors are liable for
> attacks, hacks, data loss or other damage from using OpenPassword or its code, as far as
> the law allows. Everyone uses it at their own risk (license sections 15 and 16).

## Before you start

- Open an issue for anything larger than a small fix.
- Security issues go through SECURITY.md, not the public issue tracker.
- By contributing you agree to the CLA in CLA.md.

## Development

```bash
swift build              # app, CLI, MCP bridge
swift run OpenPassword   # debug build (Web Inspector and test hooks enabled only in debug)
SIGNING_MODE=adhoc Scripts/package_app.sh release
```

Test hooks (debug builds only): `OPENPASSWORD_DATA_DIR`, `OPENPASSWORD_PASSWORD`,
`OPENPASSWORD_SECRET_KEY`, `OPENPASSWORD_DEMO=1`, `OPENPASSWORD_AUTO_APPROVE=1`,
`OPENPASSWORD_DEBUG_PAGE`, `OPENPASSWORD_DEBUG_JS`. Release builds ignore them, except
`OPENPASSWORD_DATA_DIR`.

## Rules for changes

- Never add a path that logs or transmits secret values.
- Never add remote assets or network requests to the WebView. Icons are local only.
- New agent tools need an approval card, a reason requirement, a rule action, and an
  activity record. Tests must cover allow, deny, and timeout.
- Cryptography changes need test vectors and a note in the pull request.
- Do not weaken the unlocked snapshot redaction in `WebBridgeSupport.swift`.
- Keep code, comments, and commits in English. User-facing app text is English.
- Do not use em dashes in user-facing copy.
- Never commit real vaults, tokens, or personal data.

## Tests

Run `swift test` before every pull request. New behaviour needs a test, and agent or
crypto changes need tests for the allow, deny and timeout paths.
