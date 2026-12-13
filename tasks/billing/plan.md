---
validated: no
branch: feature/billing
services: server, macos
track: full
---

# billing: after the trial, one click and Souffle keeps working

## Context
The `server` chantier ends on « Essai terminé » with two exits: being told when the subscription exists, or using one's own
keys. This one sells the subscription. Draft prepared while Mathis was away (2026-12-13); prices and fees read that day.

What it costs us, per person and month: about 1 $ in normal use, 3 $ in heavy use, 5 $ more with 10 h of meetings
(`tasks/server/plan.md`). What others charge:

| Product | Billed monthly | Billed yearly | Free part |
|---|---|---|---|
| [Wispr Flow Pro](https://wisprflow.ai/pricing) | 15 $ | 12 $ | Limited words per week |
| [Aqua Voice Pro](https://aquavoice.com/pricing) | 12 $ | 10 $ | 2,000 words |
| [Granola Business](https://www.granola.ai/pricing) (meetings) | 14 $ | not stated | 30 days of history |

## Two ways to be paid

| | Stripe as the seller ([Managed Payments](https://docs.stripe.com/payments/managed-payments)) | Us as the seller (Checkout + [Stripe Tax](https://stripe.com/en-fr/tax/pricing)) |
|---|---|---|
| VAT in each country, returns, invoices | Stripe, in 80+ countries | Us: rates computed by Stripe, returns are ours |
| Fee on a 9.90 € month, EEA card | 1.5 % + 0.25 € + 3.5 % + 0.7 % ≈ **0.81 €** | 1.5 % + 0.25 € + 0.5 % + 0.7 % ≈ **0.52 €** |
| What the customer sees | « Sold through Link », `LINK.COM*` on the statement | Souffle |
| Open to us | France and desktop software listed, after Stripe's review | Yes |

Recommended: **Managed Payments**. 0.30 € per customer and month buys every VAT return, invoice and dispute, for a
product run by one person. Moving to the other way later changes the Checkout call, not the app.

## Decisions
- Trial of 15 days without a card, then subscription or own keys (Mathis, 2026-12-12).

## Phases

### Phase 1: at the end of the trial, « S’abonner » opens a payment page and the app works again by itself
Services: server, macos
Sensitive: yes
Structure: `server/src/billing/` (`stripe.rs` calls and signature check, `events.rs` what each event changes, `routes.rs`);
migration `subscriptions` (account, Stripe customer and subscription ids, status, period end) and `stripe_events` (id, unique)
Interfaces: `POST /v1/billing/checkout {period}` → `{url}`; `POST /v1/billing/portal` → `{url}`; `POST /stripe/webhook`;
`GET /v1/me` gains `subscription: {status, renews_at, cancels_at}`
- [ ] Signature checked on the raw body before anything is read; each event applied once, in any order (tests first)
- [ ] Access is decided from our table, never from what the app or the return page says
- [ ] The app asks for the account again when it comes back to the front, and shows « Merci » once the server says so
Verification: in Stripe's test mode, a test card → the next dictation works; the same event sent twice, a late one and a
forged one change nothing.

### Phase 2: cancelling, a refused card and the yearly price work without writing to us
Services: server, macos
Sensitive: yes
Interfaces: none beyond phase 1
- [ ] Réglages › Compte: « Gérer mon abonnement » (Stripe's portal), next payment date, yearly offer
- [ ] Refused card: 7 days of grace, one quiet line in the window, then « Essai terminé »'s screen with its own words
- [ ] Cancelled: access until the end of the paid period; deleting the account cancels the subscription first
Verification: Stripe test clocks play one year: renewal, refused card, recovery, cancellation, account deletion.

### Phase 3: subscribers and income show in the numbers for us
Services: server
Sensitive: yes
Interfaces: `GET /v1/admin/stats` gains subscribers, income and margin per day
- [ ] Counts only, next to the costs already there
Verification: figures equal to Stripe's dashboard on the test data.

## Hypotheses
- Managed Payments accepts Souffle (Stripe reviews each account) — to validate (apply, it is free)
- A trial without a card stays ours: Stripe is called only to subscribe, so its own trial feature is not needed — to validate
- Stripe's 0.7 % for subscriptions comes on top of Managed Payments (the page says Billing is « separate ») — to validate

## Out of scope
- Teams, promo codes, App Store.

## Rollback
Switch the configuration off: « Essai terminé » shows its two current exits again; subscriptions are kept and refunded by hand.

## Open questions
1. Who sells: which company or status signs with Stripe? Nothing can be opened without it.
2. Price? Recommended: **9.90 € a month or 89 € a year, VAT included**: under Wispr Flow and Aqua, about 4.50 to 6.50 €
   left per month without meetings, close to zero for someone who records 10 h of meetings a month.
3. Meetings in the same price? Recommended: yes, with the limit of 3 h a day already in place, measured for two months.
4. A free part after the trial? Recommended: no, own keys already play that role.
5. Refund: 14 days, no question asked? Recommended: yes. Terms of sale and privacy notice have to be read by a lawyer.
