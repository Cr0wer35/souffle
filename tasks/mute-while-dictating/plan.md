---
validated: no
branch: feature/mute-while-dictating
services: macos
track: lean
---

# mute-while-dictating: the Mac's sound is cut while you dictate, and comes back when you stop

## Context
Music or a video playing while Mathis dictates covers his voice and gets in the way (2026-12-13). Wispr Flow has the
same option: it mutes the whole default output, and lowers the volume to 0 where the device has no mute
(docs.wisprflow.ai, « Auto-mute music while dictating on macOS »). There it is off by default; here it is on.

## Decisions
- An option, on by default (Mathis, 2026-12-13).
- The sound is cut, not paused: a pause would need to know who is playing, and could start something the user had
  stopped (Claude, 2026-12-13).
- The default output device is muted through Core Audio, not through a process tap: no new permission, and macOS 14.0
  is enough (Claude, 2026-12-13).
- Cut at `confirm`, never at the key press: a quick tap on the key must not make the music blink (Claude, 2026-12-13).
- Restored as soon as the microphone stops, before the transcript is processed: nothing is added between the paste and
  the check mark (AGENTS.md).

## Hypotheses
- A device without a settable mute takes a volume of 0 instead (Hammerspoon and Wispr do so). Some USB and HDMI outputs
  have neither: nothing is cut there, one log line, the dictation goes on; checked live on the devices Mathis has — to validate

## Phases

### Phase 1: music and videos go silent while you speak, and come back when you stop
Services: macos
Sensitive: no
Structure: `Sources/SouffleCore/OutputMuteRule.swift` (pure: from the device's state, what to cut; from what was cut and
the state now, what to give back); `Sources/Souffle/Dictation/Audio/OutputMuter.swift` (Core Audio, off the main
thread, calls in order); `DictationController` calls it, `SettingsPane` shows the option.
Interfaces: `OutputMuter.mute()`, `OutputMuter.restore()`, `OutputMuter.restoreAfterCrash()`; `Preferences.mutesWhileDictating: Bool` (default true)
- [ ] `OutputMuteRule` with its tests, failing first: already muted or at 0 → nothing is cut, nothing is given back;
      mute when settable, else volume 0; the user changed the sound during the dictation → their choice stays; a cut left
      by a crash is given back once
- [ ] `OutputMuter`: mutes the default output at `confirm`; gives back that same device, even if another output became
      the default meanwhile; writes what it cut to `UserDefaults` before cutting
- [ ] `DictationController`: cut in `confirm`, given back in `finish` (after the release tail) and in `cancel`, so every
      end is covered (secure field, lost microphone, ten-minute limit, permission removed, app quit)
- [ ] At launch, give back a cut left by a crash
- [ ] Settings › Dictée: « Couper le son pendant la dictée », « La musique et les vidéos se taisent quand vous parlez, puis
      reprennent. »
- [ ] `docs/architecture.md`: one line
States: the option is a switch, no loading, empty or error state; a device that cannot be cut changes nothing on screen.
Verification: `make test` and `make build` pass. Live, with music playing: hold the key and speak → silence, release →
the music is back before the text is pasted; a quick tap on the key → no blink; hands-free → silence until the second
tap; sound already muted → still muted after; AirPods connected during a dictation → the speakers are not left muted;
`kill -9` during a dictation, then relaunch → the sound is back.
Out of scope: pausing the player; meetings recorded by the Notetaker.

## Out of scope
- Cutting only some apps: it needs a process tap and the « Enregistrement audio du système » permission.

## Rollback
Turn the option off, or revert the branch: nothing is stored but a switch and the last cut.

## Open questions
- During a call (Meet, Zoom), dictating also cuts the other people's voices for that time — recommended: accept it, as
  Wispr does; detecting a call is the Notetaker's job and can come later (Mathis)
