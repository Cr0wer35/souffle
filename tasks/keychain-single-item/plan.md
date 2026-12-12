---
validated: yes
branch: feature/keychain-single-item
services: macos
track: full
---

# keychain-single-item: one Keychain prompt instead of two, and the roadmap after the night of 2026-12-11

## Context
Souffle keeps two API keys (ElevenLabs, Anthropic) in two Keychain items. When the app's signature changes (an
ad-hoc build, a friend's update), macOS asks once per item: two prompts in a row, the first thing a user sees.
Roadmap step 1 asks for one prompt. Mathis validated this chantier on 2026-12-12 ("point 1, oui").

## Decisions
- Both keys live in one generic-password item (service `com.cr0wer35.souffle`, account `api-keys`), its data a
  small JSON object keyed by the existing key names (Claude, 2026-12-12).
- Migration on the first read: if the new item is missing, the two legacy items are read (the last two prompts),
  written as one item, then deleted. A failed write keeps the legacy items untouched (Claude, 2026-12-12).
- Encoding and merging of the keys are pure and tested in `SouffleCore` (credentials are a sensitive file);
  the Keychain calls stay in `Credentials` (Claude, 2026-12-12).
- Roadmap: sharing publicly (Developer ID, Sparkle, public site) waits until a Rust API, a Windows app and
  sovereign models exist (Mathis, 2026-12-12).

## Phases

### Phase 1: one Keychain prompt for both keys
Services: macos
Sensitive: yes (Credentials)
Structure: `SouffleCore/APIKeyBundle.swift` (pure: decode, encode, set one key); `Credentials` reads and writes the
bundle item, migrates the legacy items once.
Interfaces: `APIKeyBundle(data:)`, `APIKeyBundle.data`, `APIKeyBundle.setting(_:for:)`, `APIKeyBundle[_:]`.
`Credentials.get/set/isComplete/preload` unchanged for callers.
- [x] `APIKeyBundle` with tests: round trip, an empty value removes the key, unreadable data is refused, unknown
  keys are kept.
- [x] `Credentials` on the bundle, with the one-time migration of the legacy items.
Verification: `make test`; live: after a rebuild signed ad hoc, opening Souffle shows a single Keychain prompt,
and both keys still work (one dictation).

### Phase 2: the roadmap after the night of 2026-12-11
Services: none
Sensitive: no
Structure: no new code
Interfaces: none
- [x] `docs/roadmap.md`: steps 0 to 2 done, step 5 deferred behind the Rust API, the Windows app and sovereign
  models.
Verification: read `docs/roadmap.md`.

## Out of scope
- Moving to a Developer ID signature (roadmap step 5).

## Rollback
Revert the PR. The keys then sit in the new item only: re-enter them once in Réglages.
