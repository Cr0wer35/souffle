# Review: complet

## Review of 2026-12-13

Scope: the merge commits dd254b7 and dd81e9c, and what the four features do to each other. Each branch's own code was not reviewed again · Repos: macos, design, docs · Commit reviewed: dd81e9c (the branch moved to 65b8229 meanwhile; its two changed Meetings files were not reviewed) · Read only: app not launched, no test suite · Reviewer: Opus 5.5

### critical
None.

### major
- `apps/macos/Sources/Souffle/LiveCorrection/LiveCorrectionController.swift:357-358`: live correction reads Souffle's own text fields and sends their line to Anthropic, while the comment at `:233-234` says Souffle « ne compte pas : on y règle, on n'y tape pas ».
  That exclusion covers only the recent apps list. `LiveCorrectionAppRules.mode` gives Souffle's own bundle ID the default mode, and Souffle never appears in « Apps récentes », so « Jamais » cannot be chosen for it.
  Failure scenario: live correction and the Notetaker on. The user renames a meeting « Licenciement de Paul Durand », or types three words in the Réunions search, and pauses for a second. The line goes to Anthropic, the words are underlined in Souffle's window, and Tab pastes a correction into the field.
  Checked in: `LiveCorrectionKeyObserver.swift:60` (the local monitor forwards keys typed in Souffle), `LiveCorrectionAppRules.swift`, `FocusedFieldRule.swift`, `FocusedTextContext.swift:194-201`, `TextBlock.swift:31`, and every text field of the app (table below).
  Direction: add Souffle's own bundle ID to what is never read, in `LiveCorrectionAppRules` with a test, so that reading, underlining and applying all refuse it.

- `apps/macos/Sources/Souffle/App/AppDelegate.swift:111-122` and `:138-141`: « Quitter Souffle » during a recording, or while one is closing, never closes the meeting. Only `history.flush()` is waited for, and nothing tells the recorder.
  Failure scenario: the user stops a one-hour meeting and quits within the next seconds, while the last words are still arriving (up to 10 s). The final write never happens, the row stays `recording`, and the next launch marks it « Interrompue ». The last unsaved segments (up to 5 s, plus the words still arriving) are lost and no notes are asked for. Quitting in the middle of a recording does the same, without a question or a message.
  What limits it: the rest of the transcript is kept, and « Écrire le compte rendu » is offered on the interrupted meeting.
  Checked in: `MeetingRecorder.swift:148-166` and `:323-334`, `Notetaker.swift:54` (`shutDown` does not stop the recorder and is not called at quit), `StoredMeetings.swift:67`, `MeetingDetailView.canWriteNotes`. The Notetaker plan only covers a force-quit.
  Direction: at quit, stop the recorder and wait for its final write inside the existing 3 s, with a shorter budget for the last words. The notes can be asked for at the next launch.

- `apps/macos/Sources/Souffle/Home/Panes/SettingsPane.swift:26-28`: the merged app shows « Compte » to everyone, but the release address is `https://api.souffle.invalid` (`SouffleAPIRequest.swift:16`), so signing in can never work.
  Failure scenario: this merge request is merged and a build is given to someone. They type their e-mail, click « Recevoir le lien » and read « Impossible de joindre Souffle. Vérifiez votre connexion à Internet. », with a working connection.
  Checked in: `SouffleServer.swift:9-11`, `SouffleAPIError.swift:67`, `tasks/server/plan.md:313` (the real address comes with phase 5).
  Direction: hide the section while the release address is the placeholder and no `serverURL` is set. That also keeps the next finding true until the server exists.

- `apps/macos/Sources/Souffle/Home/Privacy/PrivacyPane.swift:43-44`: « Souffle n'a pas de serveur : rien ne passe par nous » is false with an account, and « Ce qui part en ligne » has no line for it. Already number 7 of `ui-review.md`.
  Failure scenario: with a reachable server, signing in sends the e-mail, the Mac's name (often « MacBook de Claire ») and the app version, and every launch calls `GET /v1/me`. The page denies it, while Réglages says « effacé de nos serveurs ».
  Not critical today only because the release address leads nowhere. It becomes critical the day `releaseBaseURL` changes.
  `docs/architecture.md` decision 8 has the same error (« Never the user's name, e-mail »), and its modules table has no `Souffle/Account/`.
  Checked in: `AccountClient.swift`, `SouffleServer.swift`, `AccountModel.swift:68`. The server plan (`:127`) requires both texts to change, but no task of any phase lists Confidentialité or `architecture.md`; phase 3 only rewrites the onboarding.
  Direction: add the task to the server plan, as a condition of the address change. Text by state: own keys, or account.

### minor
- `apps/macos/Sources/Souffle/Meetings/Capture/SystemAudioCapture.swift:157-163` with `MeetingRecorder.swift:217-229`: « Son du Mac bloqué ? » can replace « autorisé » after sound was captured in the same recording, and stays until the next recording or resume. « Sound captured » is noted once per capture; 5 s of zeros later win.
  Failure scenario: in a call everyone goes quiet, the call app keeps its output open on digital silence for 5 s, and Réglages then says the recording « n'a capté que du silence ». A dictation over 5 s would do the same if the tap follows the Mac's mute (see UNVERIFIED).
  Direction: once a capture has delivered real sound, stop looking for a refused permission in it.
- `apps/macos/Sources/Souffle/Home/Privacy/PrivacyPane.swift:76`: « Rien n'est jamais dicté dans un champ mot de passe : ni audio envoyé » is not true during a recorded meeting.
  Failure scenario: a recording runs, the user holds `fn` in a password field and speaks. The dictation is cancelled, but the meeting's microphone sends the same words to ElevenLabs and keeps them as « Moi ». More widely, a dictation made during a meeting stays in its transcript even with « Garder aussi le texte » off. Mathis accepted that behaviour (Notetaker plan, line 27); the page does not say it.
  Direction: one sentence in the « Réunions » line: what you dictate during a recording is part of the meeting.
- `apps/macos/Sources/Souffle/Dictation/Audio/OutputDevice.swift:11-41` and `apps/macos/Sources/Souffle/Meetings/Capture/HALProperty.swift:12-44`: two sets of Core Audio helpers (address, fixed-size read, device UID, default output), one per branch.
  Direction: `OutputDevice` reads through `HALProperty`. No other duplicate found.

## The five questions

### 1. Conflict resolutions: nothing lost
Each merged file was compared line by line with its three parents. Every missing line is a signature or comment rewritten to hold both sides, except `NSApp.applicationIconImage`, removed on purpose on `main` (f612495). `AnthropicClient` and the files it relies on are the same on both sides. Launch order, menu items, URL handling, `Info.plist`, `socle.json`, the icons and their files are complete.

### 2. Dictation during a recorded meeting
- The listeners do not feed each other. Mounting the tap may announce a device change to `OutputMuter`, which acts only if it holds a cut, and never gives the sound back during a dictation. Muting does not change the default output, so the tap is not remounted.
- Whether the tap still hears the others while the Mac is muted cannot be read in the code: see UNVERIFIED.

### 3. Souffle's own fields, live correction on

| Field | Read? | Sent? |
|---|---|---|
| Meeting title `MeetingDetailView.swift:85`, voice name `MeetingTranscriptView.swift:78` | yes | from 3 words |
| Search in Réunions and Historique `SearchField.swift:18` (a plain `TextField`, not the excluded search type) | yes | from 3 words |
| Dictionary `WordsSection.swift:12`, shortcuts `ShortcutsSection.swift:31,35`, onboarding trial `TryStep.swift:16` | yes | from 3 words |
| ⌘K `PaletteView.swift:35` | over Souffle's window: yes; over another app: see the addendum | from 3 words |
| Sign-in e-mail and code `AccountSection.swift:46,66` | yes | no: one word, or no letter |
| API keys `KeyRow.swift:20` | no: secure field | no |

A recording in progress changes nothing to what live correction reads in other apps.

### 4. Quitting and crashing

| | Quit | Crash |
|---|---|---|
| History | waited for, 3 s at most | transactions already written are kept |
| Sound | given back first in `applicationWillTerminate`, main thread held 1 s at most | given back at the next launch, at the end of `applicationDidFinishLaunching` |
| Tab tap | stopped just after, without waiting; its 0.5 s lease ends on its own thread even while main waits | goes with the process |
| Meeting | not closed (major above) | « Interrompue » at the next launch |

None blocks another without a limit: about 4 s at worst.

### 5. Confidentialité and Réglages

| State | False or missing |
|---|---|
| Nothing on, no account | nothing false; « Compte » cannot work |
| Live correction on | true for other apps; Souffle's own fields are read too, with no way to refuse |
| Notetaker on | the password sentence during a recording; nothing about dictations kept in the meeting |
| Sound cut | true; in a call the other people are cut too (decided by Mathis), which the setting does not say |
| With an account | « Souffle n'a pas de serveur »; no line for the e-mail, the Mac's name and the version |

## UNVERIFIED
- **The tap while the Mac is muted.** I expect it to capture before the output's mute, but neither the SDK headers nor the repo says so, and no plan covers it (the mute plan puts recorded meetings out of scope). If it does not, every dictation in a recorded call erases the others from the transcript for its whole length, and one over 5 s sets « Son du Mac bloqué ? ». The sound cut is on by default. Test 5.6 of `tests.md` reads the transcript « around » the dictation; it must read it **during**: a video playing, hands-free dictation for 10 s, then check that the video's words from those 10 s are there and that Réglages still says « autorisé ». To run before the merge.
- Whether macOS answers Souffle when it reads its own field through Accessibility from a background thread. If it refuses, the first major sends nothing, but its comment is still wrong.
- That the tap and its private device disappear after a crash: expected from macOS, not tested.
- `tasks/server/` has no `review.md`: the server branch's own review cannot be confirmed from the repo.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand.

## ALREADY SEEN
- `trap-monitor-sees-own-panels`: same family. The local monitor of `LiveCorrectionKeyObserver` also sees what happens in Souffle's own windows.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Answer of 2026-12-13
- Own fields read by live correction: fixed, Souffle is never read (`LiveCorrectionAppRules`, test failed before).
- Quitting during a recording: fixed, the meeting is written whole before Souffle leaves (2 s for the last words); its notes
  are asked for from the meeting afterwards.
- Found while fixing it: `waitForAll` did not hold its budget (a transcription that never ends blocked the closing of the
  meeting). Fixed, moved to `SouffleCore`, test failed before (3.1 s instead of 0.05 s).
- « Son du Mac bloqué ? » after real sound: fixed, sound captured once settles it (test failed before).
- Two sets of Core Audio helpers: one left, `System/HALProperty.swift`.
- « Compte » without a server, and Confidentialité: given to the branch `feature/complet-keyless`, to check at its merge.
- Sound cut during a recorded meeting: only a Mac can tell, test 5.6.

## Addendum of 2026-12-13, same reviewer
One path missed above, not covered by 06a0038. The fixes listed in the answer were not reviewed.

- UNVERIFIED, critical if it reproduces: typing in ⌘K over another app may send that app's line. The search panel takes the keyboard without making Souffle the frontmost app (`PaletteController.swift`, `.nonactivatingPanel`), and the local monitor (`LiveCorrectionKeyObserver.swift:60`) counts its letters as typing. After the pause, `readField` checks the rules and the process of the app behind. If macOS names the search field as focused, `FocusedFieldRule` refuses it and nothing leaves. If it names the field of the app behind, the line under its cursor goes to Anthropic although nothing was typed in it: the machine only holds back lines already handled or dictated.
  Test, with 1.4: live correction on, a Mail draft written before launch, the cursor in a line with a mistake; ⌘K, type `devis`, wait 2 s. The log must show no `correction request app=com.apple.mail`.
  Direction, whatever the result: keys typed in one of Souffle's own windows or panels never start a read (local monitor).

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Re-review of the fixes, 2026-12-13
Commits 06a0038, 7b6c967, 735fb97 and c4c3e83, plus 1cf9a2e, which answers the addendum. Read only: no test suite, no
build, no launch. 8b26b28 (sound) is left to mute-review; « Compte » and Confidentialité to `feature/complet-keyless`.

**The four fixes do what they say. One defect came with `waitForAll`: cancelling a reader can stop a live meeting.**

### Findings
- [major, rare] `MeetingRecorder.swift:297`: a transcription that Souffle itself cancels can pass for a lost source.
  Since 735fb97, `waitForAll` really cancels the previous reader after 6 s (`CaptureSpan.swift:21`, called from `reopen`).
  The cancelled session ends with `CancellationError` (`ScribeLiveSession.swift:35`), which sometimes reaches the reader
  before the normal end of the stream. `read` then calls `lose`, and the meeting is still the active one.
  Scenario: the Wi-Fi drops while the output device changes. The capture restarts, the old session is in its 8 or 16 s
  reconnection pause, 6 s later it is cancelled: the recording stops, « Interrompue », in the middle of the call.
  Measured on a small program with the same stream and the real `WaitForAll.swift`: 12 errors in 10,000 cancellations.
  The old helper never did this: it waited for the whole pause.
  Direction: in the `catch` of `read`, do nothing when `Task.isCancelled`.
- [minor] `MeetingRecorder.swift:77` and `:113`: a meeting being created when Souffle quits is not covered. `closeForQuit`
  sees neither `active` nor `closing` and returns at once; the creation then opens the captures while Souffle leaves.
  `start` does not look at `quitting` either, so « Enregistrer » clicked during the 2 to 3 s of the quit starts a recording.
  Scenario: « Enregistrer », then ⌘Q before the file is written: an « Interrompue » meeting with nothing in it.
  No word is lost, hence minor. Direction: when `quitting`, `start` refuses and the creation opens no capture.
- [minor] `tasks/notetaker/plan.md:139` still describes the old silent detector. The test `soundResetsTheCount` was
  replaced by its opposite, as my review asked; only the plan is missing. Direction: one sentence there.

### `closeForQuit`, case by case
| Case | Result |
|---|---|
| Recording | Stopped, waited for, written |
| Already closing | Waited for too; its 10 s become 2 s from the quit |
| Paused | The pause is marked, then closed the same way |
| Being created | Not covered, see above |
| Final write done on return | Yes: the awaited task ends after the transaction, or after the failed-write path |
| Words already received at the cut | Kept: the readers deliver what is buffered before they end (replayed) |
| Order against `history.flush` | Both run at the same time, neither waits for the other; the 3 s reply stays the limit |
| 2 s inside 3 s | Holds, with about 1 s for the write. A session lasts 4 s after the last sound (`flushDelay`), so a quit while recording nearly always uses the full 2 s |

If the write ever overran that second, the transaction is not committed: « Interrompue », with the segments saved every 5 s.

### The rest
- `waitForAll`: the budget holds, nested included. Replayed: 0.31 s for a 0.3 s budget with a second reader waiting for
  the first, and 0.30 s when three readers are cut from outside. The old helper waited 2.1 s for a 0.1 s budget.
- `ActiveMeeting.swift` and `CaptureSpan.swift`: pure move, compared by `diff`. The only differences are the imports,
  the `private` removed from the classes, and the new `cutTranscriptions()`.
- 7b6c967: same behaviour, no helper left behind in either feature.
- 06a0038: correct. 1cf9a2e: the local monitor no longer counts a key typed in Souffle as typing, so ⌘K cannot start a
  read. My addendum is answered; test 3.13 confirms it on a Mac.
- c4c3e83: correct. Claude's title does reach the meeting when the user has not renamed it (`NotesUpdate.swift:22`), so the
  copied title is the one on screen.

### UNVERIFIED
- The time of the final write on a long meeting, against the second that is left: test 5.12 records 1 min only. Quit once
  during a recording of 30 min or more.
- The race above was measured on a replay, not on a real connection.
- Test 5.6 (sound cut during a recorded meeting) still decides the merge.

Max severity: major
VERDICT: ship: yes
Ship allowed: yes

## Answer to the re-review, 2026-12-13
- A cancelled transcription taken for a lost source: fixed, `read` stops there when its task is cancelled.
- A meeting being created when Souffle quits: fixed, the quit waits for the creation, and a meeting no longer wanted is
  removed before any capture (`RecordingStart`, test failed to compile before: the case had no name); `start` refuses
  during a quit.
- Notetaker plan: the silent detector described as it is.

## Review of 2026-12-13 (76c6ee3..d85ba0d)

Scope: live correction e119bc0, the Réunions page a47bd5d, the interface 1bc978b and d85ba0d. Read only: no build, no
test suite, no launch. The results quoted for `CorrectionRestraint` come from a Python port of the rule and of
`CorrectionDiff`, which gives the expected result on five of the repo's own fixtures; the Swift code itself was not run.

**The offsets are safe, but the new guard writes wrong words: « sncf », rightly corrected to « SNCF », becomes « sNCF ».**

### critical
- `CorrectionRestraint.swift:54-57`: only the first letter of a change goes back to lower case, so a right correction of an
  acronym or a brand at the start of a sentence becomes a wrong word, shown and then pasted. It applies outside mail and
  documents: chats, but also every browser and unknown app.

  | Typed | Model | Offered and pasted |
  |---|---|---|
  | `sncf en retard encore ce matin` | `SNCF en retard…` | `sNCF en retard…` |
  | `linkedin marche plus chez moi` | `LinkedIn marche…` | `linkedIn marche…` |
  | `ok. rdv demain a midi` | `ok. RDV demain à midi` | `ok. rDV demain à midi` |

  New in this range: before, the model's word was pasted as it was. No fixture has a capital after the first letter.
  Direction: give the small letter back only when the first letter is the word's only capital; otherwise keep the model's
  word. Test with the three lines.

### major
- `CorrectionRestraint.swift:37-46`: the end of the line is not kept open « quoi que réponde le modèle », as the header and
  `plan.md` say.
  - The line must end with a letter or a digit. `j'ai pas eu le temps ` (a space typed before the pause) with the reply
    `J'ai pas eu le temps.` pastes the final point and removes the space. Same point after an emoji or a bracket.
  - Only the last word is compared. `je vous écris concernant le` with `…concernant le projet` pastes « projet ».
  - Direction: ignore trailing spaces when looking at the end, give them back, and drop words added after the last typed one.
- `CorrectionRestraint.swift:44` with `LiveCorrectionMachine.swift:222` and `:484`: a right correction of the last word is
  thrown away, and never asked again once the word is finished.
  Sequence: `voici les deux voiture`, pause. The model answers « voitures », the guard takes it for a completed word, and
  the line is settled as clean. The user types a space and pauses: the settled key ignores trailing spaces, so nothing is
  asked. The test « once it is finished, it is corrected » calls the rule alone and does not see it. « Sur demande » has
  the first half too: the user asks, and nothing comes.
  Direction: do not settle a line whose last word was held back.
- `CorrectionRestraint.swift:34`: an opening sign that the model replaced, not lost, is put twice.
  `"bonjour" dit-il au client ce matin` in Mail, with `« Bonjour » dit-il…`, gives `"« Bonjour » dit-il…`.
  `...je sais pas` with `… je sais pas` gives `...… je sais pas`. `- rappeler` with `– Rappeler` gives `-– Rappeler`.
  The prompt asks to keep list markers, so it needs a model that disobeys; that is the case this guard exists for.
  Direction: put the marker back only when the new text starts with a letter or a digit.
- `Notetaker.swift:138` and `:142`: every meeting is read again from the disk every second during a whole recording, pauses
  included, once Réunions has been opened, even after leaving the page or closing the window.
  `followRecorder` now reads `recorder.isRecording`, so it observes `machine`, which each tick changes
  (`MeetingRecorder.swift:353`, `mutating func handle`). Each change calls `recordingChanged()`, then `reload()`: the list,
  then every meeting with its segments, its gaps and its notes, then a redraw of the page.
  Scenario: 60 stored meetings and a one-hour call: about 3,600 full reads, while the sound is being transcribed. The 5 s
  refresh of `MeetingDetailView.swift:51` is then useless. The cost was not measured.
  Direction: reload only when `recordingIDs` or `canStopRecording` really changed.
- `MeetingDetailView.swift:114` with `RecordingButton.swift:11`: the stop button of a meeting that is closing stops another one.
  Sequence: stop A, stay on its page; within the 10 s of its closing, accept the card of a new call (B). A's page shows
  « Arrêter l’enregistrement » again; a click stops B.
  Direction: the detail page needs to know which meeting is being captured, not only that one is.
- `RecordingButton.swift:11`: the same button changes meaning under the pointer, so a double click can do the opposite of
  what was asked. Found by reading; the timing was not measured.
  - Recording paused for a while, « Arrêter » double-clicked in the list: nothing is left to wait for, the closing takes one
    write, the button is « Enregistrer » again, and the second click starts a new recording.
  - « Enregistrer » double-clicked: if the captures open before the second click, it stops the recording that just started.
  Direction: ignore a click for about half a second after the previous one.

### minor
- `CorrectionRestraint.swift:54`: names at the start of a chat sentence are no longer corrected: `paris est loin`, `M. dupont`
  (the point of « M. » counts as the end of a sentence), and the English `i think`. The wish for small letters explains it; the
  plan does not say it.
- `CorrectionRestraint.swift:55`: `t'es là ?on arrive` with `t'es là ? On arrive` keeps the capital, because the change starts
  with a space.
- `RecordingButton.swift:19`: while a meeting closes, the window refuses to start another one (« Fin… », up to 10 s), while the
  menu accepts. The comment says they are the same gestures. The button also says « Fin… » while a recording is being created.
- `MeetingDetailView.swift:118`: « Copier la transcription » is disabled when empty but looks active; the other disabled
  buttons are dimmed.
- `DictationSettings.swift:55`: an ordinary space is left in « en anglais »…. `InterfaceTypographyTests` misses it because it only
  looks at a sign followed by a space or the end of the text.

### Checked, nothing found
| Point | Result |
|---|---|
| Offsets | Ranges come from whole tokens and stay in UTF-16; emoji and combining accents are not cut |
| Empty or blank answer, several lines | Refused as a rewrite or by the line break check; `TextBlock` sends one line, three words or more |
| Non-breaking spaces | An ordinary space proposed in place of a U+00A0 is cancelled |
| Only small-letter or final-point changes | The answer becomes « nothing to correct » |
| Register | Fixed words only; unknown apps and browsers are `casual`, so Gmail in a browser is too, as the prompt says |
| Escaping | The line goes between the tags as typed, as before this range; a typed `</paragraph>` is not escaped, and the JSON and rewrite checks still apply |
| Logs | Counts, app, outcome: no typed text. The bench sends only its corpus |
| Recording that fails to start | « La réunion n’a pas pu être enregistrée » on the right edge, nothing captured; without keys, Réglages opens |
| Double start | Refused by `starting` and `isRecording` |
| Title being edited, voice name, pending deletion, chosen passage | Kept in the model, untouched by a refresh; `finishRecording` does not rewrite the title |
| 5 s refresh | Stops with the recording or when the view leaves; the reload above does not |
| Retain cycles | None found: `stopRecording` holds the recorder, which does not hold the model; `onChunk` is now weak |
| `FlowLayout` | Width absent: one line. Width zero: one chip per line. No crash |
| `ActivityCalendarCard` | Width zero or negative: one week. `GeometryReader` gives a finite width |
| Changed tests | The two edited tests follow the new tag and the non-breaking space; nothing is accepted that was refused before |

### UNVERIFIED
- The Swift code of `CorrectionRestraint` was not run on these lines: the builds were reserved. Add them as tests first.
- How often the model gives these answers. « SNCF » and « LinkedIn » are ordinary right answers; the others are less common.
- The cost of the reload every second, and the timing of the double clicks, on a Mac.
- Scroll position while the transcript grows: nothing in the code moves it, not seen on a screen.
- Duplicates: `socle-quality` has no `quality` section for this repo; searched by hand, none found.

### ALREADY SEEN
- `trap-structure-check-counts-only`: same family. A guard says « whatever the model answers » and checks only one form of it.

Max severity: critical
VERDICT: ship: no
Ship allowed: no

## Answer of 2026-12-13 to the review above (25d36e1 and the commit « Meetings tab: stop only… »)

- Acronyms and brands: the small letter comes back only when the first letter is the word's only capital. Tests with the
  three lines.
- End of the line: judged on the whole line, spaces given back, signs and added words dropped. Tests.
- Last word held back: the line is asked again once a space ends it; an agreement the model names is corrected at once; on
  demand, the last word is corrected too. Tests, in the machine as well.
- Opening sign: put back only when it was lost, not when it was replaced. Tests.
- Meetings read again every second: only when the meetings in progress or the one being recorded change.
- Stop button: the page knows which meeting is being recorded (`MeetingsModel.capturedID`).
- Double click: the second click within 0.6 s does nothing.
- Minor: the window can start a meeting while another closes, like the menu; disabled white buttons are dimmed; the
  ordinary space and the hole in its test are closed. Names at the start of a chat sentence keep the small letter typed:
  intended, now written in the plan. `là ?on` → « ? On »: left.

Bench after the change, 3 runs of each corpus: `tune` 150 right, 9 missed, 3 wrong of 162; `check` 154, 7, 1. The wrong lines
(« ok » → « OK », « deploy » → « deploie », « parlé » → « parlées ») come from the model, not from the guard.

## Review of 2026-12-13 (fixes 25d36e1 and the tab)

Scope: 25d36e1 (live correction guard) and 49027dd (Meetings tab), read at be41a5d. The guard was replayed: `SouffleCore`
compiled on its own in a scratch folder, real Swift code, with the version before the fix (3a6840d) beside it. The tab was
read only, apart from the disabled button, which was drawn. « Model » below is the reply given to the guard, written by
hand: no request was sent.

**The trim of « added words » deletes the last word typed whenever its right correction is much longer. « je comprends
toujours pas pk » becomes « je comprends toujours pas ». New in 25d36e1. On demand, it is pasted without being shown.**

### critical
- `CorrectionRestraint.swift:83-87` (`droppingAddedWords`): the loop may drop the only word that replaces the typed one. It
  compares the distance to the typed word with and without the new word; against nothing, the distance is just the length of
  the typed word, so any correction that changes more letters than were typed is dropped, and the typed word goes with it.
  All replayed, same result in chat and mail; the first line also with a space at the end:

  | Typed | Model | Offered, or pasted on demand | Before 25d36e1 |
  |---|---|---|---|
  | `we should of` | `we should have` | `we should` | `we should have` |
  | `je comprends toujours pas pk` | `… pas pourquoi` | `je comprends toujours pas` | right |
  | `franchement je ne sé` | `franchement je ne sais` | `franchement je ne` | right |
  | `je sais pas ki c` | `je sais pas qui c'est` | `je sais pas qui` | `je sais pas qui c` |
  | `so where are u` | `so where are you` | `so where are` | right |
  | `merci à vous deux bcp` | `… deux beaucoup` | `merci à vous deux` | right |
  | `on se voit ce aprem` | `on se voit cet après-midi` | `on se voit cet après-` | right |
  | `voici le pr` | `voici le projet` | `voici le` | nothing offered |
  | `on se voit à la reu` | `… à la réunion` | `on se voit à la` | `… à la réunion` |

  The first seven are right answers from the model. The last two need a model that completes a word, the case the guard is
  for: the trim runs before `wordCompleted` (line 69, then 70), so a word typed up to less than half is deleted instead of
  held.
  Through the machine in `onDemand`: `we should of` pastes an empty text over 9..<12.
  The bench cannot see it: the guard run on the corpus's own expected answers, every line cut after each word (382 cuts),
  loses no word. The corpus has no such line.
  Direction: never drop the first word of the replacement when the typed range holds a word; look at the completed word
  before the trim, and compare without accents (`reu` is not a prefix of `réunion`, nor `etud` of `étudiants`). Test with
  the table.
- `CorrectionRestraint.swift:48`: a capital after a hyphen counts as « another capital of the word » only when the hyphen is
  in the same change. `jean-pierre arive demain` with `Jean-Pierre arrive demain` gives `jean-Pierre arrive demain`; same for
  `marie-claire` and `paris-nice`. Replayed, chats and unknown apps. Already there before
  25d36e1, but not on `main`: it is the critical of the last review (« sNCF »), closed for single words only. `L'Oréal` is right.
  Direction: look at the corrected line up to the next space, not at the change alone.

### major
- `LiveCorrectionMachine.swift:342` with `:221`: the held word is still thrown away when the line had another mistake.
  `holdsLastWord` is only read when nothing is offered. Replayed: `jai vu deux voiture`, model `j'ai vu deux voitures`
  (« orthographe »): `j'ai` is offered, accepted, the corrected line is settled as clean. A space and a pause:
  nothing is asked. « voiture » stays wrong until the text of the line changes. The same line without the first mistake is
  asked again, as the answer says. `:320` (line set aside) settles the same way, by reading.
  Direction: keep `holdsLastWord` in the suggestion and settle with the open key.
- `CorrectionRestraint.swift:97`: the « agreement » exception lets a half-typed word be completed, as soon as the model says
  « accord ». Replayed: `les personnes concern` → `concernées`, `elles sont all` → `allées`. Before, they were held.
  `voici les deux voitur` → `voitures` passes too. The header (« ni mot complété », « ici, c'est certain ») is then false: the model decides.
  Direction: the category alone must not let a completion through. A list of endings is not enough: `voitur` → `voitures`
  only adds `es`. Holding every longer last word is safe once the major above is fixed, since the line is asked again.

### minor
- `CorrectionRestraint.swift:63`: a closing quote or bracket is still added at the open end. `il a dit « oui` with
  `il a dit « oui »` is offered as it is; same with `"` and `)`. Replayed; already there before.
- `MeetingsModel.swift:100`: the 0.6 s is measured when the click is handled, not when it is made. `AudioCapture.start` opens
  the microphone on the main thread; if that takes more than 0.6 s (a Bluetooth headset, perhaps), the second click of a
  double click is handled after it, and may stop the recording that just started. Read; the time was not measured.
  Direction: use the time or the click count of the event.
- `CorrectionRestraint.swift:37`: a numbered marker is not a marker. `1. rappeler le client demin` with
  `Rappeler le client demain` loses `1.`. Replayed; already there before, needs a model that drops it.

### The findings of the previous review
| Finding | State |
|---|---|
| `sNCF`, `linkedIn`, `rDV` | Closed for single words, replayed; **not closed** for hyphenated names (critical above) |
| End of the line kept open | Closed for a space, an emoji, a bracket and added words; opened the critical |
| Last word held, never asked again | Closed only when it was the sole mistake (major above) |
| Opening sign put twice | Closed, replayed with `"`, `–` and `…` |
| Meetings read again every second | Closed, read: a tick changes neither value compared, so nothing is read again |
| « Arrêter » on a closing meeting stops another | Closed, read: disabled unless the page is that of the captured meeting |
| Double click | Closed in the ordinary case; the slow microphone is left (minor above) |
| Minor ones | Start while another closes, dimmed white buttons, non-breaking space and its test: closed |

### Checked, nothing found
| Point | Result |
|---|---|
| UTF-16 offsets | 200,000 random lines (emoji, flags, combining accents, non-breaking spaces, quotes): 191,507 corrections, pasting the edit always gives exactly the corrected line |
| Spaces typed at the end | Given back; the cursor follows |
| Joined words | `alafin`, `toutalheure`, `quelquechose` at the end: rightly split |
| Observation loop | None: `followRecorder` writes to the model before the tracking is set, and the previous one has already fired |
| Dimmed white button | Drawn: 40 % when disabled. No white button dims itself as well |
| Menu bar icon | Set before the early return, so it still follows every change of status |
| Starting while another closes | The old page stays on « Fin de la réunion… », the list offers « Enregistrer », then stops the new one |
| Tests | `CorrectionRestraint`, `LiveCorrectionMachine`, `InterfaceTypography`: 51 pass. None was weakened |

### UNVERIFIED
- How often the model expands `pk`, `bcp` or `rdv` in a chat: the prompt asks to keep the person's words. `we should of`,
  `sé` and `c` are plain mistakes it is asked to correct.
- The tab on a screen: double clicks, two meetings one after the other, the time to open a microphone.
- Duplicates: `socle-quality` has no `quality` section for this repo, so it checked nothing.

### ALREADY SEEN
- `trap-guard-rewrites-model-word`: second time, same family as `trap-structure-check-counts-only`. A guard that edits the model's answer instead of keeping or refusing it whole
  writes a line nobody wrote. A general test is worth adding: whatever the reply, no word typed may disappear unless the
  model removed it.

MAX SEVERITY: critical
CONFIDENCE: 0.9
VERDICT: ship: no
Ship allowed: no

## Answer of 2026-12-13 to the review above

The end-of-line rule was redone, not patched (`tasks/live-correction/plan.md`, « Tried and failed »): a change there is kept
or refused whole. The tests were red first (22 issues), 674 pass now.

| Finding | Done |
|---|---|
| critical, last word deleted | `OpenEnd.judge`: nothing is cut inside a change any more. The table is a test, plus a sentence the model finishes, typed up to every letter |
| critical, `jean-Pierre` | The other capitals are looked for in the corrected line, up to the next space. Test |
| major, held word lost after another mistake | `Suggestion.holdsLastWord`, used wherever a line is settled. Test, accepted and set aside |
| major, « accord » completes a word | Only one added letter may pass as an agreement; compared without accents. Test |
| minor, closing quote or bracket | Anything only added after the end is refused. Test |
| minor, slow microphone and double click | Measured on the event's time. Read only |
| minor, `1.` | Put back unless the reply starts with a number or replaced it. Test |

Changed on purpose: « concernant el » with « le projet » is now left alone until the next word, instead of being cut to « le ».

## Check of 2026-12-13 (017322e)

Scope: 017322e, read at b6ea0aa. Same method: the real Swift code of `SouffleCore`, compiled in a scratch folder, replies
written by hand. The double click was read; only `NSApp.currentEvent` was tried, in a separate small program.

**The previous table is right now, but a correction that moves a word to the end of the line deletes that word: « can you
tell me where is it » becomes « can you tell me where it ». Moved to the start, the word is written twice.**

### critical
- `CorrectionRestraint.swift`, `OpenEnd.judge`, first `guard`: whatever is only added after the end is refused, even when it
  is a typed word that the model moved there. Its removal, earlier in the line, is another change, and that one is kept.
  Replayed, same result in chat, in mail and on demand, where the line is pasted without being shown:

  | Typed | Model | Offered |
  |---|---|---|
  | `can you tell me where is it` | `… where it is` | `can you tell me where it` |
  | `tell me who are you` | `tell me who you are` | `tell me who you` |
  | `what time it is` | `what time is it` | `what time is` |
  | `je veux savoir où est il` | `… où il est` | `je veux savoir où il` |
  | `j'ai une rouge voiture` | `j'ai une voiture rouge` | `j'ai une voiture` |
  | `je t'appelle demain` | `Demain, je t'appelle.` | `Demain, je t'appelle demain` |
  | `on mange ensemble ce soir` | `Ce soir, on mange ensemble.` | `Ce soir, on mange ensemble ce soir` |

  The first five are right answers to ordinary mistakes; the last two need a model that rephrases. 3a6840d gave the first and
  the fourth right, 25d36e1 already lost the word; my previous review missed it. On random lines, 7,481 of 165,785 lose a
  typed word that the model had kept: 7,465 have a word moved, the 16 others the same thing by an insertion and a
  replacement. 268 have a word too many.
  In the last two, the final point replaces the moved word (second `guard` on `new.isEmpty`): the removal is refused, the
  addition at the start is kept.
  Cause: « kept or refused whole » is true of one change, not of two changes that go together.
  Direction: check the result, not each change. If a word typed and present in the model's answer is missing from the line
  offered, or is there once too often, refuse the whole answer. Test with the table and with random moves.

### major
- Same function, second `guard`: a last word that ends with an apostrophe is not seen as a word, so it may be completed, with
  the rest of the sentence. Replayed: `j'ai vu l'` → `j'ai vu l'homme`; `je pense qu'il faudra l'appeler avant d'aller à l'` →
  `… à l'école ce soir`; same after `d'` and `j'`. It needs a model that goes on with the sentence, the case this guard
  is for. The sentence of the test `finishedByTheModel` has no apostrophe. 3a6840d did it too.
  Direction: treat an apostrophe at the end as part of the word. Add a sentence with `l'`, `d'` and `qu'` to that test.

### minor
- Same `guard`: after `…` or `...`, the sentence may be finished: `je te rappelle…` with `je te rappelle demain.` is offered.
  Replayed; same kind of model as above.
- `CorrectionRestraint.apply`, the rewrite check, new in 017322e: it reads the line without its end spaces, the machine reads
  it whole. A rewrite for the first may not be one for the second, and the raw answer is then offered, guard skipped:
  `tu viens ya  ` (two spaces) with `tu viens il y a !` is offered with its final sign and without the spaces. Replayed; 18
  cases, all with two or three spaces at the end. Direction: judge the rewrite on the whole line, like the machine.
- `OpenEnd.judge`, `!new.isEmpty`: a last word corrected into a sign is refused, after a space and on demand too, so for good:
  `ca coute 10 e` → `10 €`, `5 pour cent` → `5 %`. Beyond the cost written in the plan. Replayed.
- `MeetingsModel.swift:102`: `NSApp.currentEvent` stays the last event handled (tried: still there a second later). A press
  that is not an event, VoiceOver for instance, then carries the time of the previous event: « Arrêter » pressed long after
  « Enregistrer », with nothing in between, is taken for a double click and ignored, however many times it is pressed. Read;
  not tried with VoiceOver. Direction: use the event's time only when it is a mouse click, else the present time.

### The seven findings
| Finding | State |
|---|---|
| 1. Last word deleted | Closed for a word replaced on the spot, the whole table replayed; still there for a moved word (critical) |
| 2. `jean-Pierre` | Closed, replayed with `marie-claire` and `paris-nice` |
| 3. Held word lost after another mistake | Closed, replayed: accepted, set aside with Échap, undone |
| 4. « accord » completes a word | Closed, replayed; the apostrophe is another way in (major) |
| 5. Closing quote or bracket | Closed, replayed |
| 6. Double click and slow microphone | Closed for the mouse, read; see the last minor |
| 7. `1.` | Closed, replayed |

### Checked, nothing found
| Point | Result |
|---|---|
| UTF-16 offsets | 200,000 random lines, moves included: 165,785 corrections, 0 wrong |
| Undo with a held word | The line given back is not asked again; with a space it is, and only the last word is offered |
| Automatic mode | Sure words, then the rest, then the held word after a space: right, with and without ⌘Z; the cursor follows |
| Tests | The same three suites: 56 pass. `concernant el` now expects another result; the plan states this cost |

### UNVERIFIED
- How often the model moves a word to the end. The prompt forbids reordering sentences, not words.
- The double click with a real mouse and with VoiceOver.

### ALREADY SEEN
- `trap-guard-rewrites-model-word`, third time. The test proposed last time (no typed word disappears unless the model removed
  it) finds this critical at once; it was not added.

MAX SEVERITY: critical
CONFIDENCE: 0.95
VERDICT: ship: no
Ship allowed: no

## Answer of 2026-12-13 to the check above

| Finding | Done |
|---|---|
| critical, moved word | `WordCount`: the line obtained is checked as a whole, each word as many times as in the typed line or in the answer, never fewer than both, never more than both. A word moved to or from the end is applied entirely, otherwise the answer is refused. The dictionary and « ignored » filter has the same check |
| the general test asked for twice | Added: 1,000 random answers (words moved, removed, replaced, added); it fails without the check |
| major, apostrophe | A word open on an apostrophe is not finished, on demand either. Test |
| minor, `…` | Signs replaced by words are refused. Test |
| minor, spaces hiding a rewrite | Both comparisons must pass. Test |
| minor, `€` and `%` | They count as words. Test |
| minor, VoiceOver | No more clock: the second click of a double click is the one macOS counts as such. Read only |

## Check of 2026-12-13 (9cf2f69)

Scope: 9cf2f69. Same method: the real Swift code of `SouffleCore` compiled in a scratch folder, replies written by hand or
taken from the corpus. The button was tried in a small separate window, off screen, with made-up mouse events.

**The moved words are right now, and no right correction of the corpus is lost because of the new check. But only words are
counted: « je te dois encore €10 », rightly corrected to « 10 € », becomes « je te dois encore 10 ».**

### Right corrections refused
The 60 corrected lines of the corpus, with the expected answer as the reply, cut after each word: 444 lines.

| Case | All applied | The last word waits, the rest is offered | Only the last word, it waits | Refused |
|---|---|---|---|---|
| Pause | 421 | 8 | 15 | 0 |
| Pause, the model adds a final point | 421 | 8 | 15 | 0 |
| After a space | 442 | 0 | 0 | 2 (minor below) |
| On demand | 444 | 0 | 0 | 0 |

The 23 that wait are the accepted cost: all are applied after a space. `WordCount` refuses none. Filter: the 67 changes of the
lines with several, dropped one at a time, never take the rest with them.

### critical
- `WordCount.swift:28`: signs and emoji are not counted. One that the model moves to the end is removed from its place and refused at
  the end, as words were. Replayed in chat, in mail and on demand, where the line is pasted without being shown:

  | Typed | Model | Offered |
  |---|---|---|
  | `je te dois encore €10` | `je te dois encore 10 €` | `je te dois encore 10` |
  | `le billet d'avion coûte $300` | `… coûte 300 $` | `le billet d'avion coûte 300` |
  | `on a fait %20` | `on a fait 20 %` | `on a fait 20` |
  | `tu viens ? demain` | `tu viens demain ?` | `tu viens demain` |
  | `trop bien 😂 ce soir` | `trop bien ce soir 😂` | `trop bien ce soir` |

  The first four are right answers; the last needs a model that moves an emoji, which the prompt forbids. The first line is new since
  017322e: 3a6840d and 25d36e1 gave `10 €`. My check of 017322e did not move any sign.
  Direction: count every token that is not a space. Tried in the scratch copy, that one line changed: the three amounts come out
  right, the same table on the corpus does not move, 159,478 random corrections lose no word. `ça va? toi` with `ça va toi ?` is
  then refused whole. Add signs and emoji to the words of the general test.

### minor
- `CorrectionRestraint.swift:12`, new in 9cf2f69: the first rewrite check compares a line that ends with a space with a reply
  that has none; the space counts as a change. On a short line it is enough to refuse a right correction:
  `je suis entrain de ` → `je suis en train de`, `Je voudrai réservé ` → `Je voudrais réserver`. Both pass without the space.
  2 of 444. Direction: give the typed spaces back to the reply before this check.
- `CorrectionFilter.keep`: two homophones corrected in place look like a move. `il à mangé a midi avec Kubernets`, with `à` left
  aside, loses every correction of the line, `Kubernetes` too. It takes a homophone ignored twice, or refused with Échap. Nothing
  wrong is written; 0 of the 67 on the corpus.
- `CorrectionAutomatic.split` does not go through `WordCount`, though the plan says « whatever led to it ». 8 of 33 random splits
  break the count between the two pastes, always an accent corrected on a word that has its twin in the line (`l'ecole`,
  `l'école`): no word is lost. This mode is not offered in the settings.
- Two changes that go together but hold no common word are still judged apart: `il a dit oui j'arrive` with
  `il a dit « oui j'arrive »` gives an opening quote alone; `moi je pense que je sais` with `… que je ne sais pas` gives
  `… que je ne sais`. Both need a model that adds what it should not.
- `je te rappelle...` (three points) with `je te rappelle demain.` is still finished; `…` is closed.
- `can you send me it` with `can you send it to me` is refused, on demand too. Nothing wrong is written.
- `tu as vu le film hier` with `Hier, tu as vu le film ?` leaves a space at the end of the line.

### The six findings
| Finding | State |
|---|---|
| critical, moved word | Closed: the whole table, about 20 more word orders in French and English, 163,574 random corrections: 0 word lost, 0 doubled |
| major, apostrophe | Closed: four sentences cut after every letter, nothing offered |
| minor, `…` | Closed for `…`, not for `...` |
| minor, spaces hiding a rewrite | Closed, 0 case left; opened the first minor |
| minor, `€` and `%` | Closed when the sign replaces a word or is already after the number; see the critical |
| minor, VoiceOver | Closed, apart from a press right after a double click with no event in between. Tried: the second click does reach the action with a count of 2 |

### Checked, nothing found
| Point | Result |
|---|---|
| UTF-16 offsets | 0 wrong in the 163,574 |
| Dictionary and ignored words | 115,917 random answers, one change dropped: 0 word lost or doubled |
| Automatic mode | 33 random splits: offsets right, alone then the rest always gives the answer. Undo and held word as before |
| Tests | `Correction…` and `InterfaceTypography`: 174 pass |

### UNVERIFIED
- The model's real answers: no request was sent. The corpus has almost no moved word.
- The button in Souffle itself, and with VoiceOver.

### ALREADY SEEN
- `trap-structure-check-counts-only`: a check that counts one kind of thing (words) misses the others (signs, emoji).
- `trap-guard-rewrites-model-word`, fourth time.

MAX SEVERITY: critical
CONFIDENCE: 0.95
VERDICT: ship: no
Ship allowed: no

## Answer of 2026-12-13 to the last check

- major, moved emoji or sign: `WordCount` counts everything but spaces. Tests with the two lines.
- minor, space at the end taken for a rewrite: the typed spaces are given back to the reply before the comparison. On the
  corpus cut after each word (1,266 lines), no right correction is refused after a space or on demand; 26 wait for the space.
- Left, they need a model that adds what it should not: « je te rappelle... » finished, a lone opening quote, « pas »
  dropped from « ne sais pas ». « can you send me it » stays as typed.

## Addendum of 2026-12-13 (f32ed14), same reviewer

The section « Check of 2026-12-13 (9cf2f69) » was committed in f32ed14 while I was still checking it. That first version said
« major, ship: yes ». I then replayed amounts (`je te dois encore €10` → `… 10`), a right answer turned into a wrong line, and
raised the finding to critical: the section above is the final text for 9cf2f69.

f32ed14 already fixes it. Everything was replayed on that commit, real Swift code:

| Point | Result |
|---|---|
| Amounts, `?`, emoji moved to the end | All right: `10 €`, `300 $`, `20 %`, `tu viens demain ?`, `trop bien ce soir 😂`; on demand too |
| A space at the end taken for a rewrite | Closed: `je suis entrain de `, `Je voudrai réservé ` are corrected |
| Corpus cut after each word, 444 lines | No right correction refused; 23 wait for the space |
| Random corrections | 162,135: 0 word lost, 0 doubled, 0 wrong offset |
| Dictionary filter, undo, held word, automatic mode | As on 9cf2f69 |
| Tests | `Correction…` and `InterfaceTypography`: 176 pass |

New, minor: `donne moi le` with `donne-le-moi` is now refused, on demand too; 9cf2f69 gave it. Nothing wrong is written.
Left, minor: those listed above, except the space at the end.

MAX SEVERITY: minor
CONFIDENCE: 0.9
VERDICT: ship: yes
Ship allowed: yes

## Review of 2026-12-14 (fresh context, Opus, `apps/macos`, 7962ece..350f153)

| # | Severity | Where | What happens | Fix asked |
|---|---|---|---|---|
| 1 | critical, proved | `SouffleCore/Notetaker/UserNotes/NoteEditing.swift:57-61`, `RichNotes.swift:22` | Pasted text ending in a lone `\r` makes a `\r\n` in the notes; select all, then a list button or Tab: endless loop on the main thread, during a call too | Step with `getLineStart`'s `end`; every line ending becomes `\n` on the way in |
| 2 | major, proved | `Meetings/MeetingsModel.swift:335` | Two actions ticked 150 ms apart: the first tick is undone, the report on screen being stale until the reload ends | One store operation for one action |
| 3 | major, proved | `SQLiteMeetingStore.swift:34,336` | `list()` reads every segment to count words nobody shows: 0.77 s at 200 hours | Delete the count |
| 4 | major, proved | `MeetingsModel.swift:203-220`, `MeetingsPane.swift:23,29` | Search normalises every transcript on the main thread at each key: 0.38 s at 50 hours, 1.5 s at 200 | Off the main thread, or the FTS index |
| 5 | major, proved | `RichNotes.swift:83,130` | Pasting `C:\\.config` or `\\d+` loses backslashes; old plain notes `2*3*4` too | Plain paste unless Souffle wrote the clipboard; old notes read as they are |
| 6 | major, proved | `MeetingNotes.swift:75-93` | « À ma façon »: the second of two sections with the same title, or one titled « actions », is never shown | Sections by place, not by title |
| 7 | minor, to decide | `AppDelegate.swift:321` | A chosen correction key is taken from every app, « Jamais » ones included; AGENTS.md only names Tab | Mathis |
| 8 | minor, proved | `KeyCombination.swift:72-75` | ⇧⌘4 and other macOS shortcuts are accepted | Refuse what `CopySymbolicHotKeys` lists |
| 9, 10 | minor | `MeetingsModel.swift:93,347`, `MeetingMenu.swift:35` | After a failure or a restart, « Réessayer » and « Réécrire » use another style than the one asked or shown | Keep the recipe with the failure; pass the one shown |
| 11 to 14 | minor, proved | `RichNotesTextView.swift:82-100,121,184`, `RichNotes.swift:38,143` | Copied notes carry `\\*`; ⌃K joins a marker; a pending accent is saved; « • [ ] » reopens as a box | See each |
| 15 to 17 | minor, read | `RichNotesTextView.swift:294`, `NoteLine.swift:22`, `MenuPanelController.swift:87` | A box cannot be ticked by keyboard; VoiceOver reads « № » and says nothing in the menus | See each |

Sound: 200,000 random notes round trip, no text in the logs, no password field read, deletion removes everything, silence
fed during a dictation. To cut: `MeetingsModel`, `AppDelegate`, `LiveCorrectionController`, `SQLiteMeetingStore`.

VERDICT: one freeze and one lost tick to fix first
Ship allowed: no

## Fixes of 2026-12-14 (810 tests pass)

| # | Done |
|---|---|
| 1 | Lines are stepped with `getLineStart`'s end; every line ending becomes `\n` on the way in. Tests with `\r`, `\r\n`, U+2028, U+2029, U+0085 |
| 2 | `MeetingStore.setDone`: one action, read again inside the transaction; a failure message stays |
| 3 | The word count is gone; a change reads one meeting again, not all of them |
| 4 | `MeetingsList` searches the FTS index after 120 ms without a key; whole words or their beginnings, in any order (« cret » no longer finds « secret ») |
| 5 | Notes to notes keep their Markdown through a pasteboard type of our own; from elsewhere, backslashes and `2*3*4` stay. Not done: old notes saved before the editor with `2*3*4` show an italic 3, nothing tells them apart |
| 6 | Sections are taken one by one, same title or not |
| 7 | Waits for Mathis |
| 8 | `GlobalHotKey.usedByMacOS` |
| 9, 10 | « Réécrire » passes the style shown. Not done: after a restart, « Réessayer » takes the style shown or the usual one, the one asked is not stored |
| 11 to 14 | No added backslash for other apps; ⌃K and ⌥⌦ at the end of a line take the next marker away; a pending accent is not saved; « [ ] » typed after a bullet stays text |
| 15 to 17 | ⌘↩ ticks the box; VoiceOver hears the number; the menus say the choice pointed at. Written, not heard with VoiceOver on |
