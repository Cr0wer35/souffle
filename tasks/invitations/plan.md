---
validated: yes (Mathis, 2026-12-18)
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
- The page gets a sixth short script, which copies the code after `#` into the form; `apps/web/AGENTS.md` says so (Mathis, 2026-12-18).
- The friend gives his address on the page; Mathis never types it in the back office (Mathis, 2026-12-18).
- The words of the page and of both e-mails (`words.md`) are still drafts: Mathis validates the exact words before each merge.

## Proposed design (Claude, revised after the architect's review of 2026-12-18; validated with the plan)
- **No change in the Mac app.** On the page the friend gives the address he will sign in with. A short e-mail goes to it at once:
  « Mathis vous offre trois mois de Souffle : installez-le, puis connectez-vous avec cette adresse », with the install line. A mistyped
  address gets nothing, so the friend sees it and can give another one on the same page until the invitation is used.
- **At the first sign-in with that address** (or at once if the account already exists), in one atomic statement: `free_until =
  greatest(free_until, now() + 3 months)`, a line in `admin_actions` (« invitation », done by the admin who made it). Matched on the
  normalised mailbox (`Address::mailbox`), as the trial history is.
- **The link** is `trysouffle.com/invitation#<code>`: the code is after `#`, so it never reaches a server log; the static page copies it
  into a hidden field of its form. The code is a random token (`secret::random_token`); only its digest is stored.
- **The form** is a site form like « Souffle sur Windows » (`auth::site_form`: posted without script, honeypot, `FormLimits`, a 303 back
  to `/invitation#merci`, `#adresse`, `#plus-tard` or `#lien`). No CORS, no change to the site's CSP or Caddyfile.
- **Kept**: the address only as a keyed hash (`HistoryKey`, prefix `invitation:`), deleted once used or expired. « Pour qui » (a first
  name for Mathis) and the link to the account: twelve months after use or expiry, then the row goes. `account_id` is `ON DELETE SET
  NULL`: deleting an account never fails on it.
- **Expiry**: 30 days to accept from the day it is made; once accepted, 30 more days to sign in.
- **Access**: `Access::Friend` (wide limits, never unlimited). Invited friends share the testers' daily budget; when it is reached,
  the existing alert tells Mathis. A friend who pays or holds a lifetime offer keeps it.
- **The app shows nothing special** for a friend (`friend` reads as « other »): his access just works. The e-mails say the dates.
- **The back office now changes accounts** through invitations only: `apps/admin/AGENTS.md` says so.
- **Order**: phase 1 ships first (it changes nothing visible); phase 2 needs it online.

## Hypotheses
None open: a friend who signs in with another address gets nothing, and the e-mail sent to the typed address is how he learns it.

## Phases

### Phase 1: the server makes, accepts and applies an invitation
Services: server
Sensitive: yes
Structure: `src/auth/invitation.rs` (the table, make, accept, apply at sign-in, purge, end-of-access e-mail; inside `auth` because it
needs the address, the secrets and `HistoryKey`, and is applied by `open_session`); `src/auth/invitation_form.rs` (the site form);
admin routes in `src/admin/invitations.rs`, depending on `auth`.
Interfaces:
- `POST /v1/admin/invitations` `{for_whom}` → `{link, expires_at}` (admin only; the link shown once).
- `GET /v1/admin/invitations` → `[{id, for_whom, created_at, expires_at, accepted_at, used_at}]`.
- `POST /v1/invitations` (site form: `code`, `email`, honeypot) → 303 to `/invitation#merci|adresse|plus-tard|lien`.
- `HistoryKey::mac` (already public on main) with the prefix `invitation:`; `open_session` applies a waiting invitation in both branches (account found, made).
- [x] Migration `invitations` (digest, for_whom, made_by, created_at, expires_at, accepted_at, address hash, used_at, account_id `ON
      DELETE SET NULL`, end_warned_for); bounded text
- [x] Making and accepting, tests first: one use; 30 days to accept, 30 more to sign in; an unknown, used or expired code all give
      `#lien`; another address may be given until used; the e-mail to the typed address, counted by `FormLimits`
- [x] Applying, tests first: a new account and an existing one get three months from that day; a longer `free_until`, a subscription or
      a lifetime offer are kept; another address gets nothing; used once; two sign-ins at once apply it once; the `admin_actions` line;
      the account accepted while being created gets it (checked again after recording)
- [x] The e-mail a week before the end, only for access given by an invitation, once per end date (as `billing/renewal.rs`); the
      nightly purge (address hashes, then rows after twelve months)
- [x] `confidentialite.md` and the words of both e-mails: to Mathis before the merge — validated (Mathis, 2026-12-18)
Verification: `cargo test` passes with these cases; clippy and fmt clean; against a local server: make one by the admin route, post
the form with an address, sign in with it → `accounts.free_until` three months ahead and the `admin_actions` line in the database.

### Phase 2: the page the friend lands on, and the button in the back office
Services: web, admin
Sensitive: no
Structure: `apps/web/src/pages/invitation.astro` (static; a few lines of script copy the code from `#` into the form, and show the
states `#merci`, `#adresse`, `#plus-tard`, `#lien`); `apps/admin` « Personnes » gains « Inviter » and the list, with the shadcn
components already there.
Interfaces: phase 1's.
- [x] The page: who invites, three months offered, the address to give, then the install line and the short tour of Souffle from the
      home page; a link used or expired says so kindly and points to the normal trial. Mock-up first in the design canvas.
- [x] The words of the page go to Mathis before the merge — validated (Mathis, 2026-12-18)
- [x] Back office: « Inviter » with a first name, the link shown once with « Copier », the list with its states.
Verification: `bun --bun run test` in `apps/web` and `apps/admin`; the page drawn at phone and laptop widths and looked at; end to end
against a local server: invite from the back office, open the link, give an address, sign in by the API → three months.
Out of scope: inviting from the Mac app; invitations made by users themselves (sponsorship); showing the friend's dates in the app.

## Out of scope
Rewards for inviting, codes typed in the app, public promo codes.

## Rollback
The routes and the page can stay unused; `free_until` already given stays until its date, as with `support.sh free`.

## Open questions
None.
