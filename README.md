# Souffle

Voice typing for macOS. Hold `fn`, speak, release: the text is formatted for the app you are in and pasted at the cursor. Double-tap `fn` for hands-free, press it once more to finish.
Optional correction mode for what you type on the keyboard: ghost-text suggestions accepted with `Tab`, and an on-demand polish of a selection.

Status: V1 in progress. Codename, may change.

## Design

Mock-ups (Claude Design canvas): https://claude.ai/artifact/KbwC7KK16FmENcbZyvb32w

## How it works (V1)

| Step | Choice |
|---|---|
| Trigger | `fn` held = push-to-talk, double-tap `fn` = hands-free. Passive `NSEvent` monitors: Souffle never intercepts the keyboard |
| Audio | AVAudioEngine, 16 kHz mono PCM, streamed while you speak |
| Transcription | Cloud, streaming, bring-your-own-key |
| Formatting | Claude (Anthropic API, bring-your-own-key), tone per app category |
| Context | Accessibility API: focused app, up to 500 characters around the cursor |
| Insertion | Pasteboard + synthetic `Cmd+V`, previous pasteboard restored |

Details: [`docs/architecture.md`](docs/architecture.md). Background research: [`docs/research/wispr-flow.md`](docs/research/wispr-flow.md).

## Build

Requires the Xcode Command Line Tools (Swift 6) on macOS 26 or later. No Xcode project.

```sh
./scripts/bundle.sh        # release build + dist/Souffle.app, ad-hoc signed
open dist/Souffle.app
```

On first launch: grant Microphone and Accessibility, then paste an ElevenLabs key (transcription) and an Anthropic key (formatting) in Settings. Keys stay in the Keychain.

## Test

```sh
./scripts/test.sh          # Swift Testing suites (SouffleCore), Command Line Tools only
```

## Share it

```sh
./scripts/make-dmg.sh      # dist/Souffle-<version>.dmg
```

- Default: signed with the local "Souffle Dev" certificate (ad hoc if it is missing), not notarised. Friends follow [docs/install.md](docs/install.md): one "Open Anyway" in System Settings › Privacy & Security.
- With an Apple Developer account: set `DEVELOPER_ID` and `NOTARY_PROFILE` (see the script header) to get a signed, notarised DMG that opens without warning. `notarytool` ships with the Command Line Tools.

Notes:
- The Command Line Tools ship no SwiftUI macro plugin, so the code avoids `@State` and uses Observation (`@Observable` + `@Bindable`) instead.
- Run `./scripts/create-dev-certificate.sh` once: builds are then signed with a stable local certificate and macOS keeps the Accessibility grant across rebuilds. Without it, the signature is ad hoc and Accessibility is asked again after every build.

## License

MIT
