---
validated: yes
branch: fix/onboarding-behaviour
services: macos
track: lean
---

# onboarding-behaviour: the guided setup opens calmly and is only offered while something is missing

## Context
Mathis (2026-12-12): once the setup is done, the menu still offers "Configuration guidée…", and reopening it makes
everything move at once. Cause: on every opening the model jumped to the first pending step and flipped the
permission flags after the view was on screen, so the step slid in from the right while the checkmarks bounced and
the progress bar moved.

## Decisions
- The setup is offered (menu, Réglages) only while a permission or a key is missing, as « Terminer la
  configuration… » (Mathis, 2026-12-12).
- The screen is put in its real state before it shows, without animation; only changes made afterwards animate.
  Steps change with a fade and a slight rise instead of a slide from the right (Claude, 2026-12-12).

## Phases

### Phase 1: a calm, only-when-needed guided setup
Services: macos
Sensitive: no
Structure: no new file. `OnboardingModel.prepareForDisplay()`; `AppDelegate` as `NSMenuDelegate`.
Interfaces: `OnboardingModel.prepareForDisplay()` replaces setting `step` from the window controller.
- [x] Real state set before display, animations disabled for it.
- [x] Fade-and-rise step transition.
- [x] Menu item and Réglages button hidden once setup is complete.
Verification: `make build`; live: with everything granted, the menu has no setup item; revoke Accessibility,
the menu shows « Terminer la configuration… », and opening it shows the Accessibility step at once, nothing moving.
