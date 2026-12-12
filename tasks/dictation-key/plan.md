---
validated: yes
branch: feature/dictation-key
services: macos
track: full
---

# dictation-key: Mathis chooses the key he holds to dictate; fn stays the default

## Context
Mathis (2026-12-12): the keyboard icon at the bottom of the sidebar is useless; the dictation key should be shown
there and be changeable, fn by default. Souffle never intercepts the keyboard (passive `NSEvent` monitors only, rule
since the freeze of 2026-12-11), so only keys that type nothing when held alone can be offered: a combination such as
⌃Space would also type its space in the app.

## Decisions
- Choices: fn (default), right ⌥, right ⌘. Right ⌃ is not offered: ⌃ is the command-mode modifier (key + ⌃)
  (Claude, 2026-12-12).
- Same gestures for every key: hold to talk, double-tap for hands-free, key + ⌃ for command mode; the left-side twin
  of a right-side key never triggers (Claude, 2026-12-12).
- Detection stays passive (`flagsChanged` on global and local monitors); right-side keys are told apart by their
  device-dependent flag bits (right ⌥ 0x40, right ⌘ 0x10) (Claude, 2026-12-12).
- Live correction's fallback gesture (right ⌥ tapped alone) must not be the dictation key: the live-correction plan
  takes the first of right ⌥ / right ⌘ that is not the dictation key (note for its Phase 1; not done here)
  (Claude, 2026-12-12).

## Hypotheses
- Device-dependent flag bits for right ⌥ (0x40) and right ⌘ (0x10) are present in `NSEvent.modifierFlags.rawValue` on
  flagsChanged with Apple and common third-party keyboards — to validate (Mathis, live, built-in keyboard first).

## Phases

### Phase 1: the dictation key is a setting, detected passively, and shown in the app
Services: macos
Sensitive: yes (Hotkey, fn state machine)
Structure: `SouffleCore/DictationKey.swift` (enum, label « fn » / « ⌥ droite » / « ⌘ droite », pure decoding of a
flagsChanged raw value into "the chosen key is down / ⌃ is down"); the fn state machine fed by that decoding instead
of reading fn directly (renamed only if the rename stays small); `Preferences.dictationKey`; Réglages section
« Touche de dictée » with three keycaps to pick from; onboarding Try step and pill hints read the label.
Interfaces: `DictationKey` (`fn`, `rightOption`, `rightCommand`), `DictationKey.label`,
`DictationKey.isDown(modifierRawValue:) -> Bool`, `Preferences.dictationKey`.
- [x] `DictationKey` with tests: each key down/up from raw flag values, left twin ignored, ⌃ detected with each key.
- [x] Monitor and state machine use the chosen key; switching the setting applies at once, no relaunch.
- [ ] Réglages « Touche de dictée » (keycaps, the chosen one highlighted) and every user-facing « fn » text reads the label.
Verification: `make test`; `--render-screens` (Réglages); live: choose right ⌥, hold it in Notes and dictate, double-tap
for hands-free, right ⌥ + ⌃ for a command; left ⌥ does nothing; back to fn.
