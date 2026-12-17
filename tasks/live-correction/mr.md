## Live correction: Souffle corrects what you type, in French, without getting in the way

### Context
Souffle only corrected what you dictated. This chantier adds « Correction en direct »: after a pause in typing, the paragraph is read, mistakes are underlined, and one key applies the fix where it changed, in any app except password and secure fields.

### Changes
- **macos**:
  - Accept-key capture on its own thread (event tap armed only while a suggestion shows, lease and dead-man), never on the main thread.
  - Read of the focused field around the caret, Anthropic correction, a light suggestion card and a dotted lime underline.
  - Tab (or right ⌥) applies only the changed span. Bold and the caret are kept, one ⌘Z undoes, and the clipboard is restored.
  - Modes « Sur demande », « Discrète » (default) and « Suggestion ». « Automatique » is coded but hidden until the live checks pass.
  - A mode per app, « Jamais dans cette app », ignored words and kept words, and a step back after repeated refusals.
  - Plume › Correction, the menu bar entry and a new line in Confidentialité: « Le texte tapé, vers Anthropic », which says a paragraph typed after a dictation leaves whole.
  - Apply guards: a key, Tab, click or focus move cancels. Focus and secure input are re-checked before Cmd+V and before every selection write. The swallowed Tab is never replayed once Cmd+V has left.
  - Shared Anthropic client with the Notetaker (byte-identical in both PRs).
- Off by default; nothing runs until it is turned on in Plume.

### Tests
- Run: `./scripts/test.sh` → 0, 415 tests in 76 suites; `swift build --build-system native -c release` → 0.
- Reviews: three passes in a fresh context (`tasks/live-correction/review.md`). The last one returned ship: yes; its two majors and the replay risk were fixed after it, tests first.
- Not run: everything live. **Merge only after the grouped live checks with Mathis**:
  - stress protocol S0 to S8 (`plan.md`, Phase 1), results written under it;
  - matrix in Notes, Mail, Safari, TextEdit and Messages;
  - Tab to a password field: nothing pasted, the clipboard back, focus stays there;
  - typing without pause during accepts, including a fast Backspace;
  - ⌘Z in AZERTY;
  - 10 min in Notes.

### Rollout
Nothing special: the feature is off by default, with no migration. Merge before the Notetaker PR or after it: the shared client files are identical.

### Rollback
Turn the switch off in Plume, or revert the merge. Nothing stored needs undoing: ignored and kept words are erased with the history.

### Related merge requests
- Supersedes #23 (Tab capture), which this branch contains.
- The Notetaker PR shares the Anthropic client; either order works.
