# Souffle

Voice typing for macOS. Hold `fn`, speak, release: the text is formatted for the app you are in and pasted at the cursor.
Optional correction mode for what you type on the keyboard: ghost-text suggestions accepted with `Tab`, and an on-demand polish of a selection.

Status: V1 in progress. Codename, may change.

## Design

Mock-ups (Claude Design canvas): https://claude.ai/artifact/KbwC7KK16FmENcbZyvb32w

## How it works (V1)

| Step | Choice |
|---|---|
| Trigger | `fn` held = push-to-talk, `fn` + `space` = hands-free (CGEventTap) |
| Audio | AVAudioEngine, 16 kHz mono PCM, streamed while you speak |
| Transcription | Cloud, streaming, bring-your-own-key |
| Formatting | Claude (Anthropic API, bring-your-own-key), tone per app category |
| Context | Accessibility API: focused app, up to 500 characters around the cursor |
| Insertion | Pasteboard + synthetic `Cmd+V`, previous pasteboard restored |

Details: [`docs/architecture.md`](docs/architecture.md). Background research: [`docs/research/wispr-flow.md`](docs/research/wispr-flow.md).

## Build

Requires the Xcode Command Line Tools (Swift 6) on macOS 26 or later. No Xcode project.

```sh
swift build -c release
./scripts/bundle.sh        # assembles dist/Souffle.app
open dist/Souffle.app
```

## License

MIT
