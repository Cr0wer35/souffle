---
validated: no
track: full
branch: feature/invitations
services: server, web, admin
---

# invitations: a friend gets three months of Souffle from Mathis

## Context
Mathis wants to ask friends who work on a Mac to try Souffle, case by case, by a message of his own (WhatsApp, SMS): « J'ai fait un
petit outil, c'est gratuit, c'est juste pour que tu testes ». He is not after money: three months of full access build a habit. Today the
only way is `support.sh free <address> <days> <reason>` on the VPS, after the friend has an account.

## Decisions (Mathis, 2026-12-18)
- A personal link, one per friend, made in the back office; Mathis sends it himself.
- The link opens a page of the public site made for the friend: who invites, the three months, what Souffle does, how to install.
- One use, valid 30 days.
- After the three months: the free offer, as after any trial; an e-mail a week before the end.
- A friend who already has an account (trial running or over) can be invited too.

## Proposed design (Claude, to validate with the plan)
- **No change in the Mac app.** On the page the friend gives the address he will sign in with; the invitation waits for it. At his
  first sign-in with that address (or at once if the account exists), `free_until` is set to three months from that day, with the
  reason « invitation ». It works with the 0.2.0 already online.
- **The link**: `trysouffle.com/invitation/<code>`, the code a random 128-bit token; only its hash is stored, like the sign-in links.
- **The address given on the page** is kept only as a keyed hash (`HistoryKey`, prefix `invitation:`), never in clear, until it is
  used or the invitation expires; then the hash goes too.
- **Access**: `Access::Friend` already exists (wide limits, never unlimited, the testers' daily budget of 10 $ for all of them). A friend
  who pays or holds a lifetime offer keeps it; three months never shorten a longer `free_until`.
- **Back office**: in « Personnes », a button « Inviter », a name to remember who it is for (kept in the back office only), the link
  shown once with « Copier », and the list of invitations: sent, opened, accepted, used, expired.

## Hypotheses
None open.

## Phases

### Phase 1: the server makes, accepts and applies an invitation
Services: server
Sensitive: yes
Structure: `src/invitations/` (`record.rs`: the table, make, accept, apply at sign-in, purge; `routes.rs`: the public and admin
routes); `auth` calls `invitations::apply` after a sign-in, in the same transaction; `admin` lists them.
Interfaces:
- `POST /v1/admin/invitations` `{for_whom}` → `{link, expires_at}` (admin only).
- `GET /v1/admin/invitations` → `[{id, for_whom, created_at, expires_at, opened_at, accepted_at, used_at}]`.
- `GET /v1/invitations/{code}` → 200 `{expires_at}` or 404 (gone, used or unknown: the same answer); marks it opened.
- `POST /v1/invitations/{code}` `{email}` → 202; the address must be valid; rate limited per network.
- [ ] Table `invitations` (one migration): code hash, for whom, made by, dates, keyed address hash, account id once used; bounded text
- [ ] Making and accepting, tests first: one use, 30 days, an unknown or used code says nothing more than « gone »
- [ ] Applying at sign-in, tests first: a new account and an existing one get three months from that day; a longer `free_until`, a
      subscription or a lifetime offer are kept; another address gets nothing; used once
- [ ] The e-mail a week before the end of a friend's access, and the nightly purge of what expired (address hashes included)
- [ ] `confidentialite.md`: what an invitation keeps, and for how long. The exact words go to Mathis.
Verification: `cargo test` passes with these cases; clippy and fmt clean; against a local server: make one, open it, accept it with an
address, sign in with it → `GET /v1/me` shows the friend's access until three months later.

### Phase 2: the page the friend lands on, and the button in the back office
Services: web, admin
Sensitive: no
Structure: `apps/web/src/pages/invitation.astro` (served for `/invitation/*` by the Caddyfile, the code read in the page); `apps/admin`
« Personnes » gains « Inviter » and the list (shadcn components already used there).
Interfaces: phase 1's.
- [ ] The page: who invites, three months offered, the address to give, then the install line and the short tour of Souffle from the
      home page; a link already used or expired says so kindly and points to the normal trial. Mock-up first in the design canvas.
- [ ] The words of the page go to Mathis before the PR is merged.
- [ ] Back office: « Inviter », the link shown once with « Copier », the list with its states.
Verification: `bun --bun run test` in `apps/web` and `apps/admin`; the page drawn on a phone and a laptop width and looked at; end to
end against a local server: invite from the back office, open the link, give an address, sign in from a test build or by the API.
Out of scope: inviting from the Mac app; invitations made by users themselves (sponsorship).

## Out of scope
Rewards for inviting, codes typed in the app, public promo codes.

## Rollback
The routes and the page can stay unused; `free_until` already given stays until its date, as with `support.sh free`.

## Open questions
None.
