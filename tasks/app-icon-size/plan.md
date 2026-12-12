---
validated: yes (Mathis, 2026-12-12)
track: lean
branch: fix/app-icon-size
services: macos
---

# App icon on Apple's grid

## Context
In the Dock the Souffle icon looks larger than its neighbours: `LogoImage.appIcon` fills the whole canvas, while macOS icons draw their rounded tile at 824 of 1024 px, with a transparent margin and a soft shadow (Mathis's screenshot, 2026-12-12).

## Decisions
- Tile inset 100/1024 on each side, corner radius 0.225 of the tile, soft drop shadow under it; the mascot keeps its proportions relative to the tile (Mathis agreed to the fix, 2026-12-12).

## Phases

### Phase 1: the Souffle icon sits at the same size as the other Dock icons
Services: macos
Sensitive: no
Interfaces: none
- [ ] `LogoImage.appIcon` draws the tile on Apple's grid (inset, corner, shadow) and scales the mark to the tile.
Verification: `--render-iconset` then the 512 px icon reviewed next to a system icon (Finder) at the same size: same tile size and margin; `make build` passes.

## Hypotheses
- Apple's macOS icon template puts the tile at 824 × 824 in a 1024 canvas — validated (Mathis, 2026-12-12, by agreeing to the fix as described).

## Out of scope
- The menu bar icon and the mascot drawing.
