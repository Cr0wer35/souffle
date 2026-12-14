---
validated: no
branch: feature/windows
services: windows
track: full
---

# windows: dictation on Windows, with the same account

## Context
Roadmap, step 5: `apps/windows/` in Tauri (Rust core, web interface on `packages/design`). Draft prepared while Mathis was
away, 2026-12-13. It starts after `server`: a Windows user signs in, so no key is ever pasted there.

What cannot be shared with the Mac app: key, context, paste, sound. What can: the server, the prompts, the tokens, the
Lottie files, the test cases of the typography and of the state machine.

## Decisions
- Tauri, native Windows hooks (Mathis, 2026-12-12). The Mac app stays native Swift.

## Phases

### Phase 1: hold a key, speak, release: the text lands in Notepad, Word, Chrome and Outlook
Services: windows
Sensitive: yes
Structure: `apps/windows/src-tauri/src/{hotkey,audio,transcription,context,insertion}/`, pure rules in `apps/windows/core/`
Interfaces: the server's `/v1`
- [ ] Key watched on its own thread that hands over and returns at once, as
      [Microsoft asks](https://learn.microsoft.com/en-us/windows/win32/winmsg/lowlevelkeyboardproc): a slow hook slows every
      keyboard of the machine (same lesson as the Mac freeze)
- [ ] Nothing listened to or pasted in a password field; the clipboard given back after the paste
- [ ] The pill with its voice bars, never taking the focus
Verification: 20 dictations in four apps on a real Windows 11 PC; the stress protocol of the Mac replayed.

### Phase 2: account, onboarding, settings, history
Services: windows
Sensitive: yes
Interfaces: none, the server's `/v1` as it is
- [ ] Sign-in by link (`souffle://`) or code; session in the Windows credential store
- [ ] The same pages as the Mac, from the same tokens
Verification: a new user goes from the installer to a first dictation in under 2 minutes.

### Phase 3: it installs and updates without a warning
Services: windows
Sensitive: yes
Interfaces: none
- [ ] Signed installer, automatic updates
Verification: on a clean PC, no SmartScreen warning; version N updates to N+1.

## Hypotheses
- `fn` cannot be used on Windows (most keyboards never send it); right Ctrl by default — to validate (phase 1)
- The text around the cursor is readable through UI Automation in the four apps — to validate (phase 1)
- A program run as administrator refuses our paste: said to the user, not worked around — to validate (phase 1)

## Out of scope
- Live correction and meetings on Windows: after dictation works.

## Rollback
None needed: nothing shared changes.

## Open questions
1. A real Windows 11 PC for the last check of each phase: bought second-hand, or lent? Until then: Windows 11 ARM in a
   virtual machine on the Mac (UTM is free, Mathis downloads it himself) to write the app, and GitHub's Windows machines,
   free for a public repository, to build and test the x64 version. Neither has a real keyboard and microphone.
2. Who buys the signing certificate, and under which name? The seller of `billing`, to confirm with the certificate's
   issuer (a sole trader is checked by identity).
3. Windows before the sovereign models? Recommended: no. The models decide what Souffle says about itself; Windows
   doubles the surface to maintain.
