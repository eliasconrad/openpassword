# openpassword (npm)

Installs [OpenPassword](https://github.com/eliasconrad/openpassword), a local-first macOS password manager with safe agent access over MCP.

```sh
npx openpassword install
```

The installer downloads the latest release from GitHub and accepts it only when macOS Gatekeeper reports it as notarized and signed by the OpenPassword team. Later updates arrive inside the app (signed Sparkle feed).

Use it as an MCP server in Claude or another client:

```json
{ "command": "npx", "args": ["-y", "openpassword", "mcp"], "env": { "OPENPASSWORD_TOKEN": "<token from OpenPassword>" } }
```
