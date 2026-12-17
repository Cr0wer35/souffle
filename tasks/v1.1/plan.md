---
validated: no
branch: feature/v1.1-smart-dictation
services: app
track: full
---

# v1.1: Souffle writes like you, in every app, without waiting

## Context
V1 (PR #7) dictates reliably: fn held or double-tapped, text pasted at the cursor, about 1.9 s after
release, 1.2 s of it in Claude formatting with Opus. Mathis asked (2026-12-11) for the roadmap to be
run autonomously: the smartest, smoothest dictation app possible. He is away: everything here must be
verifiable without him, and what needs his voice is listed for his return.

## Decisions
- Mascot and logo: track C, the cursor (a lime capsule with eyes, puffs of air); no beret; app icon on a light background (Mathis, 2026-12-12).
- Gamified but uncluttered: daily goal of 300 words, levels, a streak, six French-named badges measured on counts only, never on text (Claude, 2026-12-12; the goal is a default to tune after a week of use).
- Progress lives in its own local file `progress.json`, seeded from history once; clearing history keeps it; a reset button in Confidentialité (Claude, 2026-12-12).
- Small V1 items (formatting model, history text) land in PR #7; V1.1 lands in its own PR on `main`, opened as a draft after #7 (Claude, 2026-12-11).
- Formatting defaults to `claude-haiku-5-5`, effort low, with a Opus/Haiku choice in Réglages; Haiku has no server-side fallback, so the `fallbacks` field and beta header are sent only to models that take them (Claude, 2026-12-11, while Mathis was away; reversible in Réglages).
- History keeps the dictated text by default, local file only, toggle in Confidentialité; the dictated text stays in the clipboard after the paste, toggle in Réglages (Mathis, 2026-12-11: "pourquoi je ne vois pas ce que j'ai dit… mettre dans le presse-papier le texte"; replaces the earlier off-by-default choice).
- Terminals and code editors get the raw transcript, with no Claude call: verbatim is what they need, and it saves the formatting delay (Claude, 2026-12-11).
- Spoken commands ("nouvelle ligne", "nouveau paragraphe") are applied by code, not left to the prompt, so they behave the same every time (Claude, 2026-12-11).
- The personal dictionary stays on the Mac (UserDefaults), never in the Keychain; it is sent to Claude, and to ElevenLabs only if Scribe realtime takes key terms (Claude, 2026-12-11).
- Kept as is until Mathis's live check: double-tap fn for hands-free, microphone started at the press (Claude, 2026-12-11).
- Not in this chantier: Inter (download needs Mathis's yes), the Caret mode, local transcription, Sparkle; each is a project of its own.

## Hypotheses
- Haiku 5.5 at effort low formats a dictation in well under 0.5 s — to validate at Mathis's next dictations (stage timings in the log)
- After one "Always Allow", the Keychain no longer prompts across rebuilds signed with "Souffle Dev" (designated requirement is `certificate leaf`, checked 2026-12-11) — to validate at the next rebuild

## Tried and failed
- `airbnb/lottie-ios` from sources (2026-12-11): does not compile with the Command Line Tools alone, its SwiftUI code uses the `@Entry` and `@State` macros whose plugins ship only with Xcode. Switched to `airbnb/lottie-spm` (precompiled XCFramework). Retry only if the build moves to Xcode.
- Embedded `Lottie.framework` with the default hardened runtime (2026-12-12): dyld refuses it ("different Team IDs"), the self-signed "Souffle Dev" certificate has no Team ID. Fixed with `com.apple.security.cs.disable-library-validation`; remove it once signed with a Developer ID (roadmap step 5).

## Phases

### Phase 1: formatting is fast, and the user chooses its model
Services: app
Sensitive: yes (Formatting)
Structure: `Formatting/ClaudeFormatter` builds the request per model family; `System/Preferences.formattingModel`.
Interfaces: `FormattingModel` (haiku, opus) in Preferences; Réglages picker.
- [ ] Haiku default, effort low, no `fallbacks` for Haiku; Opus keeps fallbacks.
- [ ] Picker in Réglages.
Verification: `./scripts/test.sh`; a request body test per model; live: stage `format=` in the log at Mathis's next dictation.

### Phase 2: history can keep the text, and give it back
Services: app
Sensitive: yes (personal data on disk)
Structure: `DictationRecord.text` optional; `HistoryStore.keepsText`; Accueil rows copy the text.
Interfaces: `HistoryStore.keepsText`, `DictationRecord.text`.
- [ ] Opt-in toggle in Confidentialité, off by default; turning it off erases stored texts.
- [ ] Copy a past dictation from Accueil.
Verification: `./scripts/test.sh` (record decoding with and without text); `--render-screens` images.

### Phase 3: Souffle adapts to the app
Services: app
Sensitive: yes (Formatting, Insertion)
Structure: `SouffleCore/AppStyle` (bundle ID → style, pure, tested); the prompt receives the style; raw style skips Claude.
Interfaces: `AppStyle.for(bundleID:) -> AppStyle`.
- [ ] Styles: raw (terminals, code editors), message (Slack, Messages, WhatsApp…), mail (Mail, Outlook…), default.
- [ ] Raw style pastes the transcript with the spoken commands applied and no Claude call.
Verification: unit tests on the mapping; live: dictate in Terminal, Slack, Mail.

### Phase 4: spoken commands and the personal dictionary
Services: app
Sensitive: yes (Transcription, Formatting)
Structure: `SouffleCore/SpokenCommands` (pure, tested); `SouffleCore/Dictionary` normalisation; Réglages section to edit the words.
Interfaces: `SpokenCommands.apply(_:) -> String`; `Preferences.dictionary: [String]`.
- [ ] "nouvelle ligne", "à la ligne", "nouveau paragraphe" (and English equivalents) applied by code.
- [ ] Dictionary edited in Réglages, sent to Claude (and to ElevenLabs if supported).
Verification: unit tests on commands and dictionary parsing; live: dictate a name from the dictionary.

### Phase 5: a friend can install from the DMG
Services: app
Sensitive: yes (bundle and DMG scripts)
Structure: `scripts/make-dmg.sh`; `docs/install.md` for friends.
Interfaces: none
- [ ] DMG built, mounted, app signature checked inside.
- [ ] Install steps for friends, "Ouvrir quand même" included.
Verification: `make-dmg.sh`, `hdiutil attach`, `codesign -dv` on the mounted app; fresh-account test waits for Mathis.

### Phase 6: what Wispr Flow offers, in Souffle's own design
Services: app
Sensitive: yes (Formatting, Insertion)
Structure: `SouffleCore/{Snippets,Tone,DictationInsights}` (pure, tested); `Home/Panes/{Insights,Dictionary,Snippets,Style,Scratchpad}Pane`; `Home/Components/{SettingRow,PaneHeader}`; command mode in `DictationPipeline` + `ClaudeFormatter.command`.
Interfaces: `SnippetExpander.expand(_:with:)`, `Tone`, `AppStyle.toneFamily`, `DictationInsights(records:now:)`, `DictationRecord.speakingMs`, `DictationSession.isCommand`, `PasteInserter.copySelection()`.
Mathis asked (2026-12-11) for Wispr Flow's features. From the reverse-engineering notes (`wispr-flow-re/02-pipeline-reseau.md`): snippets and replacements are applied locally by regex after the LLM; command mode sends the selection and the spoken instruction; the scratchpad is a panel.
- [x] Snippets tab: trigger said → saved text, applied after Claude, triggers sent to Claude to keep them verbatim.
- [x] Style tab: tone (soigné, naturel, très décontracté) per family (messageries, e-mails, notes et autres).
- [x] Insights tab: time saved against typing at 40 wpm, words per minute, streak, top apps.
- [x] Dictionary tab (moved out of Réglages), Bloc-notes tab.
- [x] Command mode (Wispr's "Transforms"): fn + ctrl; with a selection Claude rewrites it, without one it writes at the cursor. Since 2026-12-14 a plain dictation over a selection that is an order (« améliore ce texte ») rewrites it too (`SelectionDictation`). When the app exposes nothing to Accessibility, the selection is read by a synthetic Cmd+C and the clipboard restored.
- [ ] Notetaker (meetings, system audio): not started, a chantier of its own.
Known risk: in an app that exposes nothing to Accessibility and copies the current line on Cmd+C with no selection (VS Code), a command without selection rewrites that line and inserts it.
Verification: `./scripts/test.sh` (50 tests) and `--render-screens` images reviewed — ran 2026-12-11; live: a snippet, a tone change in Slack, fn+ctrl on a selection in Notes and in Slack — pending.

### Phase 7: Souffle is alive and playful (night of 2026-12-11)
Services: app
Sensitive: yes (bundle script: embeds a framework)
Structure: Lottie (`airbnb/lottie-spm` 4.6.1, precompiled: the sources need SwiftUI macros missing without Xcode), embedded in `Contents/Frameworks`; our own animations as Lottie JSON generated by `packages/design/animations/generate.py` (`make animations`) into `apps/macos/Resources/Animations` (original, no third-party asset licence); `SouffleCore/Progress` (daily goal, level, achievements, pure and tested); `Progress/ProgressStore` (unlocked achievements in their own local file, so clearing history keeps them).
Interfaces: `AchievementRules.unlocked(...)`, `DailyGoal`, `Level(totalWords:)`, `ProgressStore.record(...)`, `AnimationView(name:)`, `Souffle --render-animations <dir>`.
Mathis asked (2026-12-11): Lottie, "gamifié à la Duolingo avec notre épuré", our own mascot. Guardrails: nothing new on the dictation path between paste and check mark; celebrations in the main window or a short flourish in the pill after the check; no notification permission; reduced motion shows the last frame still; original mascot (a lime "souffle"), nothing borrowed from Duolingo.
- [x] Lottie integrated and embedded; bundled app launches its render mode without crash.
- [x] Animation generator + mascot (idle, happy, sleepy), streak flame, confetti, goal ring.
- [x] Daily goal, streak flame, level, achievements (core + tests), Accueil header, achievements in Progression.
- [x] Celebration when an achievement unlocks, the level goes up or the daily goal is reached (main window only, queued while it is closed).
- [x] Three mascot and logo directions on a Claude Design board: Mathis chose C, the cursor (2026-12-12).
- [x] Own animated sidebar icons (line + lime piece that pops in), light app icon, cursor logo and menu bar icon.
- [x] Pages: Progression replaces Insights; Raccourcis (French) replaces Snippets; the scratchpad is removed (Mathis: "le bloc-notes sert à rien").
- [x] Live check by Mathis (2026-12-12): a dictation counts, the goal ring fills, a badge celebrates, the icons animate.
Verification: `./scripts/test.sh`; `Souffle --render-animations` frames reviewed; bundled app render mode runs; live check by Mathis.

## Out of scope
- Caret mode (ghost text, polish of a selection), local transcription, Sparkle updates: separate chantiers.
- Inter: waiting for Mathis's yes to download it.

## Rollback
Revert the V1.1 PR. `defaults write com.cr0wer35.souffle formattingModel claude-opus-5-5` restores Opus without a rebuild.

## Open questions
- Keep the dictated text in history by default? — recommended: no, opt-in (Mathis)
- Haiku or Opus by default after measuring? — recommended: Haiku if the formatting quality holds on real dictations (Mathis)
