<p align="center">
  <img src=".github/assets/icon.png" alt="OpenPassword" width="128">
</p>

<h1 align="center">OpenPassword</h1>

<p align="center">
  <b>The free, open-source alternative to 1Password.</b><br>
  All the features, on your Mac. Built for you and your AI agents.
</p>

<p align="center">
  <a href="https://github.com/eliasconrad/openpassword/releases/latest"><img alt="Download" src="https://img.shields.io/github/v/release/eliasconrad/openpassword?style=for-the-badge&label=download&color=3b5cf6"></a>
  <a href="#verify-your-download"><img alt="Notarized by Apple" src="https://img.shields.io/badge/notarized_by-Apple-000?style=for-the-badge&logo=apple&logoColor=white"></a>
  <img alt="macOS 14+ on Apple Silicon" src="https://img.shields.io/badge/macOS_14+-Apple_Silicon-000?style=for-the-badge&logo=apple&logoColor=white">
</p>
<p align="center">
  <a href="#your-passwords-stay-on-your-mac"><img alt="100% local" src="https://img.shields.io/badge/vault-100%25_local-2ea043?style=flat-square"></a>
  <a href="#your-passwords-stay-on-your-mac"><img alt="No telemetry" src="https://img.shields.io/badge/telemetry-none-2ea043?style=flat-square"></a>
  <a href="#your-passwords-stay-on-your-mac"><img alt="No account" src="https://img.shields.io/badge/account-not_needed-2ea043?style=flat-square"></a>
  <img alt="Swift 6" src="https://img.shields.io/badge/Swift-6-F05138?style=flat-square&logo=swift&logoColor=white">
  <a href="LICENSE"><img alt="License AGPL-3.0" src="https://img.shields.io/badge/license-AGPL--3.0-111?style=flat-square"></a>
  <a href="https://www.npmjs.com/package/openpassword"><img alt="npm" src="https://img.shields.io/npm/v/openpassword?style=flat-square&color=111&logo=npm"></a>
</p>

<p align="center">
  <a href="https://github.com/eliasconrad/openpassword/releases/latest"><b>Download for Mac</b></a> ·
  <a href="#install">Install</a> ·
  <a href="#your-passwords-stay-on-your-mac">Privacy</a> ·
  <a href="#openpassword-vs-1password">vs 1Password</a> ·
  <a href="#for-ai-agents">For AI agents</a> ·
  <a href="https://apps.eliasconrad.eu/openpassword/">Website</a>
</p>

<p align="center">
  <img src=".github/assets/home.png" alt="OpenPassword home with security score and activity">
</p>

> [!NOTE]
> **OpenPassword is in beta.** We're collecting a lot of feedback right now, so tell me what you
> miss: [open an issue](https://github.com/eliasconrad/openpassword/issues). The goal is simple:
> the best free, open-source alternative to 1Password. More features, more secure, and cloud sync
> later. Keep a backup of your passwords for now. You use the beta [at your own risk](#use-at-your-own-risk).

## Why I built this

I wanted 1Password without paying for it every month, and with code I can actually read. So I'm building it: a complete open-source alternative to 1Password, with the same features, for free.

And because I use Claude Code and other agents every day, OpenPassword is built for them too. Your agents can use your API keys without ever seeing them. When an agent wants something risky, you get a popup and approve it with Touch ID. And you always see who used which password, when and why.

Everything lives on your Mac. No account, no subscription, no cloud you have to trust.

- **Agent access:** connect Claude, Codex, Cursor and more with one click
- **Agentic passwords:** agents create, use and rotate logins and API keys, without seeing them
- **MCP server:** built in, local only, every request on the record
- **Complete security:** Secret Key plus master password, every item encrypted on its own, Touch ID
- **Local on your Mac:** your vault never leaves it
- **Save everything:** logins, passkeys, API keys, cards, notes, SSH keys, files and more

**What's next:** the iPhone app is in progress. Version 2 brings OpenPassword Cloud: sync between your devices and shared vaults for teams, end-to-end encrypted.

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

## Your passwords stay on your Mac

I know the feeling: you find a new app on GitHub and wonder if it sends your data somewhere, or if the download is malware. With a password manager that question matters more than anywhere else. So here is exactly how OpenPassword works, and how you can check every point yourself.

**There is no OpenPassword server.** No account, no login, no cloud. Your vault is one encrypted file on your Mac: `~/Library/Application Support/OpenPassword/vault.opv`. There is simply nowhere I could send your passwords, and nothing in the code tries to.

**The app makes exactly two internet connections:**

| Connection | Why | What it sends |
|---|---|---|
| `github.com` (this repo's releases) | Checks for updates. You can turn it off in Settings > Account. | Nothing about you or your vault |
| `api.pwnedpasswords.com` | Breach check. **Off until you turn it on.** | Only the first 5 characters of a SHA-1 hash ([k-anonymity](https://haveibeenpwned.com/API/v3#PwnedPasswords)). Never your password |

Everything else stays on your Mac. The agent server and the browser extension talk only to `127.0.0.1`. The browser extension makes no internet requests: it only talks to the app through the browser's native messaging. The app's interface blocks every network request with a Content Security Policy (`connect-src 'none'`). Want proof? Watch OpenPassword with [LuLu](https://objective-see.org/products/lulu.html) or Little Snitch, or run `lsof -i -P | grep OpenPassword`.

**Your vault is encrypted with two secrets.** Your master password and a Secret Key that is created on your Mac and never leaves it. Together they unlock a random 256-bit root key, which unlocks one key per vault. Every single item is encrypted on its own with AES-256-GCM. Even if someone copies your vault file, they get nothing without both secrets. The details are in [SECURITY.md](SECURITY.md).

**Agents never see your secrets by default.** An agent gets a short-lived lease, and the secret goes straight into the command it runs. Revealing a secret needs Touch ID or your master password, every time.

**No tracking.** The app counts which buttons you use, so you can see it in Settings > Privacy. That file stays on your Mac and is never uploaded. There are no analytics SDKs in this repo.

### Verify your download

Every release is signed with our Apple Developer ID (team `W767M6TSQ7`) and notarized by Apple. Check it before you open it:

```bash
spctl -a -vv /Applications/OpenPassword.app
# accepted
# source=Notarized Developer ID

codesign -dv /Applications/OpenPassword.app 2>&1 | grep TeamIdentifier
# TeamIdentifier=W767M6TSQ7
```

If you see anything else, don't open it. The npm installer checks the same signature before it installs, and it is [138 lines](npm/bin/openpassword.js) you can read in two minutes. Don't trust any of this blindly: the whole app is open source, and you can [build it yourself](#build-it-yourself).

## OpenPassword vs 1Password

OpenPassword has the same core features as 1Password, for free and open source. Here is the comparison, honest about what is still coming:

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
| iPhone app | In progress | Yes |
| Sync between devices | Version 2 (OpenPassword Cloud) | Yes |
| Shared team vaults | Version 2 (OpenPassword Cloud) | Yes |
| Android, Windows | Planned | Yes |
| Independent security audit | Planned | Yes |

[^price]: 1Password Individual, regular price since March 2026, from [1password.com/pricing](https://1password.com/pricing/personal), checked 30 December 2026. New customers pay $2.99 in the first year.

The rows at the bottom are what we are building next. Star the repo to follow along.

## Install

**Download:** grab the `.zip` from the [latest release](https://github.com/eliasconrad/openpassword/releases/latest), unzip it and move it to Applications. It's signed and notarized by Apple.

**Or from the terminal:**

```bash
npx openpassword install
```

You install it once. After that, the app updates itself: when a new version is out, you see an **Update now** button.

Needs macOS 14 or later on a Mac with Apple Silicon (M1 or newer). Got your passwords in 1Password, Bitwarden or a CSV? Import them on the first screen.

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

## Contribute

If you want to help, I'd be really happy about it. Bug reports, ideas, design feedback, code, all of it counts. Start with an [issue](https://github.com/eliasconrad/openpassword/issues) or read [CONTRIBUTING.md](CONTRIBUTING.md). Security problems go through [SECURITY.md](SECURITY.md), not public issues.

## Build it yourself

```bash
git clone https://github.com/eliasconrad/openpassword
cd openpassword
swift build
swift run OpenPassword
```

`swift test` runs the test suite. See [CONTRIBUTING.md](CONTRIBUTING.md) before you open a pull request.

## Who's behind this

<img src="https://github.com/eliasconrad.png" width="72" align="left" alt="Elias Conrad">

Hi, I'm **Elias Conrad**, a developer from Pfarrkirchen in Bavaria, Germany. I build independent apps like [Scooly](https://apps.eliasconrad.eu/scooly/) and [Mute](https://apps.eliasconrad.eu/mute/). OpenPassword is the one I wanted for myself.

I'm a real person, and this is my name on it. I'm not going to sell your data, and the design makes sure I couldn't even if I wanted to: there is no server. If something looks wrong to you, talk to me directly.

[Website](https://www.eliasconrad.eu) · [All my apps](https://apps.eliasconrad.eu) · [X @eliascnrd](https://x.com/eliascnrd) · [GitHub](https://github.com/eliasconrad)

<br clear="left">

## Use at your own risk

OpenPassword is free software and comes with **no warranty**. I do my best to keep it safe, but I can't promise it has no bugs. If your Mac gets hacked, your vault gets attacked or you lose data, I'm not liable for that, as far as the law allows. You use OpenPassword at your own risk. The full legal text is in sections 15 and 16 of the [license](LICENSE).

Found a security problem? Please don't open a public issue. Read [SECURITY.md](SECURITY.md).

## License

AGPL-3.0-or-later. See [LICENSE](LICENSE), [NOTICE](NOTICE) and [TRADEMARK.md](TRADEMARK.md).

OpenPassword is not affiliated with 1Password, OpenCode or Proton.

<p align="center">
  Built in Pfarrkirchen, Bavaria, by <a href="https://www.eliasconrad.eu">Elias Conrad</a> · <a href="https://x.com/eliascnrd">@eliascnrd</a>
</p>
