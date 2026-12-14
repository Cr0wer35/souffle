# Live tests: one round, one app

One build holds everything: `apps/macos/dist/Souffle.app` of this branch. Claude follows the log and writes each result
here. Order: short and certain first, what needs a call or an account last. About 1 h 15, plus one real call.

Result column: `ok`, `no: <what was seen>`, or `later: <why>`. Nothing is called working before it is `ok`.

## 0. Before (2 min)
- Launch from the session (stops by itself after 15 min, the keyboard comes back whatever happens):
  `! pkill -f "sleep 900"; pkill -9 -x Souffle; sleep 1; ( sleep 900; pkill -9 -x Souffle ) & disown; open /Users/mfumel/perso/souffle/.worktrees/complet/apps/macos/dist/Souffle.app`
- AZERTY keyboard, live correction on, mode « Discrète ».
- Keep music at hand, and the AirPods in their case.

## 1. Dictation (5 min)
| # | Do | See | Result |
|---|---|---|---|
| 1.1 | Notes: hold `fn`, « On décale le point à jeudi quatorze heures », release | The sentence, punctuated, in about a second | |
| 1.2 | Ten short dictations, released fast | None ends with a dash, no last word missing | |
| 1.3 | A text selected, `fn` + `ctrl`, « plus court » | The selection is replaced by a shorter one | |
| 1.4 | ⌘K from Notes, then from a full-screen app, type `devis`, ↩ ; again, Échap | The right item opens; Échap returns to the app | |

## 2. Sound cut while dictating (10 min)
| # | Do | See | Result |
|---|---|---|---|
| 2.1 | Music on the speakers, hold `fn`, speak, release | Silence while speaking, music back before the text | ok (Mathis, 2026-12-13) |
| 2.2 | A quick tap on `fn` | No blink in the music | |
| 2.3 | Two taps (hands-free), speak, one tap | Silence until the last tap | |
| 2.4 | Mute the Mac, dictate | Still muted after | |
| 2.5 | Unmute during a dictation | The sound stays as you put it | |
| 2.5b | Music on; while speaking, press the mute key twice, release | The music stays off: your last action wins | |
| 2.5c | Music on; hold `fn` a little too long, then press an arrow. Ten times, on the speakers then on the AirPods. **Listen before touching anything** | The music is back each time, within a second | |
| 2.6 | AirPods in the ears: speak, put them away **while speaking**, release, dictate on the speakers, put them back. **Listen before touching anything** | Both have sound | ok (Mathis, 2026-12-13) |
| 2.7 | Same loss, then quit Souffle, AirPods back, launch Souffle | They have sound | |
| 2.8 | AirPods as microphone and output, dictate. **Listen before touching anything** | The text is right, the sound comes back. Three times: their profile changes when the microphone opens | ok (Mathis, 2026-12-13) |
| 2.9 | Dictate; meanwhile, in a terminal, `pkill -9 -x Souffle`; launch again | The sound comes back at launch | |

## 3. Live correction (20 min)
Type, stop, wait for the dotted line or the card.

| # | Where | Do | See | Result |
|---|---|---|---|---|
| 3.1 | Gmail (Chrome) | `les enfant sont partit a la mer`, then in one movement Tab and ` ok merci` | « … partis à la mer ok merci », no letter lost or moved | |
| 3.2 | Gmail | `Bonjour,` ↩ `je vous envoi le devis` Tab | « Copié, collez avec ⌘V »: nothing is replaced on two lines | |
| 3.3 | A sign-in page | `il on oublier sa` in the e-mail field, wait, Tab twice | The password field stays empty and no card shows in it | |
| 3.4 | Mail, first line | `je te renvoi sa demain matin` Tab | Corrected in place | |
| 3.5 | Notes | `je vais a la plage`, Échap, then ` demain` | « a » is not offered again | |
| 3.6 | Notes | Same line corrected with Tab, then ⌘Z | The text as typed, the cursor where it was | |
| 3.7 | Notes | After a correction, backspace at once | The last letter goes, nothing else | |
| 3.8 | Messages | `ta vu le match` Tab | « t'as vu le match »: no capital, no point, nothing sent | |
| 3.8b | Messages | `j'ai pas eu le temps, je fais ça ce soir` | Nothing: the line is right | |
| 3.8c | Mail | `je vous écris concernant le proj`, stop typing | « proj » is left alone | |
| 3.9 | Notes | Right click on the card, « Ne plus corriger » | The word is not offered again, and shows in Réglages › Correction | |
| 3.10 | Terminal, 1Password | Type a line with mistakes | Nothing at all, and nothing sent (Claude checks the log) | |
| 3.11 | Notes | Write for 10 minutes as usual | Count: useful, useless, wrong corrections | |
| 3.12 | Souffle | Type a sentence with a mistake in the search of Historique | No dotted line, no card: Souffle never reads its own fields | |
| 3.13 | Mail, cursor in a line with a mistake | ⌘K, type `devis`, wait 2 s, Échap | Nothing is underlined in Mail, and no request for Mail (Claude checks the log) | |
| 3.14 | Slack (app) | `je test la correction` | Nothing expected yet: Slack waits for the `web-fields` plan | |

## 4. Window (5 min)
| # | Do | See | Result |
|---|---|---|---|
| 4.1 | Open each page, at the smallest size then large | Nothing cut; the known defects are in `ui-review.md` | |
| 4.2 | Plume: add a word, a shortcut, change a tone | Kept after a relaunch, used by the next dictation | |
| 4.3 | Réglages: dictation key to ⌥ droite, dictate, back to `fn` | Both keys work in turn | |
| 4.3b | Réglages: go through the tabs Dictée, Correction, Réunions, Compte (only with a server) and Avancé; turn « Couper le son pendant la dictée » off, dictate with music on, turn it back on | Each tab opens at its top, nothing is cut at the smallest window size; the music keeps playing when it is off | ok for the sound setting (Mathis, 2026-12-13); tabs at the smallest size to see |
| 4.3c | ⌘K, type « son », then « clés », then « fautes » | Réglages › Dictée, › Avancé, › Correction are offered and open the right tab | no, 2026-12-13: what is typed is white on white in dark mode. Fixed, to try again |

| 4.4 | Click the menu bar icon, light then dark Mac | Seven lines at most: Ouvrir Souffle, Enregistrer une réunion, Correction en direct ▸, Réglages…, Quitter | |

## 5. Notetaker (25 min, plus a real call)
The full list, with its commands, is in `tasks/notetaker/plan.md`, « Live checks for Mathis ». The path that matters:

| # | Do | See | Result |
|---|---|---|---|
| 5.1 | Réglages › Réunions, switch it on | No macOS prompt; Réunions appears without a relaunch | |
| 5.2 | Join a Meet in Chrome | The offer within 5 s, on the right edge | to redo, 2026-12-14: the call was recognised but the card was open at 0 x 0, so invisible. Fixed (83ccd18) |
| 5.3 | « Enregistrer » | The macOS prompt for the system audio, now and not before | |
| 5.4 | Talk 10 min, with a video or someone on the other side | The mascot takes notes, the timer runs | |
| 5.4b | Nothing to do: Claude reads the log of the recording | "System audio: 44100 Hz (tap says 48000)" on the speakers, and no "Capture system restarted" | ok (2026-12-14, 10 min of a real Meet on the speakers): 44 100 Hz, no gap, 2 voices instead of 25 |
| 5.4c | On the Mac's speakers, no headphones: read the transcript | What the others say is not repeated under « Moi », and your own sentences are all there | no, 2026-12-14: three quarters repeated. Filter added, to try |
| 5.5 | « Pause » for 1 min, « Reprendre » | The timer stops, then goes on | |
| 5.5b | Open Réunions, click the recording | The transcript grows while people talk; « Arrêter l’enregistrement » is there | |
| 5.5c | Wi-Fi off for 20 s while people talk, back on | « Transcription interrompue, reprise… », then it goes on; what is missing shows as a gap, nothing is twice | |
| 5.5d | Right after 5.5c, in a terminal: `/usr/bin/log show --last 15m --info --predicate 'category == "meetings"' \| grep ping` | « answers pings ». If it says « answers no ping », a network gone silent without a cut is not seen; nothing else changes | |
| 5.5e | Nobody speaks for 5 s, then « Arrêter » | « Fin de la réunion… » for about 5 s, then « Réunion enregistrée »; no gap at the end | |
| 5.5f | Close the lid for 1 min during a recording, open it, speak | It goes on; the minute shows as a gap | |
| 5.5g | Right after « Arrêter » on the 10-minute call, in a terminal, a few times until « Compte rendu prêt »: `pmset -g assertions \| grep -i meeting` | « Saving a meeting », then « Writing meeting notes », then nothing | |
| 5.5h | When there is time: on battery, record without touching the Mac for 45 min (the screen goes off after 30), then `pmset -g log \| grep "Entering Sleep" \| tail -3` | No sleep during the recording, no gap | |
| 5.6 | **Decides the merge.** A video with speech playing, dictate hands-free for 10 s in Notes | The text is pasted; the words of the video **during** those 10 s are in the transcript, and Réglages › Réunions still says « autorisé ». If not: cutting the sound also cuts the others out of the recording, and it must stop during a meeting | |
| 5.7 | Hang up, or « Arrêter » | « Réunion enregistrée », then « Compte rendu prêt » | |
| 5.8 | Open it: summary, decisions, who does what; click a time | The right passage is highlighted | |
| 5.9 | Rename the meeting, « Copier le compte rendu », paste | Your title, not Claude's | |
| 5.10 | A YouTube video alone | No offer | |
| 5.11 | `pkill -9 -x Souffle` while recording, launch again | « Interrompue », what was said is kept | ok (2026-12-14, not on purpose): killed after 10 min, « Interrompue », the words kept up to about 12 s before |
| 5.12 | Record 1 min, quit with ⌘Q while recording, launch again | The meeting is complete, not « Interrompue »; « Écrire le compte rendu » is offered | |
| 5.12b | The same after a recording of 30 min or more | The same: the meeting is whole | |
| 5.13 | A real call with 2 to 4 people, told that notes are taken | Voices told apart usably | |

## 6. Account and dictation without keys
With Claude beside you: needs a local server with the two provider keys, then
`defaults write com.cr0wer35.souffle serverURL http://localhost:18080` (after: `defaults delete com.cr0wer35.souffle
serverURL`), and your own keys removed from the app. The account must be a `trial`: `friend` has no limit and hides 6.4.

| # | Do | Expect | Result |
|---|---|---|---|
| 6.1 | Sign in with the link of the e-mail, dictate ten times | the text is pasted, as fast as with keys | |
| 6.2 | Dictate, cancel while speaking (fn+Suppr), dictate again | nothing pasted, then a normal dictation | |
| 6.3 | Stop the server, press fn and speak | « Serveur Souffle injoignable » in under 3 s, before you release | |
| 6.4 | Start a meeting, plug in the AirPods, then pause and resume at once | the recording goes on, no « Limite du jour » | |
| 6.5 | Stop the meeting, start another within 4 s | it records | |
| 6.6 | Claude sets the text budget to 0, dictate | the text is pasted as spoken, « Collé tel quel : limite du jour atteinte » | |
| 6.7 | Claude ends the trial, press fn | « Essai terminé » while you hold the key | |

## 7. After
- Quit the test app, launch the usual one.
- Claude writes the results above, and fixes what is `no`.
