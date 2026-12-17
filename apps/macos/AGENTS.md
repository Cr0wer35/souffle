# Souffle for macOS

SwiftPM package. Swift 6, macOS 14+, built with the Command Line Tools alone: no Xcode project.

## Layout

| Folder | What |
|---|---|
| `Sources/SouffleCore/` | Pure logic, no AppKit, tested: fn state machine, typography, snippets, styles, progress |
| `Sources/Souffle/` | The app: `Dictation/` (hotkey, audio, transcription, formatting, insertion), `Home/` (main window), `Feedback/` (« Votre avis »), `Updates/` (a newer version is out), `Onboarding/`, `Pill/`, `Brand/`, `DesignSystem/`, `System/` |
| `Tests/SouffleCoreTests/` | Swift Testing suites for `SouffleCore` |
| `Resources/` | Info.plist, entitlements, fonts (Inter, OFL), Lottie animations |
| `scripts/` | `bundle.sh` (app), `make-dmg.sh`, `test.sh`, `create-dev-certificate.sh` |

## Commands (from this folder)

- `./scripts/test.sh` — tests; `--filter <name>` for one suite.
- `./scripts/meeting-bench/run.sh` — the real meeting recorder against a fake microphone, system sound and ElevenLabs:
  cuts, silent network, pauses, headphones, quota, crash. Run it after any change in `Meetings/`, `TranscriptionTokens`
  or `ScribeSocket`; `run.sh soak 3600` for an hour with random trouble.
- `./scripts/sound-memory/run.sh` — ten seconds: the conversion of the Mac's sound never reads memory macOS took back. Run it after any
  change in `PCMDownsampler`.
- `./scripts/web-fields/run.sh` — a word corrected in fourteen layouts of a web page (mail, lists, bold, mentions) and nine selections read, in a separate
  background Chrome. Run it after any change in `Dictation/Context/` or `ApplyCancelRule`.
- `./scripts/bundle.sh` — release build, `dist/Souffle.app`, signed with the local "Souffle Dev" certificate.
- Visual checks without launching the app (no permission asked, no Keychain read):
  `.build/debug/Souffle --render-screens <dir>` (every pane as PNG),
  `scripts/render-design.sh <dir>` (the same, plus every shared piece and animation, with the app's fonts),
  `--render-iconset <dir>`, `--render-animations <dir> Resources/Animations` (frame sheets). Render from the bundled binary when the view uses bundled resources.

## Traps

- The Command Line Tools ship no SwiftUI macro plugins: no `@State`, no `@Entry`, no `#Preview`. State lives in
  `@Observable` models used with `@Bindable`; environment keys are written by hand.
- `swift build` needs `--build-system native` with the Command Line Tools.
- `ImageRenderer` draws no AppKit-backed view (text field, menu) and no `ScrollView` content: the render modes draw windows
  through `OffscreenWindow`. That one leaves blank highlighted text over a shadow: floating pieces use `writePiece`.
- macOS ties Accessibility to the signature: build with the "Souffle Dev" certificate
  (`./scripts/create-dev-certificate.sh` once), or Accessibility is asked again after every build.
- Do not relaunch Mathis's running app to test; build elsewhere and use the render modes.

## Sensitive files (tests mandatory, see `.claude/socle.json`)

Hotkey, fn state machine, credentials, permissions, insertion, focused-text context, entitlements,
bundle and DMG scripts.
