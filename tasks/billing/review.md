# Review: billing

Private: never pushed to the public repo (see the branch's publishing notes).

## Review of 2026-12-14 (Opus, fresh context, from `ada3967`)

Read: the code and Stripe's public docs (2026-11-18.endive). No test run, no call to Stripe.

| # | Severity | Finding |
|---|---|---|
| C1 | critical | After a refused card and its 7 grace days, the person can neither pay again (409 « déjà payé », false) nor change their card from the app: `past_due` still counts in `checkout`, the app shows nothing |
| M1 | major | Two pages opened at the same moment can both be paid: two subscriptions, the second never stopped. The test hid it behind a third checkout |
| M2 | major | A page opened while the account is being deleted stays payable: a subscription without an account |
| M3 | major | `customer_of` holds a transaction and the account's row during an HTTP call of up to 10 s: ten first visits take the whole pool, nobody can dictate |
| M4 | major | A bank dispute (`charge.disputed`) is never read: 199 € taken back, access kept for good |
| M5 | major | A Stripe key without the webhook secret sells and gives nothing; nothing reads Stripe again when events are lost |
| M6 | major | Without a key (the plan's rollback), an account that once opened a payment page cannot be deleted |
| m1 | minor | The refund comes before the cancellation: a refund refused for good leaves the subscription running |
| m2 | minor | A reading overtaken by a newer one does not act, and the newer one may have failed |
| m3 | minor | A refunded place comes back, against « the offer closes for good » |
| m4 | minor | Nothing about payments after a restore |
| m5 | minor | Stripe's retry settings are written nowhere |
| m6 | minor | No Stripe secret mounted on the VPS |
| m7 | minor | The lifetime payment makes no invoice, RUNNING.md and the notice say it does |
| m8 | minor | Back from the portal after an abandoned lifetime page: « pas encore confirmé » |
| m9 | minor | A note stays in Réglages › Compte |
| m10 | minor | « Rien n’a été supprimé » when the subscription may already be stopped |
| m11 | minor | « Votre essai est fini » for a former subscriber |

Sound: signature, places under a lock, order of the readings, order of the accesses, a returning account, secrets and logs.
Unverified: everything against the real Stripe test mode.

VERDICT: ship: no
Ship allowed: no

## After the fixes (2026-12-14)

C1, M1 to M6 and m1 to m11 fixed in `add0192`. Second review, Opus, fresh context, on `5924524..add0192`: **ship: yes in test
mode**, four majors to close before any live key. State of its findings:

| # | Severity | Finding | State |
|---|---|---|---|
| 1 | major | A subscription given back by hand or taken back by the bank kept its access and was charged again | Fixed: the last payment is read too; given back → access and subscription end; dispute open or lost → access ends, won → back |
| 2 | major | « Back » let Stripe go on taking money | Guide: pause or cancel first |
| 3 | major | Linking a customer by hand after a restore could stop and refund a paying account | Guide: links an existing account only, says what each answer means; `support.sh find` shows the id |
| 4 | major | Changing Stripe account (test to live) blocked whoever opened a payment page before | Guide: empty `customers` at that moment, never otherwise |
| 5 | minor | A cancellation refused by Stripe counted as done | Fixed: only « not found » does |
| 6 | minor | Refunds given to who used their days; none for a payment after the lifetime offer | Fixed |
| 7 | minor | A failed nightly reading was only a log | Fixed: one e-mail a day |
| 8 | minor | « Rien n’a été supprimé » after the grace days | Fixed |
| 9 | minor | « Votre essai est fini » to a former subscriber on a new Mac | Accepted: it is true, and rare |
| 10 | minor | Gaps in the guide and in `stripe-setup.sh` | Fixed |

Tests: each fix in the server has one that failed before. The stand-in now answers an id where an object was not asked for, so a
missing `expand` fails too.

Still to prove against the real Stripe test mode: that a new card takes the unpaid invoice at once, and what Stripe answers when
a subscription already cancelled is cancelled again (404 expected; anything else is asked again, never lost).
