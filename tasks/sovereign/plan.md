---
validated: no
branch: feature/sovereign
services: server, macos
track: full
---

# sovereign: voice and text stay in Europe, when the quality is there

## Context
Roadmap, step 5: « souverain » is said only once it is true. Draft prepared while Mathis was away; pages read 2026-12-13.
Nothing here has been measured on Mathis's voice: these are the providers' own words.

| | Today | European candidate | Second candidate |
|---|---|---|---|
| Voice → text | ElevenLabs Scribe, 0.22 $/h; EU data only on [Enterprise](https://elevenlabs.io/blog/introducing-european-data-residency) | [Gladia Solaria-3](https://www.gladia.io/europe): live sessions processed by default at OVHcloud, Gravelines; [0.35 €/h](https://www.gladia.io/pricing.md); own vocabulary included; bought by OVH Groupe, announced 2026-07-31 | [Voxtral Realtime 3](https://docs.mistral.ai/models/voxtral-mini-transcribe-realtime-3-0) (Mistral): 0.008 $/min = 0.48 $/h, « sub-500ms », preview; no own vocabulary announced live |
| Text → well written | Claude Haiku 5.5, 0.10/0.50 $ per MTok | [Mistral Small 4](https://docs.mistral.ai/inference/pricing), 0.15/0.60 $, EU endpoint +10 % | none yet |
| Meetings: who speaks | Included | Gladia: 0.11 €/h more, by a third party that « may process data in the US » | Not announced live |

First reading: Gladia then Mistral Small is the pair to beat. The dictation cost goes up by about 60 %, which is cents per
person. Meetings cannot be called sovereign with that speaker separation.

## Decisions
- The European path is wanted: « conçu en France » and simplicity are what sets Souffle apart (Mathis, 2026-12-14).
- Providers are not named on everyday screens, only where a contract asks for it (Mathis, 2026-12-14;
  `docs/research/transcription-settings.md`).
- European or French hosting is never claimed before it is true for every step (AGENTS.md).

## Phases

### Phase 1: we know, on real French dictations, what is lost and what is won
Services: macos
Sensitive: no
Structure: `apps/macos/scripts/benchmark/`: the same recordings sent to each provider, results in one table
Interfaces: none
- [ ] 60 sentences read by Mathis for this purpose (names, figures, half-sentences, noise, 2 to 40 s), with their right text
- [ ] For each provider: words wrong, names wrong, time from the last sound to the final text
- [ ] For each text model, on the same raw texts: mistakes left, meaning changed, time; Claude and Mistral read blind
Verification: the table is written here, with a clear yes or no per step.

### Phase 2: the server can use either provider, and switches without a new app
Services: server, macos
Sensitive: yes
Structure: the app's `Transcriber` and `ClaudeFormatter` seams; the server says which provider a session uses
Interfaces: `POST /v1/transcription/token` gains `provider` and `url`; text route with a neutral body instead of Anthropic's
- [ ] One live session type per provider behind the same protocol; quotas priced per provider
- [ ] Fallback when a provider is down: announced in Confidentialité, or refused by the « Europe seulement » switch
Verification: ten dictations on each provider, switched on the server between two of them.

### Phase 3: « Vos mots restent en Europe » is true, and shown
Services: macos, server
Sensitive: yes
Interfaces: none
- [ ] Contracts signed and read (EU-only processing in writing, data not kept, not used for training)
- [ ] Confidentialité, onboarding and site say exactly what is true, meetings apart
Verification: each sentence has its proof (contract clause or page) listed here.

## Hypotheses
- Solaria-3 equals Scribe on French dictation, own vocabulary included — to validate (phase 1)
- Mistral Small 4 keeps the meaning and the typography as Haiku does, in under 600 ms — to validate (phase 1)
- Gladia gives short-lived tokens, so the voice never crosses our server — to validate (phase 1, docs)
- Keeping no data at all needs Gladia's Pro plan: price unknown — to validate (ask them)

## Out of scope
- Transcription on the Mac itself: a good idea for later (free, offline), measured apart.

## Rollback
The provider is a server setting: back to today's in one restart.

## Open questions
1. Before or after the first paying users? Recommended: **phase 1 now, it takes a day** and decides the message of the
   launch; phases 2 and 3 after `server` runs.
2. Europe by default, or as a choice? Recommended: by default if phase 1 says equal, otherwise a switch.
