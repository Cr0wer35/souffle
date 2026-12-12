---
validated: yes
branch: fix/privacy-safety
services: macos
track: lean
---

# privacy-safety: nothing is erased on a single click, and the privacy page reads clearly

## Context
Mathis (2026-12-12) turned off « Garder l'historique des dictées » and lost every kept dictation: the toggle erased
the history at once, with no confirmation, and no backup existed. He also found the privacy page hard to read.
Reading the code showed a second risk: an unreadable history.json was silently overwritten by the next dictation.

## Decisions
- Turning history or texts off erases nothing; erasing is a separate action, always confirmed, saying what is lost
  (with the count) and what is kept. Turning history off asks: stop only, or stop and erase (Mathis, 2026-12-12).
- An unreadable history file is moved aside (`history.unreadable-<time>.json`), never overwritten (Claude, 2026-12-12).
- The privacy page follows the Réglages layout: what goes online, your data on this Mac (one action per line), the
  password-field promise (Claude, 2026-12-12).

## Phases

### Phase 1: confirmed erasing and a clear privacy page
Services: macos
Sensitive: yes (personal data on disk)
Structure: `Home/Privacy/PrivacyPrompt.swift` (what each confirmation says), `Home/Privacy/PrivacyPane.swift`
(page + confirmations); `HistoryStore` loses its automatic erasing.
Interfaces: `HistoryStore.eraseTexts()` public, `HistoryStore.textCount`; `HomeModel.privacyPrompt`.
- [x] Toggles never erase; erasing confirmed; unreadable file kept aside.
- [x] Privacy page rebuilt on the Réglages components; rendered.
Verification: `make build`; `--render-screens` (home-privacy-content); live: turn history off, choose « Arrêter,
garder » — the history is still there; « Effacer… » asks before erasing.
