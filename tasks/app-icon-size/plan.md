---
validated: yes (Mathis, 2026-12-12)
track: lean
branch: fix/app-icon-size
services: macos
---

# App icon on Apple's grid

## Context
In the Dock the Souffle icon looks larger than its neighbours (Mathis's screenshot, 2026-12-12). The bundled `AppIcon.icns` already keeps Apple's margin (`IconsetExporter`, tile at 80 % of the canvas), but `AppDelegate` replaces it at launch with `NSApp.applicationIconImage = LogoImage.appIcon()`, the tile drawn edge to edge.

## Decisions
- Drop the runtime override: the Dock shows the bundle's `AppIcon.icns`, one drawing for Finder and Dock (Mathis agreed to the fix, 2026-12-12; cause found after the first attempt, Claude for Mathis).

## Phases

### Phase 1: the Souffle icon sits at the same size as the other Dock icons
Services: macos
Sensitive: no
Interfaces: none
- [x] `AppDelegate` no longer sets `applicationIconImage`; the bundle icon (already on Apple's grid) is used.
Verification: `--render-iconset` 512 px icon next to Finder's (same tile size, reviewed); `make build` passes; live: relaunch, the Dock icon matches its neighbours.

## Hypotheses
- Apple's macOS icon template puts the tile at about 824 × 824 in a 1024 canvas — validated (Mathis, 2026-12-12, by agreeing to the fix as described).

## Tried and failed
- Insetting the tile inside `LogoImage.appIcon` (2026-12-12): the iconset exporter already adds the margin, so the Finder icon shrank to 67 %. Reverted; the cause was the runtime override.

## Out of scope
- The menu bar icon and the mascot drawing.
