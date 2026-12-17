---
validated: yes (Mathis, 2026-12-17)
branch: feature/terminal-install
services: web, macos
track: full
---

# terminal-install: one Terminal command installs Souffle, without a paid Apple account

## Context
Souffle is not notarised (no Apple Developer membership, 99 $/year). A friend who downloads the DMG with a browser is
blocked by Gatekeeper and has to go through System Settings › Privacy & Security › "Open Anyway" (`docs/install.md`).
Mathis does not want to pay before knowing whether the app finds its users and whether he keeps maintaining it.

Gatekeeper's first-launch block depends on the `com.apple.quarantine` attribute, which browsers set and `curl` does not.
First check, 2026-12-16, on Mathis's Mac (macOS 27.0.1): a throwaway app, ad-hoc signed and not notarised, downloaded
with `curl` from a local server, carried no quarantine attribute and was launched by `open`, while `spctl` rejected it.
Limits of that check: a development Mac, a local server, a tiny app, and no quarantined copy launched for comparison.

The site went online on 2026-12-17 without an installer: `/telecharger` says « Encore un souffle ».

## Decisions
- Open this chantier: an install script run with `curl` (Mathis, 2026-12-16); the plan is validated (Mathis, 2026-12-17)
- Apple silicon only; the script says so clearly on an Intel Mac (Mathis, 2026-12-16)
- One command, `curl -fsSL https://trysouffle.com/install.sh | bash`: it never changes and installs the latest version
  (Mathis, 2026-12-16). Run again, it updates
- For the first three or four weeks, `/telecharger` offers the command and nothing else. The « Télécharger » buttons of
  the site do not change, and nothing says Apple checked the app (Mathis, 2026-12-16)
- The page is approved, with one short and simple explanation of why the app cannot be downloaded yet, under the command
  and behind the same switch (Mathis, 2026-12-16). Prototype: `dist/telecharger-commande/` in the primary checkout
- The DMG button comes back with the Apple account. The switch is the one that exists, `IS_NOTARISED`
  (`apps/web/src/components/installer.ts`)
- `install.sh` is a file of git, never made by the site's build: a poisoned package must not write what runs on people's
  Macs. It reads `/version.json`, accepts only `x.y.z`, checks the app against our pinned certificate and bundle
  identifier, keeps the old copy until the new one is in place, uses no `sudo` (2026-12-16)
- What that does not cover: the command is copied from a page, which a build writes. A poisoned build could show another one;
  the checks of `install.sh` protect only who runs `install.sh` (security review, 2026-12-17)
- An older version never replaces a newer one: going back means a new version number (security review, 2026-12-17)
- It is served from the installers' folder of the VPS (`/opt/souffle/installer`), which only `ship.sh` writes, from the
  Mac, and which Caddy reads before the pages: one among the pages is never served. So `deploy/vps/apply.sh` does not
  change and nothing is installed again on the VPS (technical choice, 2026-12-17)
- One source for the version: the latest GitHub release, which `deploy.yml` reads. The release is created first, then
  `ship.sh` sends the installer: in that order a deploy in between is refused by the VPS, never published without the
  installer (technical choice, 2026-12-17)
- Security review before the merge (2026-12-16)
- The one-click update from the sidebar is a chantier of its own, after this one (Mathis chose two steps, 2026-12-16)

## Hypotheses
None left to accept: what is not proven yet is the verification of phase 3.

## Phases

### Phase 1: the command installs Souffle, or says in French why it does not
Services: web, macos
Sensitive: yes
Interfaces: `GET /install.sh` (text/plain) from the installers' folder; it reads `GET /version.json` (`{"version":"x.y.z"}`,
unchanged) and `GET /installation/Souffle-<version>.dmg`
- [x] `apps/web/deploy/install-test.sh`, first: a fake site and throwaway folders, nothing of the Mac touched nor opened
- [x] `apps/web/deploy/install.sh`
- [x] `Caddyfile` serves it, and never one found among the pages; `test.sh` proves it
- [x] `ship.sh` refuses an installer that the script would refuse, and sends the script with the installer
- [x] CI runs the test on its Mac
Verification: `apps/web/deploy/install-test.sh` and `apps/web/deploy/test.sh` exit 0

### Phase 2: `/telecharger` gives the command
Services: web
Sensitive: no
Interfaces: none
- [x] The command with its « Copier » button, the reason, the three steps; the DMG version behind `IS_NOTARISED`
- [x] The VPS still refuses pages whose installer it does not have
- [x] `docs/install.md`, `apps/web/deploy/README.md`
Verification: `bun run test` in `apps/web` with `SOUFFLE_INSTALLER_VERSION=0.1.0`, and the page seen on a computer and a phone

### Phase 3: a friend installs Souffle 0.1.0 from trysouffle.com
Services: web, macos
Sensitive: yes
Interfaces: none
- [ ] The « Souffle Dev » certificate is backed up by Mathis: without it no later version passes the check
- [ ] Release 0.1.0 with its DMG, then `ship.sh` (Mathis's agreement first: it is public)
- [ ] On a Mac that never ran Souffle: the command, then the first dictation
- [ ] The command run again over the installed app
Verification: on that Mac, Terminal lets the command be pasted, the app opens with no Gatekeeper alert, and after the
second run Microphone and Accessibility are still granted

## Out of scope
- The rest of the public site: only `/telecharger` changes.
- Developer ID signing and notarisation: when Mathis takes the Apple account. The DMG path stays as it is.
- The one-click update: its own chantier. Sparkle 2 recommended if a real update between two self-signed builds opens with no
  Gatekeeper alert and keeps the grants; its key to be backed up too. Until then « Mettre à jour » opens
  `/telecharger`, where the same command updates.

## Rollback
`ship.sh <host> none` puts « Encore un souffle » back; removing `install.sh` from `/opt/souffle/installer` stops the
command. Nothing is migrated on the user's Mac: the previous app comes back if the new one cannot be put in place.

## Tried and failed
- `handle /install.sh` beside a bare `try_files {path} {path}.html`: Caddy runs `try_files` first, and a page `install.sh.html` answered at
  `/install.sh`. The pages are in a `handle` of their own (security review, 2026-12-17).
- Trying the script with Homebrew's bash 5: macOS's 3.2 stopped on `$version…`. The test runs `/bin/bash` in French.

## Open questions
None.
