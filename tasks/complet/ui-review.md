# Interface review, 2026-12-13

Every screen of `--render-screens` (63 images, branch `feature/souffle-complet`, b36d521) read against one list: aligned,
same component for the same thing, says what is true, light and quiet, nothing cut at 1000 × 660.
Not defects: yellow blocks and empty areas are AppKit views, Lottie icons and scroll content the renderer cannot draw.
**State, 2026-12-13 evening**: every page rendered again at 1000 × 660 and 1440 × 900. Fixed: 1 to 9, 12, 14 to 16. 10: black
buttons are gone, the small grey system buttons inside the cards of Réglages stay. Left on purpose: 11, the recording card and the dictation pill stay black (Mathis
has not chosen; buttons and the drag chip are light now). 13: the warning now sits inside its card. Never seen on a real screen: the animations, the
switches, the text fields, the menu.
Sketch of the result (menu, Accueil, Progression, Réglages, meeting card), for Mathis to accept or refuse:
https://claude.ai/artifact/21vuNdv2GrkNwX6WuiSZmM

## Wrong: to fix

| # | Where | What is seen | Fix |
|---|---|---|---|
| 1 | Accueil, « Par jour » | The card is 30 pt taller than its two neighbours and comes close to the greeting | Bars take the height left instead of a fixed 110 pt (`HomePane.swift`, `WeekBarsCard`) |
| 2 | Progression, four figures | The four cards need 310 pt in a 290 pt frame: they go past « Où vous dictez » and touch « Activité » and « Badges » | One grid whose rows set the height, no fixed 290 (`ProgressPane.swift`) |
| 3 | Progression, « Activité » | The calendar stops at 60 % of the card | Squares sized from the width, or more weeks |
| 4 | Progression, badges | « Cent fois sur le métier » takes two lines, its medal sits higher than the others | Align the medals on top |
| 5 | Accueil, « Récemment » | The text starts at a different place on each row, after a label of variable width | App name in a fixed column, or under the text as in Historique |
| 6 | Plume, learned words | Words spread on a grid with uneven holes | Words one after the other, wrapped |
| 7 | Confidentialité | « Souffle n’a pas de serveur : rien ne passe par nous », false for a signed-in user | Wording follows the access in use (server plan, phase 3) |
| 8 | Onboarding, first page | « Souffle ne demande que le micro et l’Accessibilité. Rien d’autre. », false once an e-mail is asked | Same (server plan, phase 3) |
| 9 | Meeting without notes, or being recorded | « Copier le compte rendu » when there is none; a renamed meeting was copied under Claude's title | **Fixed** on this branch (Notetaker plan, validated) |

## Not the same app: to bring together

| # | What | Proposal |
|---|---|---|
| 10 | Three kinds of buttons side by side in Réglages: black, lime, grey macOS | One main button (lime), one quiet button (white, thin border), red only to delete |
| 11 | Black in four places: « Coller une clé », onboarding buttons, the voice pill of the onboarding, the meeting tab on the edge; Mathis refused black backgrounds (« trop geek ») | Light cards everywhere, the mascot brings the colour; the paused meeting tab is already light |
| 12 | Deleting is red in Confidentialité, grey in Compte | Red in both |
| 13 | The warning block is narrower than the card below it | Same width |
| 14 | « Réunions › » in a meeting looks like a path and is a way back | « ‹ Réunions » |
| 15 | Empty Réunions: one grey line on a white page | The note-taking mascot, one sentence, one button to record |
| 16 | Réglages is 1,850 pt long: account, keys, dictation, formatting, meetings, permissions in one column | Same parts as Plume at the top (Dictée, Compte, Réunions, Avancé); keys under « Avancé » once signed in |

## Menu bar

Today, with everything on: a hint, Ouvrir, Réglages, Terminer la configuration, three lines of live correction, its status,
the Tab line, the meeting line, Quitter, plus the measuring tool in test builds. Proposed, seven lines at most:

```
Ouvrir Souffle                      ⌘O
Enregistrer une réunion                    (only with the Notetaker on)
─────────────
Correction en direct : Discrète     ▸      Pause 1 heure · Jamais dans Mail · Réglages de la correction
─────────────
Terminer la configuration…                 (only when something is missing)
Réglages…                           ⌘,
Quitter Souffle                     ⌘Q
```

The hint (« Maintenez fn… ») leaves the menu: it is already at the bottom of the window. An error of the correction (no
credit, refused key) takes the place of its title, instead of adding a line.
