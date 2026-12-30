# Polish pass - notes

Branch: `polish/2026-12-29-screens` (from `feat/2026-12-29-verify-and-redesign`).

## Assumptions

1. "Every screen" = the 20 screens in `Scripts/polish/audit.js`: all pages, the 5 Settings tabs,
   the empty search, Favorites, Trash, the command palette and the New item picker. Lock screen and
   onboarding were polished in earlier rounds and are out of scope.
2. Both a demo vault (18 items) and an empty vault are audited, because empty states only show
   in the second.
3. "Keep it fast" = no screen's render time may get more than 10% slower than baseline, and no
   screen may pass 16 ms (one frame at 60 Hz).
4. The rubric (5 points per screen, 100 per vault, fixed before any change):
   - transition: the screen enters with an animation, and an async re-render does not cut it;
   - empty: every visible empty state has an icon and a next step (button or link);
   - loading: no bare "Loading" / "Scanning" text without a skeleton;
   - hints: a screen with a search field or a primary action shows its keyboard shortcut;
   - focus: when an overlay with an input opens, focus is in it.
5. Target: 100/100 in both vaults, render budget kept.
6. Score logic, lock behaviour and crypto are not touched. Copy changes stay in plain English.
7. The speed agent works on `perf/2026-12-29-speed` in a worktree; this branch does not touch its files.

## Tooling

- `Scripts/polish/run_audit.sh <label> demo|empty` builds, launches a throwaway debug vault, walks every
  screen, writes `docs/polish/runs/<label>-<mode>.json` and one screenshot per screen in
  `docs/polish/shots/<label>-<mode>/`.
- Debug-only bridge action `debugReport` (WebBridgeSupport.swift, `#if DEBUG`) writes the report.
- Render time = median of 7 batches of 10 `render()` calls (WebKit rounds `performance.now()` to 1 ms).

## Baseline (rubric v3)

| vault | score | slowest render |
|---|---|---|
| demo | 81/100 | home 13.1 ms |
| empty | 78/100 | home 11.7 ms |

Failures: transition cut by async re-render (home, agents, privacy, browser, empty search); plain empty
table rows (tokens, watchtower, favorites, trash, search); no shortcut hints next to search fields and
primary actions on 13 screens. No plain loading text was caught at the 400 ms mark, but agents,
privacy and browser show "Loading"/"Scanning" for the first frames (seen in screenshots).

Seen in screenshots, not in the rubric: the empty Home shows "Security score 100 · Excellent" over an
empty chart and an empty "Top categories" card; there is no first-run path from Home.

## Attempts

(log below, newest last)

Measurement rules: every speed number is the sum over the 18 timed screens, mean of 2 demo runs.
`re` = median re-render of an already open screen, `nav` = median Home -> screen navigation. Machine
noise between runs is about ±10%; a second Claude session and the perf agent build in parallel, so
any delta under 10% was re-checked inside one app process (`Scripts/polish/profile_identity.js`).

| # | Idea | Result | Kept |
|---|---|---|---|
| 1 | Rubric v1 (any kbd chip counts) | Sidebar ⌘K chip passed every screen: too lenient | Replaced by v3 |
| 2 | Rubric v2 (`__audit` page reset, real Cmd+K) | Same-page screens and palette were measured wrong in v1 | Yes (tooling) |
| 3 | Batch 1: entrance continuity across async re-renders, empty states with icon + action, kbd layer and sheet, skeletons, first-run Home | demo 81 -> 97, empty 78 -> 97 | Yes (c1260af) |
| 4 | Hints on Watchtower/MCP actions, audit fix | 100/100 demo and empty | Yes |
| 5 | A/B batch 1 vs old | re 141.7 -> ~141, nav 173.9 -> 171.8: polish is cost-neutral | - |
| 6 | Render reuse: sidebar/top bar/overlays replaced only when their HTML changed | re 141.7 -> 90.2 (-36%), nav 176.4 (flat) | Yes (cc54918) |
| 7 | Smoke failure "editor keeps typed text" after #6 | Pre-existing bug made visible; fixed at root by live editor capture | Yes |
| 8 | e1: observer watches only the 3 cached parts | re 88.4, nav 174.8 | Yes |
| 9 | Profile nav (`profile_nav.js`) | sidebar outerHTML swap 2.8 ms per nav, only to move the active row | - |
| 10 | e2: patch sidebar/top bar in place (attributes + text) | nav 174.8 -> 151.1 (-13%) | Yes |
| 11 | e3: patch the page in place on same-page renders; field values synced; ink canvas kept | re 93.4 -> 21.0, nav 147.6. Smoke 17/17 incl. 3 new checks | Yes (e411325) |
| 12 | Security review of #11: a patched button could change data-id under a pending confirm | Patcher now replaces nodes whose data-* identity differs; handlers copy ids before await. Same-process A/B: nav 63 vs 63 ms, re +0.2 ms/screen | Yes (79830a5) |
| 13 | Visual review of all 44 final shots | Empty Home showed "100 of 100" and a big gap; empty Watchtower "All checks pass for 0 items"; "1 events" | Fixed (c53e59b) |

## Result

| metric | baseline | final |
|---|---|---|
| rubric, demo | 81/100 | 110/110 (22 screens incl. shortcut sheet and ⌘-held sidebar) |
| rubric, empty | 78/100 | 110/110 |
| re-render, 18 screens | 141.7 ms | 21.0 ms (-85%) |
| navigation, 18 screens | 173.9 ms | 147.6 ms (-15%) |
| slowest single navigation | 22.6 ms (empty search) | 14.4 ms |
| smoke checks | 14 | 19/19 pass |

Not reached / open: navigation is bound by style and layout of the new page (6-9 ms per page in the
profile); the next step would be to keep page DOM alive between visits, which costs memory and
risks stale data. Not done.
