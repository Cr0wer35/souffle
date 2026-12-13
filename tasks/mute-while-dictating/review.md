# Review: mute-while-dictating

## Review of 2026-12-13

Repos: macos (`apps/macos`) · Diff: `git -C /Users/mfumel/perso/souffle/.worktrees/mute-while-dictating diff origin/main...HEAD` (b1b5649), no uncommitted file · Reviewer: Opus 5.5

### critical
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:31-44` and `:55-58`: when the muted output disappears during a dictation, its record is either overwritten by the next dictation, or kept and trusted long after it stopped being true.
  Failure scenario 1, the sound never comes back: music in the AirPods, the user dictates, the AirPods drop (battery, back in the case). `restore` finds no device and keeps the record. The next dictation is on the speakers: `giveBack()` (line 34) returns early because the AirPods are absent, then line 44 replaces the record with the speakers' one. The AirPods come back muted, and nothing in Souffle will ever turn them on. The comment at line 56 (« elle reste notée, et sera rendue à la prochaine occasion ») is therefore false.
  Failure scenario 2, the sound comes on although the user cut it: same start, but the AirPods come back before any other dictation. They are still muted (nothing runs on reconnection), so the user turns the sound on by hand. Later they mute it, then dictate: line 33 trusts the old record, and at the end line 59 sees `.mute` + muted and turns the sound on. The same stale record also leaves the sound on during a dictation if the user had only unmuted. A record left by a crash behaves the same way when the user unmutes then mutes again before relaunching Souffle.
  Checked in: the real `OutputMuter.swift` and `OutputMuteRule.swift` compiled against simulated devices, both scenarios replayed; `AudioHardware.h` and a read-only query (an unknown UID gives `noErr` and device 0, so `connected` does return nil); macOS's `com.apple.audio.DeviceSettings.plist` stores `mute` per device, Bluetooth outputs included, so the mute is expected to survive the reconnection (not replayed with a real headset).
  Direction: one record per device UID, never overwritten by another device's; give back as soon as the device reappears (listener on `kAudioHardwarePropertyDevices`), not at the next dictation; in `cutCurrentOutput`, trust an existing record only if this run made the cut for the dictation in progress or the one just ending. For a crash, date the record and decide on a limit.

### major
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:58-64`: the record is dropped even when giving back failed, so one failed Core Audio call leaves the Mac muted for good.
  Failure scenario: at the end of a dictation the output does not answer for a moment (headset disconnecting, or switching profile because the microphone has just stopped). `controls` turns a failed read into `isMuted: nil`, `shouldGiveBack` reads it as « the user changed the sound », and the `defer` clears the record without a log line. A refused write is logged, but the record is cleared too. Next dictation: the output is already muted, so nothing is cut and nothing is given back.
  Checked in: `OutputDevice.swift:44-51`, `OutputMuteRule.swift:31-36`; one failed read and one failed write replayed on the real code with simulated devices, both leave the output muted with no record. That a real headset fails at that instant was not observed.
  Direction: tell « unreadable » apart from « changed by the user »; clear the record only after a successful write or a state really read as changed; otherwise keep it and retry shortly.

### minor
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:26`: `queue.sync` on the main thread at quit has no time limit. There is no deadlock (the queue never goes back to main), and it runs only at quit, but a blocked Core Audio call blocks « Quitter » and the logout, where `applicationShouldTerminate` limits its own wait to 3 s.
  Direction: wait a bounded time; the record on disk lets the next launch finish the job.
- `tasks/mute-while-dictating/plan.md`: the interface `restoreAfterCrash()` does not exist (`restore()` at launch, plus `restoreBeforeQuitting()`), and « a cut left by a crash is given back once » is ticked under the `OutputMuteRule` tests although no test covers it: that logic lives in `OutputMuter`. Moving the record's decisions into `SouffleCore` would make the critical above testable.

### Coverage: « every end is covered »
True in `DictationController`. The holes are in the record, not in the calls.

| End (`file:line`) | Reaches a restore? |
|---|---|
| Key released, or hands-free ended: `DictationController.swift:71` → `finish` `:203` | yes, after the 200 ms tail |
| Ten-minute limit `:160`, microphone lost `:169` → `finish` | yes |
| Shortcut, lone tap: `:72` → `cancel` `:182` | yes |
| Secure field seen during the dictation `:136` → `cancel` | yes |
| Secure field seen after the release `:205` | yes, restored at `:203` before the check |
| Accessibility removed `:61` → `DictationKeyMonitor.stop` → `reset` → `cancel` | yes |
| Dictation key changed: `DictationKeyMonitor.swift:99` → `cancel` | yes |
| Quit `:48-52`, the 200 ms tail included | yes |
| Crash, `kill` | at the next launch `:37`, within the limits of the critical above |
| Second dictation started during the 200 ms tail | yes: the first skips its restore, the second one's `cancel` or `finish` does it |

Also sound: UID ownership (`takeRetainedValue` matches the header, which makes the caller release it); calls in order on a serial queue; nothing added between the paste and the check mark; no Core Audio on the main thread while dictating.

### UNVERIFIED
- Live verification: the plan records no result. Its list also misses the cases the tests cannot see: the muted output unplugged mid-dictation, then a dictation on the speakers, then the output plugged back in; the same with the user unmuting then muting by hand; AirPods used as both microphone and output (their profile changes when the microphone opens and closes); quitting during a dictation; two dictations back to back; an output with volume but no mute.
- The volume path on a real device: the only output connected here is the built-in one. It has a settable mute, and its virtual main volume is present, readable and settable through the AudioObject functions. No write was made.
- Outputs with one volume per channel and no mute: whether a volume of 0 then the old value keeps the left/right balance. Settling it needs a write.
- Outputs with only a per-channel mute: they take the volume path by reading the code; no such device here.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, no equivalent code found.
- No project adaptation (`.claude/socle/reviewer.md` does not exist).

Max severity: critical
VERDICT: ship: no
Ship allowed: no
