# Security

## Reporting a vulnerability

Please do not open a public issue. Report it privately through GitHub:
[Security › Report a vulnerability](https://github.com/Cr0wer35/souffle/security/advisories/new).

Say what is affected (the Mac app, the API, the site or the back office), how to reproduce it, and what an attacker
gains. We aim to answer within a week. Once a fix is out, the advisory is published, with your name if you wish.

## Scope

- The Mac app (`apps/macos`), the API (`apps/api`), the public site (`apps/web`), the back office (`apps/admin`), and how
  they are deployed (`deploy/`, `.github/workflows`).
- Out of scope: the services Souffle relies on (ElevenLabs, Anthropic, Brevo, Stripe, GitHub), unless Souffle uses them
  wrongly; denial of service by volume; reports produced by a scanner and not checked by hand.

Please do not access, change or delete data that is not yours, and stop at the first proof.
