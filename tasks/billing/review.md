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
