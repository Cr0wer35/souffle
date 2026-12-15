# Review: site, phases 4 and 5

## Review of 2026-12-15

Reviewer in a fresh context (Opus), read-only, diff from the parent of « Every button of the site leads somewhere… » to
dd125b6, the real `Caddyfile` replayed in throwaway containers, alone and behind Traefik 3.6. Verdict at the time: `ship: no`,
max severity critical. What was found, and what became of it:

| # | Severity | Finding | Now |
|---|---|---|---|
| 1 | critical | `redir /{re.page.1}` built the address from the request: `/%5Cevil.com/` and `/%09/evil.com/` sent the browser to another site | Fixed: only `[a-z0-9/.-]`, a letter or digit first; five such addresses checked by `deploy/test.sh`, seen red first |
| 2 | major | `ship.sh` wrote the new tag before the container was proven: a failed start lost the tag to go back to | Fixed: an image that does not start is taken back by `ship.sh`, which says so; `server/deploy/ship.sh` prints the running tag before it changes |
| 3 | major | A 404 under `/_astro/` kept `immutable` for a year; a lost installer answered HTML typed as a disk image | Fixed with the `file` matcher, here and in `Caddyfile.admin`; both checked by `deploy/test.sh` |
| 4 | major | Privacy: « 500 caractères autour du curseur » (500 each side) | Fixed, in the page and in the app |
| 5 | major | Privacy: the app's name, the shortcut triggers, the random id sent to the AI service, the correction key on a selection, were not said | Fixed |
| 6 | major | Conditions: the trial's daily limits and the shared budgets were not said | Fixed |
| 7 | major | Conditions: the free plan's meetings are per week; the shared budget can stop it | Fixed |
| 8 | major | Conditions: the paid plans have other ceilings than the two named | Fixed, in words, without the numbers that change with the configuration |
| 9 | major | Privacy: the random id stays with the fingerprint and in the request log | Fixed |
| 10 | major | Privacy: support notes and the kind and outcome of each use were left out | Fixed |
| 11 | major | Privacy: « tout effacer, page Confidentialité » was false for the dictionary and the settings | Fixed |
| — | minor | Backups « 14 jours »: the 14 newest stay whatever their age | « environ 14 jours » |
| — | minor | « ni vos textes » against the reported dictations | Fixed |
| — | minor | With one's own keys, texts do not pass through our server | Said |
| — | minor | « Vous recevez un reçu » rested on nothing | Removed |
| — | minor | Deleting the account ends the subscription without refund | Said in both pages |
| — | minor | `SendLink`: a second tap rejects with `InvalidStateError` | Treated as a cancel |
| — | minor | `Opening`: `startsWith(origin)` accepted `…fr.evil.com` | Origins compared |
| — | minor | Service named `web` on Coolify's shared network | `souffle-web` |
| — | minor | Ignored files in `public/` would be published | `image.sh` refuses any hidden file |
| — | minor | `caddy:2` without `--pull` | `--pull` |
| — | minor | `SouffleSite.swift` comment, address written three times | Comments say where the three copies are |
| — | TermsLine | Nothing linked the privacy page | « Vos données : confidentialité. » under the e-mail field |

Not done: the site on a real iPhone (sharing sheet, Safari's prompt for a download that starts by itself);
`docker network inspect coolify` on the VPS for a service named `souffle-web` (unlikely); the legal wording itself, for a lawyer.

A second review was not run on these fixes: `deploy/test.sh` and `npm test` pass, and the failed-start path of `ship.sh` was
played on a pretend VPS on this Mac: a broken image refused, the previous tag running again, `.env` back as it was.

VERDICT: ship: no (second review of the fixes pending; then the passages marked, and a lawyer)
Ship allowed: no

## Review of 2026-12-15, second pass

Fresh reviewer (Opus) on `42bb818^..d73e8f8`, `deploy/test.sh` run once and 34 more addresses tried by hand: no address
leaves the site, no loop, no header lost on a 200. `ship: yes`, max severity major. Its findings, and what became of them:

| Severity | Finding | Now |
|---|---|---|
| major | « Supprimer l’app efface le reste » is false: preferences, `souffle.db` and the Keychain stay | Says they stay |
| major | The free plan named only its minutes, not its text and connection ceilings | Named |
| minor | The budget note read as one pool for all, and split the list of offers | One budget per group, after the list |
| minor | A failed start caused by the new `compose.yaml` was not taken back | The previous `compose.yaml` is kept and put back; replayed on the pretend VPS: a broken image refused, `.env` and `compose.yaml` back, the previous tag running |
| minor | The app's privacy page did not name the random id sent with texts | Named |
| minor | The terms line wrapped badly at 440 pt | One sentence that wraps as a sentence; rendered |

VERDICT: ship: yes (the site may go online hidden from search engines; opening it to all waits for the marked passages and a lawyer)
Ship allowed: yes
