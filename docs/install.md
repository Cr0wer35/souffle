# Installing Souffle (for friends)

Souffle is not notarised by Apple yet, so macOS asks for one extra confirmation the first time.
About two minutes, start to finish.

## 1. Install
1. Open `Souffle-<version>.dmg`, drag **Souffle** onto **Applications**.
2. Open Souffle from Applications. macOS says it cannot verify the developer: click **Done**.
3. Open **System Settings › Privacy & Security**, scroll down, click **Open Anyway** next to Souffle, confirm with your password.

## 2. Guided setup (in Souffle)
1. **Microphone**: allow.
2. **Accessibility**: click the button, switch Souffle on in the list. Souffle uses it to read the text around the cursor and paste.
3. **API keys**: Souffle uses your own keys, billed to you.
   - ElevenLabs (transcription): elevenlabs.io › Developers › API keys, "Speech to Text" permission is enough.
   - Anthropic (formatting): console.anthropic.com › API keys. Formatting uses Claude Haiku by default: a small fraction of a cent per dictation.
4. **Try it**: hold `fn`, speak, release.

macOS then asks once to let Souffle read its keys from the Keychain: type your Mac password and click **Always Allow**.

## 3. If `fn` opens the emoji picker or macOS dictation
System Settings › Keyboard › "Press 🌐 key to": **Do Nothing**.
If macOS Dictation starts too: Keyboard › Dictation › change its shortcut.

## Updates
Replace Souffle in Applications with the new version. Permissions stay granted.
macOS may ask once more for the Keychain: **Always Allow**.

## Uninstall
Quit Souffle (menu bar › Quitter), move it to the Bin. Keys: Keychain Access, search "com.cr0wer35.souffle", delete.
