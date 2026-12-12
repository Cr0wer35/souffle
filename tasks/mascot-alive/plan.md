---
validated: yes
branch: feature/mascot-alive
services: macos
track: lean
---

# mascot-alive: the cursor mascot lives where you see it, in the dictation pill

## Context
Mathis (2026-12-12): the mascot's animations are hardly seen; only Accueil shows it, and its idle motion is subtle.

## Decisions
- The pill shows a small mascot drawn natively (Canvas, not Lottie) so it follows the voice level frame by frame:
  listening = mouth opens with the voice; formatting = eyes look side to side; pasted = happy eyes and a hop, beside
  the check mark, after the paste (Claude, 2026-12-12).
- Reduced motion: the mascot stays still in every phase (Claude, 2026-12-12).
- The Accueil idle animation gains a look-around and a second blink (Claude, 2026-12-12).

## Phases

### Phase 1: a living mascot in the pill and on Accueil
Services: macos
Sensitive: no
Structure: `Pill/PillMascot.swift` (drawing only); `PillModel.insertedAt`; mascot idle in `packages/design/animations/generate.py`.
Interfaces: `PillMascot(model:)`.
- [x] Pill mascot: listening, formatting, pasted; reduced motion still.
- [x] Idle animation: look-around and a second blink.
Verification: `make build`; `--render-animations` frames reviewed; live: dictate and watch the pill.
