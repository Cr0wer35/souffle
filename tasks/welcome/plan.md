---
validated: yes (Mathis, 2026-12-17)
track: lean
branch: feature/welcome
services: macos
---

# welcome: everyone discovers what Souffle does, by trying it

## Context
Today's onboarding installs Souffle and tries one dictation. Rewriting a text by voice, live correction, meetings and Plume are
at most a line on the last screen. Mathis, 2026-12-17, after a first install: « personne ne découvre jamais qu'on peut avoir une
correction automatique », then « reprendre tous les écrans de l'onboarding pour tout faire découvrir à tout le monde ».

Mock-up: canvas « Souffle, le design », page « À construire », eight linked boards. Its SwiftUI is in this worktree, not committed:
`apps/macos/Sources/Souffle/App/ProposedOnboarding.swift`. Phase 1 turns it into the real screens and deletes it.

What the code says (read 2026-12-17):
- Live correction never runs in Souffle's own window (`LiveCorrectionAppRules.swift`, `souffle`): the step shows the demo of the
  Settings (`CorrectionDemo`), it is not a live trial.
- Turning it on goes through `HomeModel.setLiveCorrectionEnabled`, which starts it at once (`AppDelegate.liveCorrectionSettingsChanged`).
  Writing the preference alone would start nothing before the next launch.
- A rewrite is `SelectionDictation.Reply.rewrite` in `DictationPipeline`; a dictation over a selection replaces it.

## Decisions
- The path and its screens, as drawn on the canvas (Mathis, 2026-12-17): Installer (account, microphone, accessibility), Essayer (speak,
  rewrite, correct), then « C’est prêt »; and « À découvrir » on the home page.
- Live correction is proposed, never turned on silently: its step says that the typed paragraph is sent, « Activer la correction » is
  the main button, « Plus tard » the other. The privacy page promises it only runs when turned on (proposed by Claude, in the path
  validated by Mathis, 2026-12-17).
- The key is chosen on the « Parler » step, with its two macOS warnings; the « Touche » step goes away (same).
- Meetings and Plume are shown, not tried: past three trials, people stop reading (same).
- The line under the correction says « Souffle ne lit jamais un champ de mot de passe », not « jamais un mot de passe » as drawn: a password
  typed in an ordinary field cannot be recognised (Claude, 2026-12-17).
- What is done on the home card is deduced from what exists (correction on, a meeting kept, a word or a shortcut added). Only a first
  rewrite and the cross are stored, as two preferences, never with any text (Claude, 2026-12-17).
- A tile opens the thing itself: rewrite and correct reopen their onboarding step alone, meetings opens « Réunions », words opens « Plume »
  (Claude, 2026-12-17).
- Meetings are on by default (Mathis, 2026-12-17: « pareil pour la réunion […] je veux que par défaut il s'active »). On, Souffle only offers
  to take notes when a call starts: nothing is recorded and no permission is asked without a click. Turned off in the Settings, it stays off.
- The third example is « traduis en anglais », not « en anglais »: the fallback that copies a selection only knows the first (Claude,
  2026-12-17).
- Version 0.2.0: new screens. 0.1.1 is already public (Mathis, 2026-12-17).

## Hypotheses
- Souffle reads the selection of its own text field through Accessibility, so « plus court » rewrites the sample. First task of phase 1,
  with Mathis's voice on a test build. If not: the trial step hands its selection to the dictation directly, without
  Accessibility — validated (Mathis, 2026-12-17: checked first, with that way out)

## Phases

### Phase 1: on first launch, one speaks, rewrites a text and turns correction on without opening the Settings
Services: macos
Sensitive: no
Structure: `SouffleCore/OnboardingProgress` keeps the order and what may be left; `Onboarding/Steps/` gets `SpeakStep` (replaces `TryStep`
and `KeyChoiceStep`), `RewriteStep`, `CorrectionStep`; `Onboarding/Components/TrialField` is the field shared by the two trials. The
steps depend on `OnboardingModel`, never on the home page.
Interfaces: `OnboardingStep`: `signIn, microphone, accessibility, speak, rewrite, correct, done`, each with its `chapter`;
`OnboardingModel.turnOnCorrection: () -> Void`, given by `AppDelegate`, calls the home model's `setLiveCorrectionEnabled(true)`.
- [x] Check the hypothesis with Mathis's voice: a selected text in a Souffle field, « plus court »; write the result here. Known so far
      (2026-12-17): the sample is selected on arrival, when the window comes back and after « Remettre le texte », and a paste replaces it
      (hidden window); if the field cannot be read, the existing copy of the selection takes over for the three examples
      Result (Mathis, 2026-12-17): the sample was replaced by a shorter one, « C’est réécrit » shown. It stood there twice: 0.1.0 was
      still open beside the test app and pasted too, hence `SingleInstance`. Once more with one copy, when 0.2.0 is online
- [x] `OnboardingProgress`: the new steps, chapters, first pending step; tests changed first
- [x] Sidebar in two titled chapters and the last step; the progress segments go away, the sidebar says it
- [x] « Parler »: field with the keyboard, key choice on the same line, the two warnings under it only when they apply, success line
- [x] « Réécrire »: sample text, selected as soon as the step appears and again when the window comes back; three examples to say; once the
      text has changed, success line and « Remettre le texte »; « Continuer » always available
- [x] « Corriger »: the demo, « Activer la correction », « Plus tard », what is sent; already on: « C’est activé » and « Continuer »
- [x] « C’est prêt »: three cards, the question « Comment avez-vous connu Souffle ? », « Commencer »
- [x] Someone who had finished the old onboarding does not see it again
- [x] Delete `ProposedOnboarding.swift`, `TryStep`, `KeyChoiceStep`, `ProgressSegments` and what only they used; every step and state drawn by
      `ScreenRenderer`, which stops when one is taller than the window
States: « Réécrire »: waiting (text selected), done (success line); a refused or failed dictation is told by the pill, as everywhere,
and the text stays. « Corriger »: off, on.
Verification: `./scripts/test.sh` passes; `scripts/render-design.sh <dir>` draws every step, compared with the canvas; then on a test build with
fresh preferences: speak, « plus court » changes the sample, « Activer la correction », « Commencer », and a fault typed in Notes is
corrected without opening the Settings or relaunching.
Out of scope: the « Micro » and « Accessibilité » screens, unchanged.

### Phase 2: those who said « Plus tard », or already have Souffle, find the rest on the home page
Services: macos
Sensitive: no
Structure: `SouffleCore/Discoveries`: pure, which tiles are done and whether the card shows; `Home/Components/DiscoveriesCard`: the view;
`Preferences`: `hasRewritten`, `discoveriesDismissed`.
Interfaces: `Discoveries(hasRewritten:correctionOn:hasMeeting:hasWords:dismissed:)` with `done`, `isShown`;
`OnboardingWindowController.show(only: OnboardingStep)`, which closes after that step; `DictationPipeline` reports a rewrite through
`onRewritten`, after the paste.
- [x] `Discoveries` and its tests: none, some, all done, dismissed
- [x] The card between the figures and « Récemment »: « 1 sur 4 », four tiles, a tick on those done, the cross
- [x] Each tile opens its thing; the first rewrite, by dictation or with ctrl, ticks its tile, after the paste
- [x] Meetings on by default, off kept for who turned them off
- [x] Drawn in the renderer: one done, all but one, window at its smallest and large; a board for the canvas
- [x] Version 0.2.0 in `Info.plist`
States: at least one left: shown; all done or dismissed: gone, and it does not come back.
Verification: `./scripts/test.sh` passes; on a test build: turn correction on from its tile → ticked at once; rewrite a text in Notes → ticked;
add a word → ticked; the cross → gone after a relaunch.

## Out of scope
- Keeping the progress with the account, on the server: its own plan (a database migration).
- Updating in one click: its own plan.
- New features: everything shown here already exists.

## Rollback
No data to migrate. A fault after release: a new version with the previous screens and a higher number, since `install.sh` refuses an older
one. The two preferences are then ignored.

## Open questions
None.
