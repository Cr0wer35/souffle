---
validated: yes
branch: feature/made-in-france
services: macos
track: lean
---

# made-in-france: « Conçu en France », shown twice and no more

## Context
Mathis (2026-12-12) liked the « Conçu en France » badge with the small flag from the design board, but not everywhere.

## Decisions
- Two places only: the end of Réglages (with the version) and the onboarding sidebar. The flag stays small; lime
  stays the brand colour. The claim is true; "hébergé en France" is never written (Mathis, 2026-12-12).

## Phases

### Phase 1: the badge
Services: macos
Sensitive: no
Structure: `Brand/MadeInFranceBadge.swift`.
Interfaces: `MadeInFranceBadge()`.
- [x] Badge view; end of Réglages with the version; onboarding sidebar.
Verification: `make build`; `--render-screens` (Réglages, onboarding).
