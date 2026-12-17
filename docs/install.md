# Installing Souffle (for friends)

Souffle is not notarised by Apple yet, so macOS asks for one extra confirmation the first time.
About two minutes, start to finish.

## 1. Install
1. Open `Souffle-<version>.dmg`, drag **Souffle** onto **Applications**.
2. Open Souffle from Applications. macOS says it cannot verify the developer: click **Done**.
3. Open **System Settings › Privacy & Security**, scroll down, click **Open Anyway** next to Souffle, confirm with your password.

## 2. Guided setup (in Souffle)
1. **E-mail**: Souffle sends you a link. Open it on this Mac, or type the 6-digit code from the same e-mail.
2. **Microphone**: allow.
3. **Accessibility**: click the button, switch Souffle on in the list. Souffle uses it to read the text around the cursor and paste.
4. **Key**: `fn`, or right `⌥` if `fn` already does something else.
5. **Try it**: hold the key, speak, release.

If you dictated with your own ElevenLabs and Anthropic keys, Souffle no longer uses them. It tells you so once, and nothing
leaves through our server until you accept; then you sign in with your e-mail. « Effacer mes clés de ce Mac », on that same
screen, removes them from the Keychain; they stay valid at ElevenLabs and Anthropic until you delete them there.

macOS then asks once to let Souffle read its Keychain item (your sign-in): type your Mac password and click **Always Allow**.

## 3. If `fn` opens the emoji picker or macOS dictation
System Settings › Keyboard › "Press 🌐 key to": **Do Nothing**.
If macOS Dictation starts too: Keyboard › Dictation › change its shortcut.

## Updates
Replace Souffle in Applications with the new version. Permissions stay granted.
macOS may ask once more for the Keychain: **Always Allow**.

## Uninstall
Quit Souffle (menu bar › Quitter), move it to the Bin. Sign-in, and old keys if you had some: Keychain Access, search "com.cr0wer35.souffle", delete.
