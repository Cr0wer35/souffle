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

## Re-review of 2026-12-13 (fix commit 63331c2)

Repos: macos (`apps/macos`) · Diff: `git -C /Users/mfumel/perso/souffle/.worktrees/mute-while-dictating diff b1b5649..63331c2`, no uncommitted file · Reviewer: Opus 5.5

The two scenarios of the critical, the major and both minors above are closed. One new path to the same outcome as the first critical remains. The real `OutputMuter`, `OutputMuteKeeper` and `OutputMuteRule` were replayed against simulated devices:

| Scenario | Result |
|---|---|
| Output lost while speaking, dictation on the speakers, output back | both have sound, no record left |
| Output lost, back, muted later by the user, then a dictation | still muted: the user's choice stays |
| Output back during a dictation on the speakers | silent until the end, then both come back |
| One failed read, one refused write at the end | sound back at the next try, 0.5 s later |
| New dictation while a retry is pending | the retry does nothing, the sound stays cut, then comes back at the end |
| Six device events on a connected output that never answers | six parallel retry chains, 132 reads in 5 s off the main thread, no write, then nothing; the next device event gives the sound back |
| Quit with a blocked output | waits 1.00 s, the record stays |
| Saved data unreadable | ignored, the next dictation works |

### critical
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:40`: the one-hour limit is meant for a crash (comment at line 28), but it applies to every saved record, including one kept on purpose for an output that is still unplugged when Souffle quits normally.
  Failure scenario: in the evening the AirPods drop during a dictation and go back in their case. The user quits Souffle or shuts the Mac down. The next morning Souffle starts, finds a record 14 hours old and deletes it. The AirPods connect, still muted, and no later dictation turns them on. The user has to do it by hand.
  Checked in: replayed on the real code with the record aged by 14 hours (muted for good), and by 10 minutes (sound back).
  Direction: keep the limit for an output that was connected when last seen, since only there could the user have unmuted then muted again; for an output that was absent, keep the record until it returns. Saving « absent » with the record at the end of the dictation is enough. Add the case to `OutputMuteKeeperTests`.
  Rated like the first critical because the outcome is the same: headphones lost while speaking stay muted for good, without a word. The first review asked for this limit without separating the two kinds of record.

### major
- none

### minor
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputDevice.swift:109`: the status of `AudioObjectAddPropertyListenerBlock` is ignored. If it fails, an output that returns stays muted until the end of the next dictation, and nothing says why.
  Direction: log the error.
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:56-65`: each device event and each end of a dictation starts its own chain of ten retries, and they add up on the queue that also cuts the sound.
  Failure scenario: a Bluetooth output reconnects, sends several device events and answers slowly. The next dictation waits behind the pending reads, and the music plays over its first words. Simulated with 0.2 s per read: cut after 0.21 s with no chain, 0.42 s with one, 2.08 s with six.
  Direction: one pending retry at a time (cancel the previous work item).

### Looked at, not findings
- Records that cannot be read or encoded are dropped without a log (`OutputMuter.swift:68-74`): no input reaches it today (the app writes its own format, and only a non-finite volume fails to encode). It will matter if the record's format changes, so the « absent » mark must be optional when decoding.
- `needsRetry`: a few reads per record, always on the muter's queue, none when there is no record.

### UNVERIFIED
- A real headset coming back: whether macOS announces it before its saved mute is applied. If the first read says « not muted », the record is cleared (`.leave`) and the headset then stays muted; replayed with a simulated device, not observed. The live check « AirPods unplugged during a dictation, then back » settles it, provided the sound of the AirPods is checked before any other action. If it fails: after a device event, confirm « not muted » with a second read before clearing the record.
- AirPods as microphone and output: whether their mute control disappears, or is kept separately, when the microphone opens and closes. A control that is briefly missing is now covered by the retries.
- The live checks of the plan: no result recorded yet. Still missing from the list: quit and relaunch with the output absent (the critical above), and an output with volume but no mute.
- Left/right balance after a volume of 0 on outputs with one volume per channel: needs a write.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, none found.

Max severity: critical
VERDICT: ship: no
Ship allowed: no
