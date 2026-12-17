# Installing Souffle (for friends)

About two minutes, start to finish. A Mac with an Apple chip, macOS 14 or later.

## 1. Install
1. Open **Terminal** (`⌘ Space`, type « Terminal », Return).
2. Paste this line, then Return: `curl -fsSL https://trysouffle.com/install.sh | bash`

It downloads the latest version, checks that it is signed by us, puts it in Applications and opens it. No password is asked.

Why the Terminal: Souffle is not notarised by Apple yet, and macOS blocks such an app when a browser downloaded it. With the
DMG from a browser, macOS says it cannot verify the developer: click **Done**, then **System Settings › Privacy & Security ›
Open Anyway**, and confirm with your password.

## 2. Guided setup (in Souffle)
1. **E-mail**: Souffle sends you a link. Open it on this Mac, or type the 6-digit code from the same e-mail.
2. **Microphone**: allow.
3. **Accessibility**: click the button, switch Souffle on in the list. Souffle uses it to read the text around the cursor and paste.
4. **Key**: `fn`, or right `⌥` if `fn` already does something else.
5. **Try it**: hold the key, speak, release.

If you dictated with your own ElevenLabs and Anthropic keys, Souffle no longer uses them: your texts go through our server, with
your account. The keys stay in the Keychain, unused (« Uninstall » says how to remove them), and stay valid at ElevenLabs and
Anthropic until you delete them there.

macOS then asks once to let Souffle read its Keychain item (your sign-in): type your Mac password and click **Always Allow**.

## 3. If `fn` opens the emoji picker or macOS dictation
System Settings › Keyboard › "Press 🌐 key to": **Do Nothing**.
If macOS Dictation starts too: Keyboard › Dictation › change its shortcut.

## Updates
Paste the same line again, with Souffle closed. Permissions stay granted.
macOS may ask once more for the Keychain: **Always Allow**.

## Uninstall
Quit Souffle (menu bar › Quitter), move it to the Bin. Sign-in, and old keys if you had some: Keychain Access, search "com.cr0wer35.souffle", delete.
