---
validated: yes (Mathis, 2026-12-14)
branch: feature/billing
services: server, macos
track: full
---

# billing: free to keep, paid to use without counting

## Context
After the trial, `server` offers two exits: waiting, or one's own keys. This chantier adds the two that make Souffle live:
a free part that stays useful, and a subscription. Prices of others read 2026-12-14.

| | Monthly | Yearly | Once | Free part |
|---|---|---|---|---|
| **Souffle** | **8.99 €** | **84.99 €** | **199 €, 100 places** | 1,000 words and 30 min of meetings a week |
| Wispr Flow Pro | 15 $ | 144 $ | no | limited words a week |
| Superwhisper | 8.49 $ | 84.99 $ | 249.99 $ | limited |
| Aqua Voice Pro | 12 $ | 120 $ | no | 2,000 words |
| VoiceInk (open source) | no | no | 25 to 49 $ | build it yourself |

What people pay for, the code being open: no key to open and no bill to watch, the same account on every device, updates
signed and installed, support. Whoever wants the code and their own keys has everything, free.

### What one person costs us, per month (estimates from list prices, to replace by `usage_events`)

| | Voice | Text | Total |
|---|---|---|---|
| Free, dictation only (1,000 words a week) | 0.11 $ | under 0.20 $ | **about 0.30 $** |
| Free, the 30 min of meetings used every week | 0.95 $ | 0.25 $ | **1.20 $ more**, 2.10 $ with the second reading |
| Subscriber, normal / heavy | | | 1 $ / 3 $ |
| Subscriber, 10 h of meetings | | | about 8 $ |

Free meetings cost four times free dictation. At a 3 % conversion, 100 free people using all of them cost about 120 $ and
bring three subscribers, about 25 €. Hence the two safeguards below: no second reading on the free part, and a daily budget
for everyone who does not pay.

## Decisions
- 15 days with everything, no card, then the free part: 1,000 words and 30 min of meetings **a week** (Mathis, 2026-12-14).
- 8.99 € a month, 84.99 € a year (Mathis, 2026-12-14).
- Launch offer: 199 € once, 100 places, the same limits of use as the subscription (Mathis, 2026-12-14).
- The seller is Mathis's own business, under the French VAT exemption (Mathis, 2026-12-14).
- The 30 free minutes of meetings a week stay, their cost known (Mathis, 2026-12-14).
- Money back within 14 days, lifetime included; the 100 places gone, the offer closes for good (Mathis, 2026-12-14).
- One's own keys leave the welcome page; they stay under Réglages › Avancé, free, without support (Mathis, 2026-12-14).
- After the trial, some friction and a direct way to pay: subscription or lifetime, from inside the app (Mathis, 2026-12-14).
- The server counts; the app only shows (AGENTS of `server`, 2026-12-12).

Accepted, to confirm:
- **Sold directly with Stripe Checkout**, not through Managed Payments: under the exemption there is no VAT to declare, so its
  3.5 % buys little today. Reconsidered before either threshold (VAT exemption; 10,000 € a year of sales to consumers in other
  EU countries). An accountant confirms both, and the wording of the invoices.
- **Words are counted as seconds of speech**: the server never sees the dictated text. 1,000 words = 8 min. The app says
  « environ 1 000 mots ».
- **The week is the seven days that follow the first use**, so nobody waits for a Monday.
- Free meetings have no second reading.
- A lifetime place is taken when the payment succeeds, not when the page opens; the 101st payment is refunded at once.

## Phases

### Phase 1: after the trial, Souffle keeps working, a little
Services: server, macos
Sensitive: yes
Structure: `usage::access::Access::of`, already the one pure function that decides, gains the free part; no second module beside it
Interfaces: `GET /v1/me` and the sign-in answer `plan: trial|free|friend|blocked` (`subscriber`, `lifetime` with phase 2) and
`free_week: {words_left, meeting_seconds_left, resets_at}`, null outside the free part, `resets_at` null before the first use. Refusal:
402 `weekly_limit_reached` with `resets_at`. What nothing read is gone: `today`, `limits`, `trial_days_left`, the code `trial_over`
Choices: texts have a week of their own (0.15 $), otherwise live correction would never stop; the free part has its own daily
budget (10 $), so it never shuts out somebody trying Souffle; a deleted account finds its week again for seven days; no second
reading of meetings exists yet (`tasks/meeting-transcript`): the phase that adds it refuses it here
- [x] The access function and its table of cases, before any route uses it
- [x] Weekly window for dictation and for meetings; a dictation started under the limit ends normally
- [x] Daily budget for everyone who does not pay; reached: « Revenez demain », never for subscribers
- [x] The app: what is left this week in Réglages › Compte, one quiet line at 80 %, the end-of-trial screen rewritten
Verification: `cargo test` covers the table; an account whose trial ended yesterday dictates 8 min, is refused with the day it
comes back, then dictates again the day after `resets_at`.

### Phase 2: « S’abonner » opens a payment page and the limit disappears by itself
Services: server, macos
Sensitive: yes
Structure: `server/src/billing/` (layout in `server/AGENTS.md`); migration `customers`, one row per Stripe customer holding what
Stripe said last, instead of one row per subscription: written over whole at each reading, there is nothing to reconcile
Interfaces: `GET /v1/billing` → `{is_open, lifetime_left, subscription: null | {offer, state: active|ending|card_refused,
ends_at}}`; `POST /v1/billing/checkout {offer: month|year|lifetime}` → `{url}`, or 409 `already_paid`, `card_refused`, `offer_closed`;
`POST /v1/billing/portal` → `{url}`; `POST /stripe/webhook`, outside `/v1`; `souffle://billing` opens the app again
Choices: a subscriber has the limits of a friend (4 h of dictation and 8 h of meetings a day), never unlimited; three days of
slack when a renewal is announced late; the random id stays on the customer after its account is deleted, so that a lifetime
payment is found again by who comes back; a live key is refused at start
After the review of 2026-12-14: one payment page at a time per account, held in memory (`billing::turns`, one api process); never
two subscriptions, the second is stopped and paid back; everybody is read again at Stripe each night and at each start, so a lost
event costs a day at most; cards only, Apple Pay and Google Pay included
- [x] Signature checked on the raw body before anything is read
- [x] A webhook says « something changed »: the truth is read again at Stripe. Late, doubled or out of order, the result is the
      same, and no table of events is needed
- [x] The sheet « trial over » (canvas, section 16): the time saved on this Mac, the three offers, the yearly one chosen, then Stripe.
      Under 10 minutes saved, it says « Votre essai est fini. » instead. Shown once when the trial ends, then each time the
      weekly part is used up; never during a dictation
- [x] On the free part, a card stays in the side bar: what is left this week, and the way to the offers
- [x] Staying free is always one visible click: friction, never a trap
- [x] Access never comes from the app nor from the return page
- [x] Back in the app, the account is read again; « Merci » once the server says so
Checked so far against a stand-in for Stripe only (`server/src/http/tests/`); the line below waits for Mathis's test keys.
Verification: Stripe test mode, a test card → the next dictation has no limit; the same event twice, a late one and a forged one
change nothing.

### Phase 3: cancelling, a refused card, the launch offer and leaving work without writing to us
Services: server, macos
Sensitive: yes
Interfaces: none beyond phase 2
Done on the server with phase 2, in the same files; what is left is in the app
- [x] « Gérer mon abonnement » (Stripe's portal): card, invoices, month to year, cancel
- [x] Refused card: 7 days of grace, one quiet line, then the free part. Cancelled: access until the paid date
- [x] Lifetime: places left shown as they are, the offer hidden once they are gone; a subscriber who takes it has the subscription cancelled
- [x] Refused for more than 7 days: back on the free part, the app still says « Changer de carte », and the lifetime offer stays open
- [x] A bank dispute takes the access back while it is open or once lost; won, or a mere question of the bank, it stays (default, to
      confirm). A whole refund made by hand ends the access and stops the subscription. A lifetime place given back is never sold again
- [x] Deleting the account cancels at Stripe first; if Stripe does not answer, nothing is deleted and the app says so
Checked so far against the same stand-in; the line below waits for Mathis's test keys.
Verification: Stripe test clocks play a year: renewal, refused card, recovery, cancellation, deletion; two people paying the
100th place at the same time → one place, one refund.

### Phase 4: we see what comes in and what it costs
Services: server
Sensitive: yes
Interfaces: `GET /v1/admin/stats` gains `paying` (who pays now, what renews each month, what was paid once) and `cost_by_access`,
shown on « Aujourd’hui » of the back office
- [x] Counts only, no name, no address
Verification: equal to Stripe's dashboard on the test data.

## Before the first real payment (not code)
- The server is live, its review says `ship: yes`, and providers have their own hard caps.
- Terms of sale, privacy notice and legal notice written, then read by a professional. Consumers have 14 days to withdraw.
- Stripe account opened by Mathis, the only one to see its live keys. Done 2026-12-14: an account « Souffle » apart from the others,
  its test environment set (product, three prices, portal, retries, disputes, branding: the list is in `server/deploy/RUNNING.md`).
- The same settings made again on the live account, the yearly renewal announced by e-mail as French law asks (to check).
- **Two buttons the law asks for on the site, reachable without an account, code not written** (read on 2026-12-14, to be confirmed by a
  lawyer): « Résilier votre contrat » (name, e-mail, contract, date, then a summary, « Notification de la résiliation » and an
  e-mail that confirms it), and since 2026-06-19 « Renoncer au contrat ici » during the 14 days (the same shape). Sources:
  https://entreprendre.service-public.gouv.fr/vosdroits/F37351 and
  https://entreprendre.service-public.gouv.fr/vosdroits/F23455. Proposed: one page `/resilier`, which sends a link by e-mail so that nobody
  can end the contract of somebody else, then the existing cancellation. One more phase here, for Mathis to validate.

## Hypotheses
- 140 words a minute is a fair rate for dictated French — to validate (Mathis's own history, counts only)
- The exemption thresholds and the rule on sales to other EU countries are as described — to validate (accountant)
- Stripe Checkout, portal and test clocks cover phases 2 and 3 without a page of ours — to validate (phase 2)

## Out of scope
- Teams, promo codes, App Store, back office screens (`tasks/feedback/plan.md`).

## Rollback
Configuration off: everyone falls back on the free part; subscriptions are kept, then refunded by hand.

## Open questions
None.
