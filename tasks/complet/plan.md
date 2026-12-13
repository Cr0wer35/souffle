---
validated: no
branch: feature/souffle-complet
services: macos, server, design
track: full
---

# complet: everything left, in one merge request

## Context
Mathis, 2026-12-13: « continue sur toutes les phases », « tout dans une seule merge request », led by Claude with agents,
one big round of live tests when he is back. This branch holds live correction (#30), mute while dictating (#33), the
Notetaker (#32) and the server; their own plans stay the reference for their rules.

## Decisions
- One branch, one merge request; it replaces #30, #32 and #33. Mathis alone merges (Mathis, 2026-12-13).
- Réglages has one tab per module: Dictée, Correction, Réunions, Compte, Avancé. Asked by Mathis on 2026-12-13 (« bien
  structurer les réglages avec des onglets pour chaque module »), so built before the rest of phase 2. Live correction
  moves there from Plume: one setting, one place; Plume keeps words, shortcuts and tone (Claude, to confirm). Its look is approved (Mathis,
  2026-12-13: « Très bien pour le style des réglage »).
- Only workstreams whose own plan is already validated are coded while Mathis is away: `server` (validated 2026-12-12)
  and `notetaker`. The phases below and `tasks/web-fields/plan.md` wait for his explicit yes.
- Anything that needs a live Mac, a voice, an account or a payment is prepared as far as possible, then goes to
  `tests.md`: nothing is said to work before it has been seen working.

## Phases

### Phase 1: the corrections are right more often
Services: macos
Sensitive: no
Structure: `SouffleCore/LiveCorrection/CorrectionPrompt.swift`; a corpus in `apps/macos/scripts/live-correction/corpus/`
Interfaces: none
- [ ] A corpus of French lines as people type them (mails, chat, notes), with the expected correction, right lines included
- [ ] The prompt measured on it before and after, per kind of mistake, with the model used in the app
- [ ] Capital at the start of a sentence, final punctuation where the tone asks for it, French typography; a chat line
      keeps its tone
Verification: the table of results before and after is written here; no right line is changed.

### Phase 2: the menu bar menu is short, and every page looks like the same app
Services: macos, design
Sensitive: no
Structure: `Souffle/App/` (menu), `Souffle/Home/`, `Souffle/DesignSystem/`
Interfaces: none
- [x] Menu: at most seven lines; everything else in the window (asked again by Mathis on 2026-12-13: « pourquoi cela n'a pas changé »)
- [x] Réglages in tabs, one per module
- [ ] Every screen rendered at the minimum and at a large size, reviewed against the same list, differences fixed
Verification: `--render-screens` images reviewed; `make test`.

### Phase 3: Mathis tests everything in one round
Services: macos
Sensitive: no
Structure: `tasks/complet/tests.md`
Interfaces: none
- [ ] One list, in order, grouped by app to launch, each line with what to do and what to see
- [ ] One test build holding everything
Verification: Mathis goes through `tests.md`; the results are written in it.

## Hypotheses
- None beyond those of the plans above.

## Out of scope
- Deploying, buying a domain, paying for an account, merging.

## Rollback
Revert the merge. Live correction and the Notetaker are off by default, the server is not called without an account.
