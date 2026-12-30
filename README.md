<p align="center">
  <img src=".github/assets/icon.png" alt="OpenPassword" width="128">
</p>

<h1 align="center">OpenPassword</h1>

<p align="center">
  The password manager for people who build with AI.<br>
  Free. Open source. Your vault never leaves your Mac.
</p>

<p align="center">
  <a href="https://github.com/eliasconrad/openpassword/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/eliasconrad/openpassword?style=flat-square&label=download&color=3b5cf6"></a>
  <a href="https://www.npmjs.com/package/openpassword"><img alt="npm" src="https://img.shields.io/npm/v/openpassword?style=flat-square&color=3b5cf6"></a>
  <img alt="macOS 14+" src="https://img.shields.io/badge/macOS-14%2B-111?style=flat-square">
  <a href="LICENSE"><img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-111?style=flat-square"></a>
  <a href="https://github.com/eliasconrad/openpassword/stargazers"><img alt="Stars" src="https://img.shields.io/github/stars/eliasconrad/openpassword?style=flat-square&color=111"></a>
</p>

<p align="center">
  <a href="https://github.com/eliasconrad/openpassword/releases/latest"><b>Download for Mac</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#openpassword-vs-1password">vs 1Password</a> ·
  <a href="#for-ai-agents">For AI agents</a> ·
  <a href="https://apps.eliasconrad.eu/openpassword/">Website</a>
</p>

<p align="center">
  <img src=".github/assets/home.png" alt="OpenPassword home with security score and activity">
</p>

> [!WARNING]
> OpenPassword is a public beta. Keep a backup of your passwords somewhere else for now.
> You use it at your own risk. Read [what that means](#use-at-your-own-risk).

## Why I built this

I use Claude Code and other agents every day. They need my API keys, and every time I pasted a key into a chat or a `.env` file I felt bad about it. Password managers were not made for this.

So I built one that is. Your agents can use a key without ever seeing it. Every time an agent wants something, you get a popup and approve it with Touch ID. And you can see exactly who used which password, when and why.

It also does everything I want from a normal password manager. Logins, passkeys, autofill, 2FA codes, a security score. All on your Mac, no account, no cloud, no subscription.

## What you get

### Your security score, explained

Every password gets checked: weak, reused, old, breached, missing 2FA, plain `http://` sites. You see one score from 0 to 100 and exactly what to fix to push it up. Breach checks use Have I Been Pwned, and only the first 5 characters of a hash ever leave your Mac.

<img src=".github/assets/watchtower.png" alt="Watchtower with security score">

### Agents that never see your secrets

OpenPassword finds the AI apps on your Mac: Claude, Claude Code, Codex, Cursor, OpenCode, VS Code and more. You connect one with a click. By default an agent can **use** a key without **seeing** it: the key goes straight into the command it runs, never into the chat.

<img src=".github/assets/agents.png" alt="Agents page with connected AI apps">

### Know who got your password

Every copy, every reveal, every agent request lands in the activity log. You, your agents, approved or denied, with the reason the agent gave. The log is hash-chained, so old entries can't be changed without it showing.

<img src=".github/assets/activity.png" alt="Agent activity log">

### Everything a password manager needs

Logins, API keys, passkeys, cards, identities, SSH keys, Wi-Fi, bank accounts, licenses, servers, databases and encrypted files. 2FA codes built in. Autofill in Chrome, Brave, Edge and Arc, plus macOS AutoFill for Safari and apps.

<img src=".github/assets/items.png" alt="All items with a login opened">

<table>
  <tr>
    <td><img src=".github/assets/generator.png" alt="Password generator"></td>
    <td><img src=".github/assets/new-item.png" alt="New item picker"></td>
  </tr>
  <tr>
    <td align="center">Generator: random, memorable, PIN or site rules</td>
    <td align="center">⌘N: pick what you want to save</td>
  </tr>
</table>

<img src=".github/assets/palette.png" alt="Command palette">
<p align="center">⌘K finds any item or action. Everything has a shortcut. Press <code>?</code> to see them all.</p>

## OpenPassword vs 1Password

1Password is great, and they have agent tools too. But I wanted three things together: my vault only on my own Mac, code I can read, and agent access that is free and built right into the app.

Here is the honest comparison:

| | OpenPassword | 1Password |
|---|---|---|
| Price | **Free** | $3.99 / month (Individual, billed yearly) [^price] |
| Source code | **Open (AGPL-3.0)**, read every line | Closed |
| Account needed | **No** | Yes |
| Where your vault lives | **Only on your Mac** | 1Password servers |
| AI agents use keys without seeing them | **Yes, in the free app (MCP)** | Yes, with their agent tools and an account |
| Touch ID approval for agent actions | Yes | Yes |
| Rules per agent: Allow, Ask, Deny, time windows, daily limits | **Yes** | Not that I know of |
| Security score with fixes | Yes | Yes (Watchtower) |
| Passkeys | Yes | Yes |
| Browser autofill | Yes (Chrome, Brave, Edge, Arc, macOS AutoFill) | Yes |
| Travel Mode | Yes | Yes |
| Import | 1Password, Bitwarden, CSV | Other password managers |
| iPhone, Android, Windows | Not yet | Yes |
| Shared team vaults | Not yet | Yes |
| Independent security audit | Not yet | Yes |

[^price]: 1Password Individual, regular price since March 2026, from [1password.com/pricing](https://1password.com/pricing/personal), checked 30 December 2026. New customers pay $2.99 in the first year.

The "not yet" rows are real. I'm not going to pretend they aren't. That is what we are building next.

## Install

**Download:** grab the `.zip` from the [latest release](https://github.com/eliasconrad/openpassword/releases/latest), unzip it and move it to Applications. It's signed and notarized by Apple.

**Or from the terminal:**

```bash
npx openpassword install
```

You install it once. After that, the app updates itself: when a new version is out, you see an **Update now** button.

Needs macOS 14 or later. Got your passwords in 1Password, Bitwarden or a CSV? Import them on the first screen.

## For AI agents

1. Open **Agents** in the app and click **Connect** next to your agent.
2. Copy the setup it shows you. For Claude Code that is one command.
3. Ask your agent to use a key. You get a popup, approve it with Touch ID, done.

Under the hood it's a local MCP server on `127.0.0.1`. An agent asks for a **lease**: a short-lived permission to use some items. The secret goes into the process that runs your command:

```bash
openpassword run --lease <lease-id> --token <lease-token> -- npm run deploy
```

Each agent gets its own token with its own access level: metadata only, use-only (the default), create and rotate, or full access with reveal. Reveal always needs Touch ID or your master password.

Want Claude to review your security? Connect OpenPassword and ask *"check my security"*. It gets your score and what to fix, never a password.

## Build it yourself

```bash
git clone https://github.com/eliasconrad/openpassword
cd openpassword
swift build
swift run OpenPassword
```

`swift test` runs the test suite. See [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request.

## Use at your own risk

OpenPassword is free software and comes with **no warranty**. I do my best to keep it safe, but I can't promise it has no bugs. If your Mac gets hacked, your vault gets attacked or you lose data, I'm not liable for that, as far as the law allows. You use OpenPassword at your own risk. The full legal text is in sections 15 and 16 of the [license](LICENSE).

Found a security problem? Please don't open a public issue. Read [SECURITY.md](SECURITY.md).

## License

AGPL-3.0-or-later. See [LICENSE](LICENSE), [NOTICE](NOTICE) and [TRADEMARK.md](TRADEMARK.md).

OpenPassword is not affiliated with 1Password, OpenCode or Proton.

<p align="center">
  Built in Bavaria by <a href="https://www.eliasconrad.eu">Elias Conrad</a> · <a href="https://x.com/eliascnrd">@eliascnrd</a>
</p>
