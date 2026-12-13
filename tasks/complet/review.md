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
