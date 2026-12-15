---
validated: yes (Mathis, 2026-12-15, « Je valide tout le plan sinon on peux continuer »)
branch: feature/souffle-complet
services: macos, server, design
track: full
---

# complet: everything left, in one merge request

## Context
Mathis, 2026-12-13: « continue sur toutes les phases », « tout dans une seule merge request », led by Claude with agents,
one big round of live tests when he is back. This branch holds live correction (#30), mute while dictating (#33), the
Notetaker (#32) and the server; their own plans stay the reference for their rules.

## Decisions
- One branch, one merge request; it replaces #30, #32 and #33. Mathis alone merges (Mathis, 2026-12-13).
- Réglages has one tab per module: Dictée, Correction, Réunions, Compte, Avancé. Asked by Mathis on 2026-12-13 (« bien
  structurer les réglages avec des onglets pour chaque module »), so built before the rest of phase 2. Live correction
  moves there from Plume: one setting, one place; Plume keeps words, shortcuts and tone (Claude, to confirm). Its look is approved (Mathis,
  2026-12-13: « Très bien pour le style des réglage »).
- Only workstreams whose own plan is already validated are coded while Mathis is away: `server` (validated 2026-12-12)
  and `notetaker`. The phases below and `tasks/web-fields/plan.md` wait for his explicit yes.
- Anything that needs a live Mac, a voice, an account or a payment is prepared as far as possible, then goes to
  `tests.md`: nothing is said to work before it has been seen working.

## Phases

### Phase 1: the corrections are right more often
Services: macos
Sensitive: no
Structure: `SouffleCore/LiveCorrection/CorrectionPrompt.swift`; a corpus in `apps/macos/scripts/live-correction/corpus/`
Interfaces: none
- [x] A corpus of French lines as people type them (mails, chat, notes), with the expected correction, right lines included
- [x] The prompt measured on it before and after, per kind of mistake, with the model used in the app
- [x] Capital at the start of a sentence in mails and documents; a chat line keeps its small letters and its open end.
      Changed while doing it (Claude, 2026-12-13): never a final point or question mark, anywhere, because the line may
      not be finished
Verification: the table of results before and after is written here; no right line is changed.

Results, 2026-12-13, `scripts/live-correction/bench/run.sh` (54 lines per half; Haiku 5.5, effort low, no thinking, as in
the app, plus about 600 tokens of context the command line adds). Synthetic lines, so a direction, not a promise:

| Corpus | Prompt | Right | Mistake left | Line damaged |
|---|---|---|---|---|
| `tune` (prompt adjusted on it) | `live-4`, before | 70 % | 4 % | 26 % |
| | `live-5`, after, 3 runs | 93 % | 6 % | 1 % |
| `check` (kept aside) | `live-4`, before | 65 % | 7 % | 28 % |
| | `live-5`, after, 3 runs | 95 % | 4 % | 1 % |

Played again on the final guard (017322e): `tune` 151 right, 9 missed, 2 wrong of 162; `check` 154, 7, 1.
"No right line is changed" is not fully met: 3 answers out of 324 touched one (« ok » to « OK » with « deploy » conjugated,
« se sont parlé » to « parlées »). They come from the model, not from the guard. The damage before was nearly always the same: capitals and final points put on chat lines, the word being
typed completed. `CorrectionRestraint` now forbids those in code, whatever the model answers. Still missed at times: the
capital or the space before « : » in a mail, « il ma dit ». A second wording was tried for them and dropped: same score,
more damaged lines (5 against 3). Accepted: in a chat, a name typed small at the start of a sentence (« paris est loin »)
stays small, since nothing tells it from a wish for small letters; acronyms and brands are corrected. `check` has been read since: new lines are needed before the next change of prompt.

### Phase 2: the menu bar menu is short, and every page looks like the same app
Services: macos, design
Sensitive: no
Structure: `Souffle/App/` (menu), `Souffle/Home/`, `Souffle/DesignSystem/`
Interfaces: none
- [x] Menu: at most seven lines; everything else in the window (asked again by Mathis on 2026-12-13: « pourquoi cela n'a pas changé »)
- [x] Réglages in tabs, one per module
- [x] Every screen rendered at the minimum and at a large size, reviewed against the same list, differences fixed
Verification: `--render-screens` images reviewed; `make test`.

### Phase 3: Mathis tests everything in one round
Services: macos
Sensitive: no
Structure: `tasks/complet/tests.md`
Interfaces: none
- [x] One list, in order, grouped by app to launch, each line with what to do and what to see
- [x] One test build holding everything: `dist/essai-13`
Verification: Mathis goes through `tests.md`; the results are written in it.

### Phase 4: where people came from, and whether they started
Asked by Mathis, 2026-12-15 (`docs/growth.md` §4.1 and §6 item 4): measured by our own server, no site analytics.
Services: macos, server, admin, web (the privacy notice only)
Sensitive: yes (`server/src/auth/**`, `server/src/admin/**`, `server/migrations/**`)
Structure: `server/src/auth/source.rs`, `server/src/admin/newcomers.rs`, `SouffleCore/Account/HeardFrom.swift`,
`Onboarding/Steps/DoneStep.swift`, `apps/admin/src/screens/Today.tsx`
Interfaces: `PUT /v1/me/source {source, detail?}` → 204 (400 for an unknown code, words with another code than `other`, or
more than 80 characters; 401 without a session); `GET /v1/admin/stats` gains `activation {activated, eligible}` and
`sources {code: count, unsaid: count}`
- [x] « Comment avez-vous connu Souffle ? » on « C’est prêt », with a Souffle account only: six chips, « Autre » opens one line
      of 80 characters; sent once per answer, a failure is silent and not retried
- [x] The answer kept on the account (code + the words of « Autre », trimmed), replaced when given again, never logged,
      deleted with the account
- [x] Activation: dictated on 3 distinct Europe/Paris days within the first 7 (day 1 is the day of creation), counted among
      the accounts created in the period whose 7 days are over
- [x] « Aujourd’hui »: a tile « Activés » (x sur y, %) and a card « D’où ils viennent » (accounts created in the period)
- [x] One sentence in the privacy notice
Verification: `cargo test` (route, activation days and boundaries, logs), `./scripts/test.sh`, `bun --bun run test`;
`--render-screens` `onboarding-6-source*.png` looked at; « Aujourd’hui » seen at 1728, 1024 and 390 px against the local stack.

### Phase 5: a merge to main deploys, and only Mathis can make it happen
Asked by Mathis, 2026-12-15 (« des bonnes pipelines GitHub Actions pour deploy […] personne peut deploy à part moi »; the
repository is public).
Services: server, web, admin, ci
Sensitive: yes
Structure: `.github/workflows/deploy.yml`, `deploy/vps/` (`install.sh`, `gate.sh`, `apply.sh`, `test.sh`, `README.md`)
Interfaces: SSH command `version | api <tag> | admin <tag> | site <tag> <domain>`, one tar on stdin
- [x] `deploy.yml`: after CI passed on main of this repository, or by hand from main on a commit where CI passed; builds
      without any secret; one job in the environment `production` (Mathis approves each run) sends what the VPS lacks
- [x] On the VPS, a user whose key runs `gate.sh` only, and `apply.sh` as root through one sudo rule: no shell, no other
      command; `.env` and the secrets never written; the api and the site taken back when the new one fails
- [x] Every workflow: read-only token by default, actions pinned by SHA, no secret where a pull request runs;
      `.github/dependabot.yml`, `SECURITY.md`
- [ ] Mathis: `deploy/vps/install.sh` on the VPS, the three secrets of `production`, a first run by hand
Verification: `deploy/vps/test.sh` passes (install, refusals, the three deploys, roll-backs, sudo); `actionlint` and
`zizmor` find nothing; `shellcheck` on the new scripts.

### Phase 6: people who want Souffle on Windows leave an address, and hear the day it exists
Asked by Mathis, 2026-12-15 (« Les deux mais facultatif le numéro de téléphone »; `tasks/site/plan.md`, « Decisions »).
Services: server, web, admin
Sensitive: yes (`server/migrations/**`, `server/src/admin/**`; personal data in a new table)
Structure: `server/src/windows/` (`phone.rs`, `waitlist.rs`, `routes.rs`), `server/src/email/windows.rs`,
`apps/web/src/pages/windows*.astro`, `apps/web/src/sections/windows/`, `apps/web/src/components/api.ts`,
`apps/admin/src/screens/Today.tsx`
Interfaces: `POST /v1/windows` (form `email`, `phone?`, `website` honeypot; no app version) → 303 to the site
(`/windows/merci`, or `/windows#adresse|telephone|plus-tard`); `GET /v1/windows/confirm|leave?token=` → a page with one
button that posts to the same path → 303 (`/windows/confirme`, `/windows#efface`, `/windows#lien`); `GET /v1/admin/stats`
gains `windows_waiting`; `SOUFFLE_SITE_URL` (default `https://trysouffle.com`); `SOUFFLE_SITE_API` at the site's build
(default `https://api.trysouffle.com`)
- [x] The form on `/windows`, without script: e-mail, phone « facultatif », one button, one promise, the privacy link; every
      « Windows, bientôt » and the question « Et Windows ? » lead there
- [x] Double opt-in: one e-mail with a link to confirm (24 hours), purged within 48 hours unconfirmed, 24 months at most
      confirmed; a link to leave in every e-mail deletes the row; the same answer whether the address was there or not
- [x] Strict input: the server's address type, phone of 6 to 20 digits kept as « + » and digits, honeypot, a small form
      only, per network and per mailbox limits, the day's e-mails shared with sign-in; never the address or phone in a log
- [x] « Aujourd’hui » shows how many confirmed; no list of addresses in the back office
- [x] `form-action 'self' https://api.trysouffle.com` on the site; one paragraph in the privacy notice
- [ ] Mathis: the API live at `api.trysouffle.com`, then the site deployed, for the form to work online
Verification: `cargo test` (form, refusals, honeypot, repeated address, links valid, reused and expired, leave, purge,
limits, logs), `cargo clippy`, `cargo sqlx prepare --check`; `bun --bun run test` in `apps/web` and `apps/admin`;
`apps/web/deploy/test.sh`; the form posted, confirmed and left in Chrome against the local API at 1728 and 390 px.

## Hypotheses
- None beyond those of the plans above.

## Out of scope
- Deploying by hand, buying a domain, paying for an account, merging (phase 5 only prepares the deploys; Mathis installs and
  approves them).

## Rollback
Revert the merge. Live correction and the Notetaker are off by default, the server is not called without an account.
