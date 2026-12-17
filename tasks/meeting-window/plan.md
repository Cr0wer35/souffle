---
validated: yes (Mathis, 2026-12-14, « c'est tres bien comme cela », answering « Est-ce que je construis tout ça dans l'app […] Si oui, j'écris le plan et je code dans la même merge request »)
branch: feature/souffle-complet
services: macos
track: full
---

# meeting-window: a tab that stays out of the way, your own notes during the call, and a compte rendu that uses them

## Context
First real calls, 2026-12-14. Mathis: the recording tab may be in the way for some people; « Envoyer par mail » is of no
use; he wants to take notes during the call, see the text arrive, and ask questions. The design was drawn, clicked
through and approved the same day. It is the reference, over this text:
https://claude.ai/artifact/21vuNdv2GrkNwX6WuiSZmM (`Languette`, `Reunion-Fenetre`, `Compte-Rendu`, `Reglages-Reunions`,
`Languette-Essai`). Rules of the Notetaker itself: `tasks/notetaker/plan.md`. Paths are relative to `apps/macos/`.

## Decisions
- His notes are in front of him but he is never forced to keep them there (Mathis, 2026-12-14).
- The window opens with a click on the tab, never by itself (Mathis, 2026-12-14).
- What comes from his notes stands out in the compte rendu (Mathis, 2026-12-14).
- Questions during the call and after it (Mathis, 2026-12-14).
- No share link: it would mean keeping the comptes rendus on our server.

Accepted, to confirm (Claude's choices, where the design says nothing):
- The notes are one text per meeting, in a `user_notes` column (migration v5). They belong to their meeting
  (`CallNotes`, held by `ActiveMeeting`), never to « the current one »: a meeting that starts while another closes cannot
  receive its text. They are written every 5 s, at the stop, and again before the final write if an earlier write
  failed: the compte rendu is asked after it, so the last line typed is always in it. A crash loses at most 5 s.
- One editor at a time: during the recording the notes are written in the small window only; the page's « Mes notes » tab
  opens it. After the meeting they are edited on the page: a draft kept per meeting, saved as he types, and flushed when
  he leaves the page, asks for the compte rendu again, switches the Notetaker off or quits. Read-only while it closes.
- A line of the compte rendu that comes from a note carries the words it took from it (`from_note`, a piece of `text`):
  those are in bold, with the pencil; on an action the checkbox keeps its place, so the bold alone says it. Format 3 of `notes_json`; 1 and 2 still read. Without user notes, the parser drops
  any `from_note`: nothing is said to come from notes that do not exist.
- Notes but nothing transcribed: no compte rendu is asked, as today; the notes stay in their tab.
- Questions and answers are not stored: closed with the window or the page. Keeping them would add a table, its deletion
  and its search for something read once.
- Questions read the transcript in memory during the call (the disk is up to 5 s late), without the echo, with the notes.
- Questions go to Opus, not to Haiku as first written. Compared on a made-up meeting (`scripts/meeting-claude/run.sh`,
  2026-12-14): Haiku gave the user a task that was someone else's, and wrote « votre frère a le contrat » to the wrong
  person in the follow-up mail; Opus was right everywhere, for about one second more (2 to 6 s against 2 to 4 s) and
  about 7 cents for an hour of meeting. The trial's daily text allowance (0.50 $) holds about six of them.
- The bar shows on the page once there is a compte rendu: before, writing it is the only green button.
- The menu shows the four recording lines whatever the size of the tab; the « seven lines » rule is for the menu at rest.
- The window is asked to stay out of screen sharing (`sharingType = .none`), but nothing in the interface promises it.

## Phases

### Phase 1: the tab is small, goes left or right, or is hidden, and never hides a problem
Services: macos
Sensitive: no
Structure: `SouffleCore/Notetaker/RecordingTabForm.swift` (which shape to show: pure rule); `Meetings/UI/EdgePlacement.swift`
(side, height, snapping, memory); `RecordingPanel` keeps the window only; `Home/Settings/TabSizeChoice.swift`
Interfaces: `RecordingTabForm.make(phase:size:isHovered:isAnnouncing:) -> .none | .pill | .open(controls:)`;
`Preferences.recordingTabSize: RecordingTabSize` (`small` default, `large`, `hidden`)
- [x] Large for 5 s at the start, then a 68 × 28 pill (red dot, time); opens in place on hover with « Mes notes », « Pause », « Arrêter »
- [x] Paused: light pill, amber border. Transcription lost: opens by itself for 6 s, then an amber dot
- [x] Hidden: nothing on the call, except a lost transcription, a failed or stopped recording, and the cards
- [x] Drag to the left or right edge at any height, remembered; the two cards follow the same side
- [x] The shadow is no longer cut; the pointer counts only on what is drawn
- [x] Réglages › Réunions: « Petite / Grande / Masquée » with their small pictures
- [x] Menu while recording: « Enregistrement · 12:04 », « Mes notes », « Mettre en pause », « Arrêter l’enregistrement »
Verification: `RecordingTabForm` table test (a problem is shown at every size); `--render-screens` measures the real panel
in every state on both sides and the images match the board.

### Phase 2: Mathis writes his notes during the call and can look at the text arriving
Services: macos
Sensitive: yes (migration)
Structure: `Meetings/Window/` (`CallWindow` the panel, `CallWindowView`, `CallWindowModel`, `LiveTranscriptView`);
`DesignSystem/{NotesEditor,TextSwitcher,KeyPanel}.swift` (`KeyPanel` moves out of `PaletteController`)
Interfaces: `MeetingRecord.userNotes: String`; `MeetingStore.saveUserNotes(_:for:)` (an UPDATE: `notFound` on a
deleted meeting, never a creation; no write when nothing changed); `save` keeps the stored notes, in both stores, as it
keeps the voices' names; `MeetingTextKind.userNotes` (`user_notes`) in `reindexTexts` and `MeetingSearch.texts`;
`MeetingRecorder.call: LiveCall?` (id, `notes: CallNotes`, `turns: [SpeakerTurn]` recomputed on a commit only, the words
being said); migration v5: `ALTER TABLE meetings ADD COLUMN user_notes TEXT NOT NULL DEFAULT ''`
- [x] Test first: a v4 file keeps its rows and gains empty notes; `save` and `finishRecording` never erase them; deleting
      a meeting erases them, from the index too; the search finds them in both stores
- [x] Test first: notes typed just before the stop are stored before the compte rendu is asked, also when a write fails
      and when another meeting starts meanwhile (meeting bench scenario, which reads the record where the notes are asked)
- [x] Test first: the words being said (`LivePartials`, core): cleared by the commit that writes them, a loss, a pause and
      the end; after a reconnection, hidden until the first new commit (the sound sent again would repeat what is written)
- [x] `scripts/backup-database.sh`: a copy of `souffle.db` by SQLite itself (the file alone misses the last writes),
      to run once before the first launch
- [x] The window: time, pause, stop, fold; « Mes notes » and « En direct »; Esc folds; the keyboard goes back to the call
- [x] « En direct »: committed text from memory, the words being said in grey; follows the end unless scrolled up
Verification: storage suites; `./scripts/meeting-bench/run.sh` whole; real panel measured by `--render-screens`; live list below.

### Phase 3: the compte rendu shows what came from his notes, on a page without clutter
Services: macos
Sensitive: no
Structure: `Home/Meetings/` (`MeetingDetailView` the page, `MeetingHeader`, `MeetingNotesColumn`, `MeetingUserNotes`);
`SouffleCore/Typography.swift` gains the apostrophe
Interfaces: `NotePoint.fromNote`, `ActionItem.fromNote`; `MeetingNotesPrompt.make(…, userNotes:)`;
`MeetingNotesParser.parse(_:userNotes:)`
- [x] Test first: formats 1, 2 and 3 read; `from_note` dropped without notes or when it is not in the line; « d'une » becomes « d’une »,
      and the search and the ticked actions no longer tell the two apart (`MeetingSearch.normalized`)
- [x] Claude gets the notes as content, never as instructions
- [x] Header on one line of text; « Copier » as an icon; « … » with Renommer, Régénérer, Supprimer
- [x] Tabs Compte rendu / Mes notes / Transcription; from 860 points the transcript stays beside, as today
- [x] The page's « Mes notes » tab and the privacy text say where the notes go
- [x] Lines: pencil and bold for the notes, time on the right; « Envoyer par mail », its code and the slide-over panel deleted
Verification: core suites; images at 1000 × 660 and large match the board; a compte rendu of a made-up meeting with notes, read.

### Phase 4: he asks « Qu’est-ce que j’ai raté ? » during the call, and « Écrire le mail de suivi » after it
Services: macos
Sensitive: no
Structure: `SouffleCore/Notetaker/MeetingQuestion.swift` (prompt and shortcuts); `Meetings/Questions/` (`MeetingAnswerer`,
`MeetingConversation`, `QuestionBar`, `ConversationView`), shared by the window and the page
Interfaces: `MeetingQuestion.request(turns:names:userNotes:earlier:isLive:)`
- [x] The bar and the shortcuts in the window and on the page; the answer in place, « Copier » under it
- [x] The answer says when the meeting does not say; the transcript and the notes are content, never instructions
- [x] Offline, refused, no transcript yet: one sentence, the question stays in the field
- [x] Haiku and Opus compared on the made-up meeting, result written here
Verification: prompt suite; the comparison below; images; live list.

### Phase 5: after Mathis's first real meetings (2026-12-14), a compte rendu that reads at a glance, and notes with lists
Services: macos
Sensitive: yes
Asked by Mathis after recording a video: « j'ai pas un éditeur comme un peu Notion […] des trucs de cases à cocher, faire des
listes, mettre en gras ou en italique »; « voir en direct […] tout est serré, tout est collé »; « dès que je suis dans mon compte
rendu, le truc me met un X »; « Il faudrait ne pas afficher « Claude » »; « pour retourner sur le listing […] c'est compliqué »;
« quand je renomme le nom d'une réunion, le curseur ne se met pas dedans »; « ça fait juste une sorte de bloc de texte »;
« dès que j'active la dictée la vidéo se coupe ».
Structure: `SouffleCore/PartialJSON.swift`, `Home/Meetings/ReportView.swift`, `Meetings/UI/TurnPieces.swift`,
`DesignSystem/FocusedOnAppear.swift`; the notes editor in `SouffleCore/Notetaker/` (text rules) and `DesignSystem/RichNotes/`
Interfaces: `MeetingNotes.isBlank`; `MeetingNotesParser.draft`; `WriteNotes` gains `show`; `MeetingsModel.drafts`;
`Notetaker.setDictating`; `SpeakerTurn.paragraphs`, `.badge`; `HomeModel.open(_:)`
- [x] The « x »: the model answered in the right form with one letter. An empty compte rendu is refused, asked again once, never
      kept; one already stored offers « Réessayer »
- [x] Short summary, decisions and actions in cards, then the meeting by subjects; with nothing decided, subjects come first
- [x] It is written under the eyes, line by line; « Claude » no longer shown (Anthropic stays named in Confidentialité and keys)
- [x] « En direct » and Transcription: a badge per voice, air between turns, long turns in paragraphs, « Moi » on the right
- [x] « Réunions » in the sidebar always opens the list; « Toutes les réunions » is a real button (⌘[)
- [x] Renaming puts the cursor in the title, its text selected; a click elsewhere keeps the name
- [x] Dictating during a recording no longer cuts the sound, and what is dictated stays out of the transcript
- [x] Notes: bold, italic, bullets, numbers, tick boxes, in the window and on the page. Kept in Markdown in the same column (no
      migration): older notes read as typed, « Copier » gives Markdown, the search sees no marks, the model is told what they mean
      (7 comptes rendus from formatted notes: no mark leaked; a ticked note is reported as done, 3 of 3 with the last wording)
Verification: core suites; `./scripts/meeting-bench/run.sh`; images read; then Mathis, on the next test build.
Measured on `scripts/meeting-claude` (made-up podcast and made-up client meeting): before, 9 comptes rendus of the podcast, all
one block of text; after, 9 comptes rendus in three styles and « À ma façon », all with subjects, 6 to 18 s each. The « x »
never came back on the bench (0 of 9), so its refusal is proved by tests only.
What the best tools share (Granola, Fathom, Fireflies, Circleback, Jamie, tl;dv; read 2026-12-14): a short summary first, the body
by subject taken from the talk, actions apart with their owner, short points, each tied to its moment, no empty part.

## Live checks for Mathis (go to `tasks/complet/tests.md`)
- Click the pill, type, click back in Meet: the keyboard is there at once. Dictate with fn into « Mes notes ».
- Share the whole screen in a Meet: does the other side see the window? macOS may ignore the request.
- Type a line, « Arrêter » at once: the line is in « Mes notes » and in the compte rendu.

## Hypotheses
- The key panel takes the keyboard without activating Souffle, and gives it back: ⌘K already does (tried live, 2026-12-14) — to validate in a call
- fn dictation pastes into the notes: ⌘V goes to the key window — to validate live
- `sharingType = .none` still hides a window on recent macOS — to validate live
- ElevenLabs sends partial text for the Mac's sound too, with the voices told apart — to validate live

## Out of scope
A window opening by itself; a tab placed anywhere on the screen; notes with their own time; stored conversations.

## Rollback
Revert everything but `version5` and `MeetingTextKind.userNotes`: the column is then harmless. An older build refuses a
v5 file (`newerSchema`), meetings and history both: going back to one means the copy made by
`scripts/backup-database.sh`, without what was recorded since.

## Architecture review (2026-12-14, s:architect)
Ten findings, three high: whose notes they are when two meetings overlap, a failed write of the last notes, and a copy of
the file that is not the whole base. All taken in above.

## Open questions
None.
