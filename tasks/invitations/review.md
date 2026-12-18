# Review: invitations

## Review of 2026-12-18

Repos: server (apps/api), plus `apps/web/src/content/legal/confidentialite.md` · Diff: `git -C apps/api diff origin/main...HEAD` · Reviewer: Opus, fresh context. Scope: phase 1 (the site page and the back office came after and were not in this pass).

### critical
- none

### major
- `apps/api/src/auth/invitation.rs` (`apply`): one sign-in used every waiting invitation of a mailbox.
  Failure scenario: two links for Camille, the same address given on both → two `admin_actions` lines and two end notices.
  Checked in: `apply`, `ending`, `warn`. **Fixed** (b4cc7f52): giving an address retires any other invitation waiting for that
  mailbox; test `two_links_for_one_address_give_one_line_and_one_end_notice`, failing before the fix.

### minor
- `warn` claimed the end notice without re-checking the end it read. **Fixed**: the claim re-checks `free_until`, the block and
  payment.
- The form counted the e-mails of a mailbox before checking the code: junk codes used up a friend's three a day. **Fixed**: counted
  after a real code; test `codes_that_lead_nowhere_do_not_use_up_the_friends_e_mails`, failing before the fix.
- `apply_once_recorded`: its comment said the invitation waits for the next sign-in. **Fixed**: the way back is giving the address
  again on the page.
- No test deleted an account that used an invitation, and the log test did not cover the two routes. **Fixed**: test
  `an_account_that_used_an_invitation_can_still_be_deleted`; `http::tests::logs` posts both routes and checks the code and the
  address stay out.
- Kept as is: for an account that already exists, the three months are given when the address is given, before the e-mail; if
  the day's mails are spent or Brevo fails, the page says « Réessayez dans une heure » and a retry says the link has served. The
  access is there all the same; the friend sees it at his next look at the app.

### UNVERIFIED
- The site page and the back office button: checked by hand against a local api (link made, address given, e-mail printed,
  sign-in → `plan: friend`, `free_until` 90 days ahead, one `admin_actions` line), not by this reviewer.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes
