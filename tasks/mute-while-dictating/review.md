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

## Re-review of 2026-12-13 (fix commit 58df169)

Repos: macos (`apps/macos`) · Diff: `git -C /Users/mfumel/perso/souffle/.worktrees/mute-while-dictating diff 63331c2..58df169`, no uncommitted file · Reviewer: Opus 5.5

The critical and both minors of the 63331c2 review are closed. The real `OutputMuter`, `OutputMuteKeeper` and `OutputMuteRule` were replayed against simulated devices:

| Scenario | Result |
|---|---|
| Output lost in the evening, Souffle quit, relaunch 14 h later, output back | sound back |
| Output lost, dictation ended, crash, relaunch 14 h later, output back | sound back |
| Output lost, crash before the end of that dictation, relaunch 14 h later | stays muted (major below) |
| Same crash, first relaunch after 10 minutes, output back 14 h later | sound back |
| Output back during a dictation on the speakers | silent until the end, then both come back |
| Output back, dictation on it at once | silent, then sound back |
| Marked unplugged, back, never answers | 22 reads for six events, one log line, record kept; sound back at the next device event |
| Saved mute applied 0.5 s after the output appears | sound back |
| Same, with a 0.5 s retry already pending, or another event 0.8 s earlier | stays muted (minor below) |
| Six events on an output taking 0.2 s per read | next cut after 0.44 s, against 2.08 s before |

### critical
- none

### major
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:72-78` and `:93-97`: `isUnplugged` does not follow the output. It is not set while a dictation is running, and never cleared once the output is back.
  Failure scenario 1, the sound does not come back: the AirPods drop during a dictation and Souffle crashes before that dictation ends. The record is saved without the mark, so a relaunch more than an hour later deletes it, and the AirPods come back muted for good.
  Failure scenario 2, the sound comes on against the user: AirPods lost, then back, and a dictation starts on them within the settle second, so the marked record is reused. Souffle crashes during it. The user turns the sound on, later mutes it, and relaunches Souffle days later: the mark lifts the one-hour limit and the sound comes on.
  Checked in: both replayed on the real code with simulated devices. The plan says a record survives a crash when « its output was unplugged »: scenario 1 shows one path where that is false.
  Why major and not critical, with the same outcome as before: the two earlier criticals happened with Souffle working normally; this one needs Souffle to crash in the few seconds between the loss and the end of the same dictation, then stay closed for more than an hour. Fixing it before the merge is still advised: it is a few lines, and losing the output also restarts the capture, so the two events are not fully independent.
  Direction: update the mark in both directions before the `isDictating` guard, so device events keep it true during a dictation, and clear it in `dictationStarted` when the record is reused.

### minor
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:61-65` and `:83-84`: the settle second is not always given. If a give-back is already scheduled, a new device event does not move it, and the end of a dictation reads the output at once.
  Failure scenario: an event arrives for the AirPods' microphone, then 0.8 s later for their output, which is read 0.2 s after it appears. If it still says « not muted » at that moment, the record is cleared and the AirPods stay muted. Replayed with a simulated device; that a real headset behaves this way is still unverified.
  Its weight depends on the live check below: if a real headset applies its saved mute late, this leaves it muted for good and must be fixed before the merge; if not, it has no effect.
  Direction: on a device event, cancel the scheduled work and start the full second again.
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:19`: the comment « personne n'a pu changer son son depuis » is false while Souffle is closed.
  Failure scenario: the AirPods, lost while speaking, come back while Souffle is closed; the user turns them on, later mutes them, then launches Souffle: the sound comes on against their choice.
  Direction: nothing in the record can tell the two cases apart, and dropping it was the last critical. Keep the behaviour, state the trade-off in the comment, and have Mathis confirm it in the plan's Decisions.

### Looked at, not findings
- `isUnplugged` is required when decoding: no released version wrote the old format, and this Mac has no saved record in Souffle's preferences, so nothing is lost.

### UNVERIFIED
- A real headset: whether it is announced before its saved mute is applied, and within what time. Live check: AirPods lost while speaking, then back, listening before touching anything. To run before the merge.
- AirPods as microphone and output; an output with volume but no mute; left/right balance after a volume of 0. The first two are in the plan's live checks.
- The plan records no live result yet.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, none found.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Re-review of 2026-12-13 (fix commit bbc72b1)

Repos: macos (`apps/macos`) · Diff: `git -C /Users/mfumel/perso/souffle/.worktrees/mute-while-dictating diff 58df169..bbc72b1`, no uncommitted file · Reviewer: Opus 5.5

The two crash scenarios of the 58df169 review and the misplaced comment are closed; the settle second is closed on one of its two paths. The real `OutputMuter`, `OutputMuteKeeper` and `OutputMuteRule` were replayed against simulated devices:

| Scenario | Result |
|---|---|
| Output lost while speaking, crash 1.3 s later, relaunch 14 h later, output back | sound back |
| Same, crash 0.3 s after the loss | stays muted (second minor below) |
| Output lost, back, dictation on it at once, crash, user unmutes then mutes, relaunch days later | still muted: the user's choice stays |
| 20 device events in 2 s during a dictation, the output back in the middle | 2 reads, no write, silent until the end, then both outputs come back |
| A device event every 0.5 s for 6 s after the output is back | sound back 1 s after the last event, at 6.6 s |
| Saved mute applied 0.3 s late, another event 0.8 s earlier | sound back |
| Saved mute applied 0.3 s late, output back 0.1 s before the end of a dictation | stays muted (first minor below) |
| Lost yesterday, back this morning, crash during a dictation, relaunch at once | stays muted (major below) |

### critical
- none

### major
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:54` and `:86`: clearing the mark puts the record back under the one-hour limit, but its date is still the day the output was lost, so the record is already expired.
  Failure scenario 1: AirPods lost while speaking yesterday. This morning they come back, a dictation starts (on them, or on the speakers) and Souffle crashes during it. The relaunch, even a minute later, finds a 14-hour-old record without a mark and deletes it: the AirPods stay muted for good.
  Failure scenario 2, without a crash: the AirPods come back but answer no call for a while. A dictation on them clears the mark anyway (line 54 does not tell « still muted » from « no answer »), the ten retries fail, the user quits. The next day the record is deleted.
  Checked in: both replayed on the real code with simulated devices. The same replays on 58df169 gave the sound back: this commit introduces the regression.
  Why major and not critical: the ordinary paths are right, and each scenario needs an abnormal event. The first needs a crash during the dictation that follows the return; the second needs a headset that answers nothing from the start of a dictation until about 5 s after its end, then no other dictation or device event before the quit. The fix is a few lines and is advised before the merge.
  Direction: when the output is seen still muted by Souffle, clear the mark and set the record's date to now, since that is the last moment the record is known to be true. On « no answer », change neither. Add a test with a relaunch one minute after the crash.

### minor
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:41-47`: the end of a dictation still reads a returning output at once, without the settle second.
  Failure scenario: the AirPods come back 0.1 s before the key is released; they still say « not muted », the record is cleared, then their saved mute is applied. As before, this matters only if the live check shows a real headset applying its mute late; it must then be fixed before the merge.
  Direction: at the end of a dictation, leave the records marked unplugged to the scheduled give-back.
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:61-65`: the loss is noted one second after it happens, because it waits for the settle second too.
  Failure scenario: Souffle crashes less than a second after the AirPods drop, when the capture is restarting on another microphone; the record has no mark, and a relaunch more than an hour later deletes it.
  Direction: note an absent output as soon as the event arrives; only reading a present one needs the delay.

### Looked at, not findings
- Postponement: the give-back waits for 1 s without any event, with no upper limit. Only a device that keeps appearing and disappearing without a pause could hold it, and the end of any dictation gives the sound back anyway.
- A burst of events costs one check of the records, off the main thread.

### UNVERIFIED
- A real headset: whether it is announced before its saved mute is applied. Live check to run before the merge: AirPods lost while speaking, then back, listening before touching anything.
- AirPods as microphone and output; an output with volume but no mute; left/right balance after a volume of 0.
- The plan records no live result yet, and its trade-off on headphones that return while Souffle is closed still waits for Mathis.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, none found.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Re-review of 2026-12-13 (commit 8a1f7be, one last-known state per record)

Repos: macos (`apps/macos`) · Diff: `git -C /Users/mfumel/perso/souffle/.worktrees/mute-while-dictating diff e7a05c7..8a1f7be`, no uncommitted file · Reviewer: Opus 5.5

The major and the second minor of the bbc72b1 review are closed; the first minor was left on purpose until the live check. The whole table was replayed on the real `OutputMuter`, `OutputMuteKeeper` and `OutputMuteRule` against simulated devices:

| Scenario | Result |
|---|---|
| Plain dictation; two close dictations | sound back |
| Already muted by the user; unmuted while speaking then muted later | the user's choice stays |
| Output lost, dictation on the speakers, output back | both have sound |
| Lost, back, muted by the user, dictation | still muted |
| Back during a dictation on the speakers | silent until the end, then both come back |
| Back, dictation on it at once | sound back |
| One failed read, one refused write at the end | sound back 0.5 s later |
| New dictation while a retry is pending | stays cut, then sound back |
| Lost, then a quit, or a crash after the dictation; relaunch 14 h later, output back | sound back |
| Lost, then a crash in the same dictation, at once or 1.3 s later; 14 h | sound back |
| Back, dictation, crash, the user's own mute, 72 h | still muted |
| Lost yesterday, back, crash during a dictation on it or on the speakers, relaunch at once | sound back |
| Back but no answer, dictation, quit, 14 h | sound back |
| Back, never answers, then answers at the next device event | sound back |
| Crash while speaking: relaunch after 10 minutes / 14 hours | sound back / record dropped (accepted limit) |
| 20 device events during a dictation | 44 reads, no write, then both come back |
| Quit with a blocked output | waits 1 s, the record stays |
| Saved mute applied 0.3 s late, another event 0.8 s earlier | sound back |
| Same, output back 0.1 s before the end of a dictation | stays muted (left on purpose, see UNVERIFIED) |
| The user turns the sound on then off while speaking | **sound on at the end** (critical below) |
| An output that stays connected but does not answer, or refuses; quit; 14 h | **stays muted** (second minor below) |

### critical
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:95-100`: a sound turned on then off by the user during one dictation is turned on again at its end.
  Failure scenario: music is playing and the user, who does not know Souffle has already cut it, presses the mute key while speaking. The key turns the sound on; they press it again, and it is off. They release the dictation key and the music starts, although their last action was to mute it. The plan's ticked line « the user changed the sound during the dictation → their choice stays » is false here.
  Checked in: replayed on the real code with simulated devices. It is not new in this commit: 58df169 and bbc72b1 do the same, and the first reviews missed it. Even when a device event makes Souffle read the sound while it is on, the record is kept because a dictation is running (line 99), and the sound still comes back.
  Why critical: the sound comes on after the user cut it, which is half of the first critical, and here no crash and no failing device is needed. The last two majors needed one.
  Direction: two parts. Forget the record as soon as a read says `.leave`, also during a dictation, and keep only `.giveBack` for the end. Then, to see a change between two reads, listen to the mute and volume of the cut output while it is cut. If Mathis prefers to accept the limit, write it in the plan's Decisions and correct the ticked line: that also lifts the block.

### major
- none

### minor
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:63`: every device event now reads the outputs at once, so a burst can delay the next cut again.
  Failure scenario: a Bluetooth headset reconnects with several events and answers slowly; the dictation started at that moment is cut late and the music covers its first words. Simulated with 0.2 s per read and the dictation started right after the events: 0.42 s with one event, 1.45 s with six, against 0.21 s on bbc72b1.
  Direction: in `noteUnplugged`, skip the records already marked `.unplugged`: they have nothing to learn, and they are the ones that return. `giveBackPending` also reads each record twice now (once in `noteUnplugged`, once in its loop); marking absent outputs inside the loop, as before, avoids it.
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:29-34`: the limit is described as « après un arrêt brutal », but it also applies after a normal quit when an output stayed connected and did not take its sound back.
  Failure scenario: at the end of a dictation the headset answers nothing, or refuses, for 5 s; no other dictation or device event follows; Souffle is quit and opened the next day. The record is dropped and the headset stays muted until the user turns it on.
  Direction: for Mathis to decide, with the trade-off already waiting for him: keeping such a record may undo a later choice of the user, dropping it may leave the headset muted. Dropping it is defensible, since the user was there; the comment and the plan's Decisions must then say so.

### Looked at, not findings
- The new saved format does not read the records of the previous commits: none was released, and this Mac has no saved record.
- `.seen` is renewed only after a real read, and `.unplugged` survives an output that does not answer. The date and the mark can no longer disagree.

### UNVERIFIED
- A real headset: whether it is announced before its saved mute is applied. If it is, the return of an output just before the end of a dictation must be fixed before the merge. Live check: AirPods lost while speaking, then back, once with no dictation running and once during a dictation ended right after their return, listening before touching anything.
- That the mute key turns the sound on when Souffle has cut it: the usual macOS behaviour, not tested here because it would change this Mac's sound. To add to the live checks.
- AirPods as microphone and output; an output with volume but no mute; left/right balance after a volume of 0.
- The plan records no live result yet.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, none found.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Re-review of 2026-12-13 (commit 8b26b28, on feature/souffle-complet)

Repos: macos (`apps/macos`) · Diff: `git -C /Users/mfumel/perso/souffle/.worktrees/complet show 8b26b28`, sound files only (unchanged at 1cf9a2e), plus `OutputDevice` and `System/HALProperty.swift` as merged · Reviewer: Opus 5.5

The critical of the 8a1f7be review is closed: a sound turned on then off while speaking stays off, with a mute or with a volume only. The burst minor is closed too. The table was replayed on the real `OutputMuter`, `OutputMuteKeeper` and `OutputMuteRule` against simulated devices, which now send sound events and can apply a write late:

| Scenario | Result |
|---|---|
| The rows that passed in the 8a1f7be table | all still pass |
| User on then off while speaking, with or without a device event between; volume-only output | the user's choice stays |
| 20 device events during a dictation | 22 reads (44 before), no write |
| Six events on an output taking 0.2 s per read, dictation started at once | cut after 0.21 s (1.45 s before) |
| Writes land 30 ms late: plain dictation, next dictation 0 or 100 ms later | sound back (at 0 ms the second dictation is not cut) |
| Give-back refused, then retried, with the listener active | sound back |
| Five dictations on the same output | one set of listeners |
| **Writes land 3 ms or 30 ms late, dictation cancelled right after the cut** | **stays muted** (critical below) |
| **Writes land 300 ms late, dictation of 200 ms** | **stays muted** (critical below) |
| **Output reads « not muted » for 200 ms by itself during a dictation** | **stays muted; passed on 8a1f7be** (major below) |
| Cut lands just before the listener is added, then user on then off | sound on at the end (second major below) |
| Output lost and back in the same dictation, then user on then off | sound on at the end (second major below) |
| Output back 0.1 s before the end of a dictation, saved mute late | stays muted (known, left on purpose) |
| Connected output that never takes its sound back, quit, 14 h | stays muted (trade-off written in the plan, waiting for Mathis) |

### critical
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:109-110`: at the end of a dictation, a cut that has not landed yet is taken for a sound turned on by the user. The record is cleared, the cut then lands, and the output stays muted for good.
  Failure scenario: music is playing and the user makes a shortcut with the dictation key (fn + arrow), holding fn just over 250 ms first. The hold is confirmed and the sound cut; the arrow then cancels the dictation and the give-back follows a few milliseconds to tens of milliseconds later. If the output still reads « not muted », the record is dropped, then the mute lands. In a password field that only `context.isSecure` recognises, the cancel comes right behind the cut, so any delay is enough. Later dictations find an output already muted and change nothing.
  Checked in: replayed on the real code, with writes landing 3 ms, 30 ms and 300 ms late. `AudioHardware.h` says it about `AudioObjectSetPropertyData`: « the value of the property should not be considered changed until the HAL has called the listeners as many properties values are changed asynchronously ». The delay on a real output was not measured, since that needs a write. Not new: 8a1f7be does the same, and the earlier reviews missed it. `confirmedCuts` already covers this case during a dictation, not at its end.
  Direction: at the end too, trust `.leave` only for a confirmed cut. Otherwise keep the record and let the retries read again; when they run out, forget it. Tried on a scratch copy without that last step: every row that passed still passes, the late-write rows pass too, and so does the output back just before the end of a dictation, left on purpose until now.

### major
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:134-140`: during a dictation, one single « not muted » reading of a confirmed cut now drops the record. This is new in this commit.
  Failure scenario: AirPods are both microphone and output. Opening the microphone changes their profile while the sound is cut; if their mute reads « off » for a moment, then comes back, Souffle takes it for the user's choice and the AirPods stay muted for good.
  Checked in: replayed with an output that reads « not muted » for 200 ms: muted for good here, sound back on 8a1f7be. That real AirPods do this was not observed: if the live check shows it, it becomes blocking.
  Direction: run the AirPods live check before the merge. If the glitch exists, a short delay before trusting `.leave` only helps when the glitch is shorter than a fast double press; beyond that, Mathis chooses which of the two failures is worse.
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:66-71`: two cases where the user's « on then off » is still missed, and the sound comes on against their choice.
  Failure scenario 1: the first dictation on an output. Its cut lands after the read made by `dictationStarted`, but before the listener is added: no event comes, the cut is never confirmed, and the user's first press is ignored. The window is very short: adding a listener took 0.03 ms here, against 20 ms in the simulation. Scenario 2 carries the severity.
  Failure scenario 2: the AirPods drop and come back during the same dictation. They have a new identifier and nobody listens to it before the next dictation.
  Checked in: both replayed on the real code with simulated devices.
  Direction: call `keeper.soundChanged(on:)` right after adding the listener, and call `watchCutOutputs()` again once a returned output has settled.

### minor
- none

### Looked at, not findings
- `HALProperty`: same addresses, sizes and ownership of the UID as before, and a failed read still gives nil. No change in behaviour.
- Listeners never removed: one set per `AudioObjectID`, and an event without a record costs no read. If the audio server reuses an identifier after a restart, that output is not listened to again; only the « on then off » case is then missed.
- A late event from Souffle's own write or give-back: the handler reads the current state, not the event, and finds no record once the sound is back.
- Both listeners register without error on this Mac's built-in output (added then removed, nothing written).

### UNVERIFIED
- The real delay between a write and its effect, on the built-in output and on Bluetooth. Live check, on the speakers then on Bluetooth headphones: music on, hold fn a little too long then press an arrow, about ten times, and listen. A password field is a poor check: most turn on secure input, and the dictation is then refused before any cut.
- AirPods as microphone and output: whether their mute reads « off » during the profile change (first major).
- A real headset announced before its saved mute is applied; an output with volume but no mute; left/right balance after a volume of 0.
- No live result recorded yet for the sound; two trade-offs in the plan still wait for Mathis.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, none found.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Answer to the review of 8b26b28, 2026-12-13
Redone rather than patched, since it was the second failure on the same point: one method (`check`) reads an output and
decides, during a dictation as after. « Not muted » clears a record only when the cut had been seen and the sound stays on
for 0.3 s (the user has to hear the music come back before turning it off); otherwise the record is kept, read again, and
dropped when the retries are over. The listener is added before the read, and again when an output returns.

## Re-review of 2026-12-13 (commit d9b5443, one reading decides)

Repos: macos (`apps/macos`) · Diff: `git -C /Users/mfumel/perso/souffle/.worktrees/complet show d9b5443`, sound files only (unchanged at 815f16f) · Reviewer: Opus 5.5

The critical and both majors of the 8b26b28 review are closed, and so is the minor left on purpose since bbc72b1. Two findings below turn critical if live tests 2.6 and 2.8 go the wrong way: both tests come before the merge. The whole table was replayed on the real `OutputMuter`, `OutputMuteKeeper` and `OutputMuteRule` against simulated devices:

| Scenario | Result |
|---|---|
| Plain, close dictations, user's own mute, lost and back, quits and crashes at 10 min, 14 h, 72 h | all as expected |
| Failed read, refused write, new dictation while a retry is pending, blocked quit (1 s) | all as expected |
| Writes landing 3, 30, 300 ms late, dictation cancelled at once or very short | sound back |
| Writes 30 ms late, next dictation at once or 100 ms later | sound back (at once: the second is not cut) |
| Output reads « not muted » for 200 ms by itself | sound back |
| Cut lands before the listener is added, user on then off | the user's choice stays |
| Lost and back in the same dictation, user on then off | the user's choice stays |
| Output back 0.1 s before the end, saved mute late | sound back |
| Settle read replaced by a recheck or by a retry, saved mute 0.75 s late | right in both cases: an early read no longer decides anything |
| 20 device events during a dictation; six events on a slow output | 22 reads, no write; next cut after 0.21 s |
| At rest after a dictation | no read |
| User on then off within 0.2 s | sound on at the end (limit of 0.3 s, written in the plan) |
| Output reads « not muted » for 500 ms by itself | **stays muted** (fourth minor) |
| Connected output that never takes its sound back, quit, 14 h | stays muted (trade-off in the plan, waiting for Mathis) |
| Output back **with sound**, muted once by the user | **sound on again** (first minor) |
| Sound heard for a moment, then no answer | **read every 0.35 s without end** (second minor) |
| Cut landing after 12 volume events | **stays muted** (third minor) |

### critical
- none

### major
- none

### minor
- `apps/macos/Sources/SouffleCore/OutputMuteKeeper.swift:154-155`: an output that is on, and whose cut was never observed, keeps its record. A single mute by the user is then taken for Souffle's cut landing late, and undone.
  Failure scenario 1: the AirPods drop while speaking and come back with sound. The user mutes them, once: Souffle turns the sound on again, at once within about 6 s of their return, or at the end if a dictation is running, however long it lasts.
  Failure scenario 2: Souffle crashes while speaking, the user turns the sound on, launches Souffle and mutes within about 5 s: the mute is undone.
  Checked in: both replayed on the real code. On 8b26b28 the first one only happened during a dictation, and the second one not at all. The first needs an output that comes back with sound. macOS saves the mute of each output (`com.apple.audio.DeviceSettings.plist`), so it should come back muted. **If test 2.6 shows the AirPods back with sound, this is critical**: an ordinary mute is undone.
  Direction: the 5 s wait is only needed for a cut this run has just written. Give a returned output about 1 s after its first reading, and a record loaded at launch no wait at all. Tried on a scratch copy: both scenarios pass, every row that passed still passes, and only a mute pressed within about 2 s of the return is still undone.
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:94`: `awaitsRecheck` reschedules without counting. If the output stops answering just after a sound was heard, it is read every 0.35 s until it answers or is unplugged, and the « could not be turned back on » line is never logged.
  Failure scenario: the user turns the sound on while speaking and the headset stops answering within 0.35 s. 13 reads in 5 s, the same 8 s after the end. Off the main thread, nothing visible.
  Direction: count these reads too, or drop `.heard` when the output does not answer.
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputMuter.swift:72-75` and `:101`: every sound event takes one of the ten retries and restarts the delay, so a burst of events uses them all in a fraction of a second instead of 5 s.
  Failure scenario, narrow: about ten sound events arrive at the end of a short dictation, before its cut has landed. The retries are over at once, the record is dropped, and the output stays muted.
  Checked in: replayed with a cut landing 400 ms late and 12 volume events in 240 ms.
  Direction: count a retry when the scheduled read runs, not when an event asks for one.
- `apps/macos/Sources/SouffleCore/OutputMuteRule.swift:25`: an output that reads « not muted » by itself for longer than 0.3 s is still taken for the user's choice, and stays muted for good.
  Failure scenario: AirPods as microphone and output, whose mute reads « off » during a slow profile change.
  Checked in: replayed with 500 ms. Never observed on real AirPods. **If test 2.8 shows it, this is critical.**
  Direction: run 2.8 before the merge, listening before touching anything. The 0.3 s is a choice between two failures: longer protects the headset, shorter protects a fast double press. It belongs to Mathis; the plan presents it as settled by the reviews, which never chose it.

### Looked at, not findings
- A record that never ends: an unplugged output keeps its record until it returns, as decided; a connected one that stays cut or silent keeps it until the next event, dictation or launch. Both are intended.
- `DictationController` has a new end since this commit (`tokenNearlyUsedUp`): it goes through `finish`, so the sound is given back.
- `scheduleNextRead` replacing the settle read: harmless now, since a single early reading never clears a record.

### UNVERIFIED
- How long a real headset reads « not muted » when its profile changes (test 2.8), and whether AirPods come back muted or with sound (test 2.6). Both before the merge.
- The real delay of a write (test 2.5c).
- An output with volume but no mute; left/right balance after a volume of 0.
- No live result recorded yet for the sound; the plan's trade-offs still wait for Mathis.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, none found.

### Follow-up commit b50868d, replayed on the same table
- It landed while this review was being written. The second and third minors are closed, and no row that passed is lost.
- One side effect: after the retries run out on an output that answers nothing, a sound already heard is no longer read again. If the headset answers later, its record is still there, and the user's next single mute is undone. Replayed; it needs a headset silent for more than 5 s.
  Direction: in `check`, when the output is silent again after being heard for 0.3 s or more, take it for the user's choice and forget the record.

Max severity: minor
VERDICT: ship: yes
Ship allowed: yes

## Answer to the review of d9b5443, 2026-12-13
- Second and third minors: fixed, a try is counted when the scheduled read runs, rechecks included.
- First minor (an output that comes back with sound, then muted once by the user): kept, it depends on test 2.6. If
  AirPods come back with sound, date the first « not muted » reading of an unobserved cut, as the review proposes.
