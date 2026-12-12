---
validated: no
branch: feature/server
services: server, macos
track: full
---

# server: Souffle works without any API key, with an account, a trial and a subscription

## Context
Today every user pastes their own ElevenLabs and Anthropic keys in the onboarding. Most people have neither, so
nobody outside Mathis can try Souffle (Mathis, 2026-12-12: « on demande une clé API, et la personne n'en a pas
forcément »). The chantier creates Souffle's own API in `server/` (reserved folder in AGENTS.md): accounts by magic
link, transcription and formatting relayed with Souffle's keys, a 15-day trial, then a subscription or the user's
own keys. The onboarding is rebuilt around signing in, and fills its three gaps (guided start without keys, choice of
the dictation key, an end screen showing ⌘K, Plume and the daily goal).

Estimated cost per user and month (2026-12-12, from Mathis's real usage: 111 dictations, 17.6 min of speech in a
day): about 1 $ for normal dictation, 3 $ for heavy use, plus about 5 $ for 10 h of Notetaker. To be confirmed during
exploration (ElevenLabs price).

## Decisions
- A Souffle server relays transcription and formatting with Souffle's keys; the app needs no key by default
  (Mathis, 2026-12-12).
- Written in Rust (Mathis, 2026-12-12).
- Hosted on Mathis's personal OVH VPS, not Clever Cloud: a personal project (Mathis, 2026-12-12).
- PostgreSQL on the VPS; Brevo sends the emails (Mathis, 2026-12-12, « reco »).
- Complete sign-in by magic link; libraries welcome to save time (Mathis, 2026-12-12).
- 15-day trial, then a subscription; after the trial, the user may instead bring their own keys, in advanced
  settings (Mathis, 2026-12-12).
- Phase order: server and sign-in first, then onboarding, then trial and quotas, Stripe last (Mathis, 2026-12-12).
- Admin statistics and a small back office for us (Mathis, 2026-12-12).
- No Apple Developer account until there are real users (Mathis, 2026-12-12).

## Hypotheses
- ElevenLabs realtime transcription can be opened by the app with a short-lived token issued by our server, so audio
  goes straight to ElevenLabs without our VPS in the path — to validate (exploration, ElevenLabs docs).
- Scribe v2 Realtime costs 0.22 $ per hour of session (third-party sources, after a cut from 0.39 $) — to validate
  (ElevenLabs pricing page).

## Phases
To be written by /plan, after exploration.

## Out of scope
- The Windows app and the public site (`apps/windows`, `apps/web`): they will use this API later.
- Apple Developer, notarisation and Sign in with Apple: later, with real users.

## Rollback
To be written with the phases. The app keeps working with the user's own keys at every step, so the server can be
switched off without breaking anyone.

## Open questions
- What is stored on the Mac and what on our server (dictation texts, history, meetings, dictionary, progress,
  statistics)? — recommended: to be analysed during exploration (Mathis, 2026-12-12: « à analyser »).
- Price of the subscription — recommended: decided after the trial costs are measured (Mathis).
