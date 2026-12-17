# Souffle

Voice typing for the Mac, made in France for French first: hold `fn`, speak, release, and well-written text
lands at the cursor. Simple, playful (a cursor mascot, streaks, badges), never in the way.

## Map

| Folder | What | State |
|---|---|---|
| `apps/macos/` | The Mac app: SwiftPM package, Swift 6, Command Line Tools only (no Xcode) | Live |
| `packages/design/` | Brand tokens (`tokens.json`, DTCG format, `make tokens` writes the Swift `Theme` and the `tokens.css` of both web apps), the web fonts (`fonts/`) and the Lottie generator for the mascot, celebrations and icons (`animations/`, `make animations`) | Live |
| `apps/web/` | Public site (Astro, static pages); `deploy/` to put it online | Live at `trysouffle.com` (the version of 2026-12-15) |
| `apps/admin/` | Back office (Astro, static pages over `/v1/admin`): what people wrote, the day's numbers | Live on this Mac only, not published |
| `apps/api/` | Souffle's API in Rust (axum, sqlx, PostgreSQL): accounts, sign-in by e-mail link; `deploy/` for Docker Compose | Live |
| `deploy/` | `vps/`: what lets GitHub Actions deploy on the VPS and nothing more (`.github/workflows/deploy.yml`, approved by Mathis for each run) | Installed on the VPS on 2026-12-17 |
| `apps/windows/` | Windows app | Reserved, not created |
| `docs/` | Architecture, roadmap, install guide, research | |
| `tasks/<slug>/` | One folder per chantier: `plan.md`, `explore.md`, review | |

Each app keeps its own `AGENTS.md` for what only it needs. A reserved folder is created by the chantier
that needs it, never empty in advance.

## Commands

`make` lists them. `make test`, `make build`, `make app` (builds and opens the Mac app), `make dmg`, `make web` (the site,
redrawn at every change), `make admin` (the back office), `make tokens` (after editing `packages/design/tokens.json`; never edit the generated
`Theme.swift` and `tokens.css`).

## How we work

- The `s` plugin (claude-socle) runs the cycle: `/s:an` opens a chantier (branch + worktree in
  `.worktrees/<slug>` + plan skeleton), `/s:explore`, `/s:plan`, `/s:build`, `/s:ship`. Config:
  `.claude/socle.json`. Install once: `claude plugin marketplace add Cr0wer35/claude-socle`, then the
  project's `.claude/settings.json` enables the plugin.
- One chantier = one branch `feature/<slug>` (or `fix/`, `refactor/`) = one worktree = one PR on `main`.
  The primary checkout stays on `main`; work happens in worktrees.
- Code is written only against a plan Mathis has set to `validated: yes`. Mathis merges; nobody else.
- Commit by explicit paths (`git add <paths>`, `git commit -m "…" -- <paths>`). No co-author, no AI mention.
- The repo is in English (code, names, commits, plans); comments may be French; the interface is French.
- One design canvas for everything, « Souffle, le design »: https://claude.ai/artifact/21vuNdv2GrkNwX6WuiSZmM
  (one page in numbered sections, drawn from the real app by `make canvas`, and the archives). A new mock-up is a board
  added there, never a new artifact; see `packages/design/AGENTS.md`.

## Rules that never bend

- Souffle never intercepts the keyboard on the main thread (an active event tap froze the Mac on 2026-12-11). The only
  key it may swallow is plain Tab for live correction, through a tap on its own thread, enabled only during a 0.5 s
  lease, given up at the first timeout, behind kill switches, shipped only after its stress test
  (`docs/architecture.md` decision 7).
- Nothing is read from, or dictated into, a password field.
- No dictated content in logs. Logs: `log stream --predicate 'subsystem == "com.cr0wer35.souffle"'`.
- Nothing new between the paste and the check mark: the game, the history and the animations come after.
- One brand: everything is Souffle. The old "Caret" name is gone; its idea lives on as "Correction en direct".
- French done right: vouvoiement in the interface, French typography (« », non-breaking spaces, ’, É).
- Claims stay true: "Conçu en France" yes; never "hébergé en France" while ElevenLabs and Anthropic are used.
