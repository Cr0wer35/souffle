---
validated: yes (Mathis, 2026-12-13)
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

- During a call (Meet, Zoom), dictating also cuts the other people's voices for that time, as Wispr does (Mathis,
  2026-12-13)
- Headphones lost while cut get their sound back when they return, even days later. If they came back while Souffle was
  closed and the user muted them, that choice is lost: rarer, and less bad, than headphones muted for good (Claude,
  2026-12-13, to be confirmed by Mathis)
- Sound turned on then off by the user while speaking stays off: the cut output is listened to. A sound turned on is the
  user's when the cut had been seen and the sound stays on for 0.3 s; otherwise the record is kept and read again
  (fourth and fifth reviews, 2026-12-13). The 0.3 s is Claude's choice, to be confirmed by Mathis: longer protects a
  headset that reads « not muted » by itself while changing profile, shorter protects a fast double press
- Left until live tests 2.6 and 2.8 are done, since they decide the rule (sixth review): a headset back with its sound, or
  unmuted by the user after a crash, then muted once within about 5 s, gets its sound back once (Claude, 2026-12-13)
- An output that stayed connected but refused its sound for 5 s before Souffle quit: after an hour its record is dropped
  and it may stay muted; keeping it could undo a later choice of the user, who is there to press the key (Claude,
  2026-12-13, to be confirmed by Mathis)

## Hypotheses
- A device without a settable mute takes a volume of 0 instead (Hammerspoon and Wispr do so). Some USB and HDMI outputs
  have neither: nothing is cut there, one log line, the dictation goes on; checked live on the devices Mathis has — validated (Mathis, with the plan, 2026-12-13)

## Tried and failed
- One record for the last output cut, cleared at the end of the dictation (b1b5649) — showed (review, simulated devices):
  headphones lost while speaking stayed muted for good, since the next dictation overwrote their record; a read left
  unanswered was taken for the user's own change. Now one record per output, cleared only once the sound is given back or
  really changed by the user, tried again every 0.5 s for 5 s and when a device appears; after a crash, a record older
  than one hour is dropped, unless its output was unplugged (second review: headphones lost in the evening, Mac shut down) — retry only if: never
- A record with a date and a separate « unplugged » mark (58df169, bbc72b1) — showed (third review, replayed): the mark was
  cleared without renewing the date, so headphones back the next morning stayed muted for good after a crash. Now a record
  holds one last-known state, « seen at this time » or « unplugged »: neither can change without the other — retry only if: never
- One « not muted » reading taken for the user's choice, at the end (since b1b5649), then during the dictation too
  (8b26b28) — showed (fifth review, replayed): Core Audio returns before the setting is taken, so a dictation cancelled at
  once left the output muted for good, and so did a headset reading « on » for 0.2 s by itself. Now one method reads an
  output and decides, with what was observed since the cut — retry only if: never

## Phases

### Phase 1: music and videos go silent while you speak, and come back when you stop
Services: macos
Sensitive: no
Structure: `Sources/SouffleCore/OutputMuteRule.swift` (what to cut, what to give back) and `OutputMuteKeeper.swift` (one
record per output, when it is written and cleared), pure and tested on simulated devices;
`Sources/Souffle/Dictation/Audio/OutputDevice.swift` (Core Audio) and `OutputMuter.swift` (its own queue, retries, the
list of devices watched); `DictationController` calls it, `SettingsPane` shows the option.
Interfaces: `OutputMuter.start()`, `mute()`, `restore()`, `restoreBeforeQuitting()`; `Preferences.mutesWhileDictating: Bool` (default true)
- [x] `OutputMuteRule` with its tests, failing first: already muted or at 0 → nothing is cut, nothing is given back;
      mute when settable, else volume 0; the user changed the sound during the dictation → their choice stays; a cut left
      by a crash is given back once
- [x] `OutputMuter`: mutes the default output at `confirm`; gives back that same device, even if another output became
      the default meanwhile; writes what it cut to `UserDefaults` before cutting
- [x] `DictationController`: cut in `confirm`, given back in `finish` (after the release tail) and in `cancel`, so every
      end is covered (secure field, lost microphone, ten-minute limit, permission removed, app quit)
- [x] At launch, give back a cut left by a crash
- [x] Settings › Dictée: « Couper le son pendant la dictée », « La musique et les vidéos se taisent quand vous parlez, puis
      reprennent. »
- [x] `docs/architecture.md`: one line
States: the option is a switch, no loading, empty or error state; a device that cannot be cut changes nothing on screen.
Verification: `make test` and `make build` pass. Live, with music playing: hold the key and speak → silence, release →
the music is back before the text is pasted; a quick tap on the key → no blink; hands-free → silence until the second
tap; sound already muted → still muted after; AirPods connected during a dictation → the speakers are not left muted;
AirPods unplugged during a dictation, then a dictation on the speakers, then AirPods back → both have sound; Souffle quit and
relaunched before the AirPods come back → they have sound too; AirPods as microphone and output; an output with volume
but no mute (HDMI or USB, if at hand); quitting during a dictation → the sound is back; `kill -9` during a dictation, then relaunch → the sound is back.
Out of scope: pausing the player; meetings recorded by the Notetaker.

## Out of scope
- Cutting only some apps: it needs a process tap and the « Enregistrement audio du système » permission.

## Rollback
Turn the option off, or revert the branch: nothing is stored but a switch and the last cut.
