# Exploration: thin-app, dictation and correction (read at 0ef5721, 2026-12-16)

RAPPORT D'EXPLORATION, service macos. Aucun fichier écrit, aucun build lancé.

Intention : le prompt ne contenait pas d'intention de chantier. Les dossiers `tasks/server` et `tasks/windows` n'ont pas été lus. Un `grep` large a fait remonter par accident des lignes de `tasks/complet` et `tasks/server` : je ne les ai pas utilisées.

Convention de chemins : `S/` = `/Users/mfumel/perso/souffle/.worktrees/complet/apps/macos/Sources/Souffle`, `C/` = `.../Sources/SouffleCore`. Les lignes citées sont celles de ce worktree.

## 1. Où ça vit

### 1a. Dictée, du relâchement au collage

| Étape | Fichier:lignes | Réseau / pur / macOS | Données nécessaires |
|---|---|---|---|
| Relâchement : `finish()`, `markReleased`, pastille « processing » | `S/Dictation/DictationController.swift:232-243` | macOS (UI) | `session`, `Self.controlIsDown` (`NSEvent.modifierFlags`, `:136`) : ctrl tenu = mode commande |
| Queue micro de 200 ms, puis micro coupé | `DictationSession.swift:105`, `Controller:249-250` | macOS (AVAudioEngine via `AudioCapture`) | — |
| Revérification champ sécurisé | `Controller:254`, `Context/SecureFieldGuard.swift:9-15` | macOS (AX, budget 300 ms, `FocusedTextContext.swift:42`) | contexte lu à l'appui |
| Envoi de l'audio retenu, flux fermé | `Controller:259`, `DictationSession.swift:118`, `Audio/AudioGate.swift` | local | PCM retenu en mémoire |
| Commit + attente du texte final (timeout 10 s après le commit) | `Transcription/ElevenLabsTranscriber.swift:16, 55-91` | RÉSEAU : `wss://api.elevenlabs.io/v1/speech-to-text/realtime` (`C/Notetaker/ElevenLabsRequest.swift:36`) | langue `Preferences.languageCode` (« fr »), `keyterms` = dictionnaire filtré (`C/PersonalDictionary.swift:28`, 50 max, 20 caractères max), `no_verbatim` si `!formatsWithClaude` (`DictationSession.swift:74`) |
| Reprise si « busy » (avant tout octet lu) | `ElevenLabsTranscriber.swift:24-35`, `C/TranscriptionError.swift:79` | réseau | 3 essais au plus, 400 << n ms |
| Début de `process` : texte reçu, `CutOffWord.trimmed`, vide = « Rien entendu » | `S/Dictation/DictationPipeline.swift:25-31`, `C/CutOffWord.swift:6` | pur | — |
| Garde champ sécurisé (second contrôle) | `Pipeline:33-37` | macOS | contexte (`Task` lancée à l'appui : `DictationSession.swift:79`, `FocusedTextReader.read` `FocusedTextContext.swift:28`, AX, 300 ms, 500 caractères avant/après le curseur) |
| Branche commande (ctrl) ou dictée | `Pipeline:39-41` | — | — |
| Commandes vocales (« nouvelle ligne ») | `Pipeline:67`, `C/SpokenCommands.swift:24` | pur (`NSRegularExpression`) | — |
| Sélection cachée lue par ⌘C | `Pipeline:68, 118-126`, `PasteInserter.copySelection` `Insertion/PasteInserter.swift:86` | macOS (presse-papier, CGEvent ⌘C, attente jusqu'à 500 ms, 25×20 ms) | conditions : `formatsWithClaude`, aucune lecture AX du champ, `SelectionDictation.soundsLikeInstruction` (pur, `C/SelectionDictation.swift:17`), pas un terminal |
| Mise en forme Claude (sauf réglage coupé) | `Pipeline:71-81`, `Formatting/ClaudeFormatter.swift:9-23, 46-55` | RÉSEAU : Anthropic direct ou relais Souffle (voir §1c) | style (`AppStyle.forApp(bundleID)`), ton (`Preferences.tone(for:)`), dictionnaire, déclencheurs de snippets, contexte AX |
| Lecture de la réponse (marqueur `[REWRITE]`) | `C/SelectionDictation.swift:37-52` | pur | — |
| Retour des sauts de ligne de bord | `Pipeline:88`, `C/SpokenCommands.swift:64` | pur | — |
| Raccord (`Typography.fit`) puis snippets (`SnippetExpander.expand`) | `Pipeline:97`, `C/Typography.swift:23`, `C/Snippets.swift:22` | pur | `context.textBefore` (AX), `Preferences.snippets` (UserDefaults) |
| Collage | `Pipeline:44`, `PasteInserter.swift:26-65` | macOS : `NSPasteboard`, CGEvent ⌘V (`:141`), keycode selon la disposition clavier via Carbon `TISCopyCurrentKeyboardLayoutInputSource` / `UCKeyTranslate` (`:155`). Attente des modificateurs ≤ 300 ms (`:132`), restauration du presse-papier après 500 ms (`:13`) | `Preferences.keepsDictationInClipboard` (défaut true) |
| Après collage : `onPasted`, historique, progression | `Pipeline:46-53` | `onPasted` reste en mémoire ; historique et progression écrivent en local | `HistoryStore.append` (SQLite), `ProgressStore.record` (`progress.json`) |

### 1b. « Améliore ce texte » et réécriture à la voix (deux chemins distincts)

**« Améliore ce texte » (sans ctrl).** C'est une dictée normale. Elle emprunte les mêmes étapes que le tableau 1a, avec ces différences :
- `selectionCanBeRewritten` est posé par `FocusedTextContext.swift:82-87` (AX) ou par `Pipeline:123` (copie ⌘C).
- `ClaudeFormatter.format` ajoute `SelectionDictation.prompt` au prompt système (`ClaudeFormatter:18`).
- Une réponse `.rewrite` est collée telle quelle (`Pipeline:83-86`). Ni `Typography.fit` ni snippets ne s'appliquent.
- Une réponse sans marqueur est une dictée normale : elle remplace la sélection, avec raccord et snippets.
- Une réponse refusée ou vide lève `FormattingError.declined` (`ClaudeFormatter:19-21`).
- Le repli sur la transcription brute (`?? transcript`) n'existe que sans sélection (`:15`). Avec sélection, rien n'est collé en cas de refus. Un refus du serveur Souffle (`SouffleAPIError`) colle en revanche le texte tel que dit (`Pipeline:90-94`), y compris avec une sélection ? Non : le `catch` renvoie à `formatted = spoken`, donc le texte dit remplace la sélection. À confirmer par un test en situation.

**Réécriture à la voix (ctrl tenu).** Chemin `Pipeline:103-115`, `ClaudeFormatter.command:27-39`.
- La transcription brute sert de consigne : pas de `SpokenCommands`, pas de snippets, pas de dictionnaire de filtrage.
- Le prompt est `commandPrompt`, avec `<selected_text>`, `<text_before_cursor>` et `<text_after_cursor>`.
- Si l'app ne montre pas la sélection, ⌘C la lit (`Pipeline:105`).
- Un résultat nil lève `declined`. Sans sélection, la réponse passe par `Typography.fit` (`:114`). Avec sélection, elle est collée telle quelle.

### 1c. Choix du destinataire réseau (`ServiceAccess`)

- Enum à trois cas : `C/API/ServiceAccess.swift:3-25`.
- Les deux clés (ElevenLabs et Anthropic) présentes donnent `.ownKeys`. Sinon, une session donne `.souffle`. Sinon `.missing`.
- Lecture de `Credentials.access` : `S/System/Credentials.swift:23`.
- Anthropic : `C/AnthropicRequest.swift:7` pour l'URL directe `https://api.anthropic.com/v1/messages`. Le relais passe par `SouffleAPIRequest.urlRequest(.post, "v1/messages", session:)`, base `SouffleServer.baseURL` (`S/Account/SouffleServer.swift:9`). Valeur par défaut : `https://api.souffle.invalid` (`C/API/SouffleAPIRequest.swift:17`).
- Transcription : `ScribeConnector.withSocket`, `S/Dictation/Transcription/ScribeSocket.swift:24-55`.

## 2. Correction en direct (de la pause à la modification appliquée)

| Étape | Fichier:lignes | Réseau / pur / macOS | Données |
|---|---|---|---|
| Frappes vues passivement | `LiveCorrection/KeyGate/LiveCorrectionKeyObserver.swift`, `LiveCorrectionController.swift:279`, `C/LiveCorrection/TypingKeyRule.swift` | macOS (moniteurs NSEvent) | — |
| Machine : `.typing` à chaque vraie frappe | `C/LiveCorrection/LiveCorrectionMachine.swift:167-177` | pur | `Timing.idle = 0.8 s` (`:7`) |
| Tick toutes les 0,1 s, uniquement si `needsTick` | `Controller:57, 'updateTicking'` | macOS (Timer) | — |
| Pause écoulée : `readField` | `Machine:196-203` | pur | — |
| Règles par app avant lecture | `Controller:396-410`, `C/LiveCorrection/LiveCorrectionAppRules.swift:41-60` | pur | `Preferences.liveCorrectionAppChoices` (UserDefaults) : Jamais, gestionnaires de mots de passe, Souffle, terminaux et éditeurs de code seulement par choix |
| Suspensions (dictée en cours, pause d'une heure, sélection en cours) | `Controller:129-138, 'suspend'` | pur / macOS | `Preferences.liveCorrectionPausedUntil` |
| Lecture du champ | `S/Dictation/Context/CorrectionField.swift:28, 83` | macOS (AX hors thread principal, budget 300 ms) | fenêtre 2000 unités UTF-16 de chaque côté du curseur (`:23`). Pas de champ sécurisé, de recherche, ni d'une autre app (`:26-27`) |
| Choix de la ligne (`TextBlock.around`) | `C/LiveCorrection/TextBlock.swift:36-54` | pur | ligne entre deux sauts de ligne, 3 à 200 mots, au moins une lettre, pas coupée par la fenêtre |
| Raisons de ne rien demander | `Machine:222-247` | pur | `settled` (50 lignes max, mémoire), `DictatedLines` (32 dictées, mémoire, `C/LiveCorrection/DictatedLines.swift`), curseur peu fiable (relectures à 1 s et 3 s) |
| Requête | `Controller:421-446`, `S/LiveCorrection/LiveCorrector.swift:19-31` | RÉSEAU (Anthropic ou relais) | style de l'app (`startsWithCapitals` → `register`), `Preferences.correctionExtras`, `AppStyle.forApp(bundleID)` |
| Délai de la requête | `Machine:8` (5 s), `LiveCorrector.swift:8` (5 s) | pur | — |
| Après la réponse, dans cet ordre : `AnthropicResponse` | `C/AnthropicResponse.swift:17-40` | pur | — |
| puis `CorrectionReply.parse` | `C/LiveCorrection/CorrectionReply.swift:65-71` | pur | — |
| puis `CorrectionRestraint.apply` | `LiveCorrector.swift:28-30`, `C/LiveCorrection/CorrectionRestraint.swift:15-60` | pur | — |
| puis `habits.filter` → `CorrectionFilter.apply` | `Controller:448-475`, `S/LiveCorrection/CorrectionHabits.swift:14-18`, `C/LiveCorrection/CorrectionFilter.swift:9-18` | pur, mais lit UserDefaults (dictionnaire + mots appris) | `Preferences.dictionary`, `LearnedWords.kept`, `CorrectionMemory` (voir §6) |
| puis gardes de la machine (`replyArrived`) | `Machine:256-286` | pur | `refused` (`RefusedChanges`, 100 entrées, mémoire), `CorrectionDiff` (`isRewrite`, `keepsLineBreaks`), `settle` |
| Affichage : carte (`SuggestionPanel`) ou soulignements (`UnderlineOverlay`) | `Controller:'show'`, `'underline'` | macOS (AppKit, rectangles AX) | `Timing.cardLifetime = 15 s` (`Machine:10`) |
| Acceptation | `Controller:617`, `Machine:313` | macOS (tap de Tab, `⌥` droite : `KeyGate/AcceptKeyTap.swift`) | `Preferences.correctionGesture` |
| Application | `Controller:631`, `S/LiveCorrection/CorrectionInserter.swift:18-60` | macOS | relit le champ, vérifie `expected.isUnchanged`, sélection AX (budget 250 ms, `:13`), ⌘V, curseur remis |

Le mode automatique (`CorrectionAutomatic`) est codé mais non proposé dans l'interface (`C/LiveCorrection/CorrectionMode.swift:18`).

La correction de sélection (touche de correction avec du texte sélectionné) est un autre chemin : `S/LiveCorrection/Selection/SelectionCorrector.swift`, avec `SelectionPrompt`, `SelectionLines` et un délai de 25 s (`LiveCorrector.swift:10`). Elle n'est pas « améliore ce texte ».

## 3. Textes d'instruction envoyés à un modèle (zones dictée et correction)

Tailles : mesurées par script sur la source, après retrait de l'indentation et des `\` de fin de ligne. Les interpolations `\(…)` sont ajustées à la main.

| Texte | Où | Taille (caractères) | Variables |
|---|---|---|---|
| `systemPrompt` (dictée) | `ClaudeFormatter.swift:71-89` | 1159 | aucune (statique) |
| `SelectionDictation.prompt` | `C/SelectionDictation.swift:55-72` | 1497 (marqueur `[REWRITE]` inclus) | aucune. Ajouté au `systemPrompt` seulement si `selectionCanBeRewritten` |
| `commandPrompt` (ctrl) | `ClaudeFormatter.swift:91-102` | 755 | aucune |
| Message utilisateur dictée | `ClaudeFormatter.swift:57-69` | variable | `<app name bundle_id>` (macOS : `NSWorkspace.frontmostApplication`), `<style>`, `<dictionary>` (UserDefaults `dictionary`, `Preferences.swift:83`), `<snippet_triggers>` (UserDefaults `snippets`, JSON), `<text_before_cursor>`, `<selected_text>`, `<text_after_cursor>` (AX, 500 caractères max de chaque côté), `<transcript>` (ElevenLabs, après commandes vocales) |
| Message utilisateur commande | `ClaudeFormatter.swift:29-37` | variable | mêmes balises, sans `snippet_triggers`, avec `<instruction>` |
| `<style>` | `ClaudeFormatter.swift:41-43` | `AppStyle.instruction` : technical 255, message 144, mail 100, document 74, neutral 77. Ton : formal 72, casual 70, veryCasual 83 (`C/AppStyle.swift:26-39`, `C/Tone.swift:28-34`) | style depuis le bundleID (table dans le code, pas la base). Ton depuis UserDefaults `tone.<style>` (`Preferences.swift:98` environ ; défaut `AppStyle.defaultTone`). `technical` n'a pas de ton (`toneFamily` nil) |
| `CorrectionPrompt.system` (ligne) | `C/LiveCorrection/CorrectionPrompt.swift:16-62` | environ 4 200 (estimation : gabarit 3462 hors interpolations, plus exemples et règles variables) | `CorrectionExtras` (UserDefaults `correctionExtras`) : ponctuation et négation changent les règles et les exemples. Version `live-6` (`:5`) |
| Message utilisateur correction | `CorrectionPrompt.swift:71-73` | variable | `<paragraph register="written"|"casual">` + ligne. Le registre vient de `AppStyle.startsWithCapitals` (mail et document = written) |
| `SelectionPrompt.rewriting` | `C/LiveCorrection/Selection/SelectionPrompt.swift:8-29` | 1424 sans consignes | `Preferences.correctionInstructions` (UserDefaults, texte libre) ; une phrase de plus si elles parlent de vouvoyer (`:32-35`) |

Le dictionnaire n'entre pas dans le prompt de correction. Il agit après la réponse, comme filtre (`CorrectionHabits.filter:15`).

Il existe aussi des prompts pour les réunions (`C/Notetaker/MeetingNotesPrompt.swift`, `MeetingQuestion.swift`). Ils sont hors périmètre et non lus.

## 4. Modèles et paramètres de chaque appel

- Type : `FormattingModel`, `C/FormattingModel.swift`. `fast` = `claude-haiku-5-5` (défaut), `careful` = `claude-sonnet-5-5`. L'ancienne valeur `claude-opus-5-5` se relit comme `careful` (`:10, 15-17`).
- Dictée et commande : modèle choisi par l'utilisateur via UserDefaults `formattingModel` (`Preferences.swift:189`, passé à `ClaudeFormatter(model:)`, `Pipeline:136`). `maxTokens: 8000`, timeout 30 s (`ClaudeFormatter.swift:49`), effort `.low` par défaut (`AnthropicClient.swift:18`).
- Correction en direct : `FormattingModel.fast` fixe (`LiveCorrector.swift:7`), jamais le réglage utilisateur. `maxTokens = utf16/2 + 256` (ligne) ou `utf16*3 + 256` (sélection), timeout 5 s ou 25 s.
- Plafond de jetons dans le corps : `min(maxTokens, model.maximumTokens)`, soit 8 000 pour fast et 16 000 pour careful (`C/FormattingModel.swift:32-37`, `C/AnthropicRequest.swift:68`). Le commentaire renvoie à `server/src/relay/allowlist.rs`, que je n'ai pas lu.
- Réflexion désactivée seulement pour Haiku (`allowsDisablingThinking`, `FormattingModel.swift:26`). Réessai avec réflexion si l'API refuse (`AnthropicClient.swift:47-61`, `C/AnthropicThinking.swift`), puis verrou global jusqu'au prochain lancement (`:12`).
- `fallbacks: "default"` et en-tête `anthropic-beta` pour careful seulement (`AnthropicRequest.swift:18, 40, 74`).
- Version de l'API : `2026-10-21` (`AnthropicRequest.swift:8`).
- Appels sans streaming : `ClaudeFormatter.send` utilise `AnthropicClient.send`. `AnthropicClient.stream` existe (`:28`) mais le formateur ne l'appelle pas. `docs/architecture.md:11` parle pourtant d'une « seule requête en streaming » : écart doc / code.
- Dépend d'un réglage utilisateur : modèle de dictée (`formattingModel`), mise en forme on/off (`formatsWithClaude`, défaut true), langue ElevenLabs (`languageCode`, défaut « fr »). Rien d'autre ne change le modèle.

## 5. Traitement de la réponse du modèle avant usage

**Dictée et commande**
- `AnthropicResponse` (pur, `C/AnthropicResponse.swift:17-40`) : blocs `text` joints et rognés, `max_tokens` → `.cutOff`, `stop_reason == "refusal"` → `.refused`, vide → `.empty`. Statut ≠ 200 → `.failed`.
- `AnthropicClient.send` (`S/System/AnthropicClient.swift:121-138`) : `.cutOff` rend le texte tel quel (sauf avec schéma JSON), `.empty` et `.refused` rendent nil.
- Dictée : nil sur la voie sans sélection → transcription brute (`ClaudeFormatter:15`). Erreur `SouffleAPIError` (budget, essai, panne) → texte dit collé tel quel, signalé dans la pastille (`Pipeline:90-94`). Autre erreur → `.failed`, rien collé.
- `SelectionDictation.Reply` (pur) : marqueur `[REWRITE]` ; une réécriture vide renvoie nil, donc `declined`.
- `SpokenCommands.restoringEdgeBreaks`, `Typography.fit`, `SnippetExpander.expand` : purs, `Foundation` seulement.
- Pas de `Typography.french` en dictée : appelé seulement dans `C/Notetaker/MeetingAnswer.swift` et `MeetingNotesParser.swift` (grep sur `Typography.` dans `S/` : seul `fit`, `Pipeline:97, 114`).
- Pas de nouvelle tentative réseau côté Claude pour la dictée. La seule reprise est celle de la transcription (« busy ») et celle de la réflexion.
- Erreurs : `FormattingError` (`C/FormattingError.swift`) pour les messages courts de la pastille.

**Correction**
- `AnthropicResponse` → `CorrectionReply.parse` (JSON du premier `{` au dernier `}`, `C/LiveCorrection/CorrectionReply.swift:65`) ; une liste `changes` mal formée donne une réponse sans catégories (`:42-50`) ; catégories limitées à six (`:20`).
- `CorrectionRestraint` : n'écrit pas de ponctuation finale ni de mot complété (`openWords`, `OpenEnd.judge`), minuscule gardée, espace insécable avant `? ! : ; »` (`joiningHighSigns`), marqueur de liste conservé.
- `CorrectionFilter`, puis gardes de `LiveCorrectionMachine.replyArrived` (`isRewrite` : plus de 0,5 des mots touchés et plus de 0,65 des lettres changées, `CorrectionDiff.swift:71, 74` ; `keepsLineBreaks` ; `WordCount.allow`).
- Tous purs ; `CorrectionFilter` lit toutefois UserDefaults par l'intermédiaire de `CorrectionHabits` (côté app).
- Échecs : `recordFailure` (`Controller:754-764`) ; après 3 échecs de suite, état dans la barre des menus (`failuresBeforeStatus`, `:59`).

## 6. Données qui n'existent que sur le Mac

| Donnée | Stockage |
|---|---|
| Dictionnaire personnel | UserDefaults `dictionary` (`Preferences.swift:83`), tableau de chaînes. Part avec chaque dictée dans le message Claude et comme `keyterms` ElevenLabs |
| Snippets | UserDefaults `snippets`, JSON `[Snippet]`. Seuls les déclencheurs partent à Claude ; l'expansion est locale |
| Ton par famille d'apps | UserDefaults `tone.<message|mail|document|neutral>` |
| Style par app | pas stocké : table de préfixes de bundleID dans le code (`C/AppStyle.swift:42-57`, `C/AppCategory.swift`) |
| Mode de correction par app, mode par défaut, extras, consignes de sélection, geste, pause, apps récentes, apps « step back » | UserDefaults : `liveCorrectionMode`, `liveCorrectionAppChoices`, `correctionExtras`, `correctionInstructions`, `correctionGesture`, `liveCorrectionPausedUntil`, `liveCorrectionRecentApps`, `liveCorrectionSteppedBack`, `liveCorrectionKeyTapDisabled` |
| Mots appris (correction) | UserDefaults : `liveCorrectionIgnoredWords` (compte de refus, 2 refus = silence, 200 max), `liveCorrectionKeptWords` (« Ne plus corriger », 200 max), `liveCorrectionNeverAlone` (par app) (`C/LiveCorrection/LearnedWords.swift:9-14`, `CorrectionMemory.swift`). Effacés avec l'historique |
| Habitudes en mémoire seulement | `RefusedChanges` (100), `DictatedLines` (32), `settled` (50), jamais persistés |
| Historique des dictées | `souffle.db`, table `dictations` (id, `created_at_ms`, `app_name`, `words`, `latency_ms`, `speaking_ms`, `text`, `updated_at_ms`, plus `heard` ajouté en migration, `SouffleStorage/Schema.swift:97-105, 193`) + `dictations_fts` + `deleted_dictations`. `HistoryStore` : `S/History/HistoryStore.swift`. Réglages `isEnabled` et `keepsText` en UserDefaults |
| Progression, séries, badges | `~/Library/Application Support/Souffle/progress.json` (`S/Progress/ProgressStore.swift:6`), sans texte dicté |
| Clés API et session de compte | Trousseau, un seul élément `api-keys` (`S/System/Credentials.swift:17-19`) |
| Langue, modèle, mise en forme, presse-papier, muet | UserDefaults : `languageCode`, `formattingModel`, `formatsWithClaude`, `keepsDictationInClipboard`, `mutesWhileDictating` |

## 7. Branches « clés propres » et ce que dit l'interface

Branches dans le code :
- `ServiceAccess.init` : `C/API/ServiceAccess.swift:13-21`, deux clés ou session.
- Anthropic : `C/AnthropicRequest.swift:26-47`. `.ownKeys` → `api.anthropic.com` avec `x-api-key`. `.souffle` → relais avec session. `.missing` → erreur `signedOut`.
- ElevenLabs : `ScribeSocket.swift:26-54`. `.ownKeys` → socket avec `xi-api-key`. `.souffle` → jeton à usage unique minté sur `v1/transcription/token` (timeout 3 s en dictée, 15 s sinon, `SouffleAPIClient.swift:43`), déclaration des secondes à la fermeture (`TranscriptionTokens`).
- `DictationSession.swift:77-87` : avec clés propres, la connexion s'ouvre dès l'appui (`connectsAtOnce`). Avec la session, elle attend l'ouverture de la porte (chaque appui compte un jeton).
- Erreurs : `C/AnthropicError.swift:33-38` (réseau), `C/TranscriptionError.swift:34-35`.
- Adresse du serveur : `S/Account/SouffleServer.swift:9-22`. `SouffleAPIRequest.reachesServer` est faux tant que l'hôte finit par `.invalid` (`C/API/SouffleAPIRequest.swift:20`). Défaut aujourd'hui : `api.souffle.invalid`. `offersAccount = SouffleServer.isAvailable` (`HomeModel.swift:85`, `OnboardingModel.swift:31`). Tant que le défaut est `.invalid`, toute l'interface se comporte comme « sans compte, clés propres seulement ».
- Onboarding : `C/OnboardingProgress.swift:21-27` (« ceux qui ont leurs propres clés ne se voient rien redemander »), `SignInStep.swift:9-19`.
- Autres consommateurs de `Credentials.access` : `Notetaker.swift:33-40`, `LiveCorrectionController.swift:425`, `SelectionCorrector.swift:114`.

Textes d'interface :
- Réglages › Avancé (`S/Home/Settings/AdvancedSettings.swift:56-82`) : « Utiliser mes propres clés » ; avec clés : « Vos clés sont utilisées : Souffle parle directement à ElevenLabs et Anthropic, qui vous facturent. Rien de ce que vous dictez ne passe par nos serveurs. » ; sans clés : « Avec un compte ElevenLabs et un compte Anthropic, qui vous facturent directement. » + « Sans elles, Souffle utilise votre compte Souffle. » si un compte est offert.
- Confidentialité (`S/Home/Privacy/PrivacyPane.swift:93-109`) : « Avec vos propres clés : Rien de ce que vous dictez ou tapez ne passe par nos serveurs : tout part directement chez les prestataires ci-dessous. » Avec compte : « Vos textes, par le serveur de Souffle… sans y être gardés ni journalisés… Votre voix n'y passe pas. » La ligne « Qui les traite » (`:114-117`) nomme ElevenLabs et « un service d'intelligence artificielle ».
- Onboarding sans compte (`SignInStep.swift:13-14`) : « L'audio part chez ElevenLabs, le texte chez Anthropic. Vos clés restent dans le Trousseau de ce Mac. »
- Pastille sans accès : « Ajoutez vos clés API » (`SouffleServer.swift:21`).

## 8. Budget temps (dans le code)

| Valeur | Où |
|---|---|
| Queue micro après relâchement 200 ms | `DictationSession.swift:105` |
| Lecture du contexte AX 300 ms (dictée et correction) | `FocusedTextContext.swift:28, 42`, `CorrectionField.swift:83` |
| Attente des modificateurs ≤ 300 ms | `PasteInserter.swift:132-137` |
| Copie de sélection ⌘C jusqu'à 500 ms | `PasteInserter.swift:93` |
| Restauration du presse-papier 500 ms | `PasteInserter.swift:13` |
| Silence micro 1,5 s ; session max 600 s ; message collé sans mise en forme +1 s avant la fenêtre d'erreur | `DictationController.swift:12, 16, 18` |
| Transcription : final 10 s après le commit ; jeton de dictée = `maxSeconds − 5` (ou la moitié) | `ElevenLabsTranscriber.swift:16`, `C/API/TranscriptionToken.swift:35` |
| Jeton de transcription : 3 s (dictée), 15 s (autre) | `SouffleAPIClient.swift:43` |
| Reprise « busy » : 400, 800, 1600 ms | `TranscriptionError.swift:79-82` |
| Claude dictée 30 s (`timeoutInterval` d'URLRequest : inactivité, non vérifié dans le code) | `ClaudeFormatter.swift:49` |
| Claude correction 5 s ; sélection 25 s | `LiveCorrector.swift:8, 10` |
| Défaut de `SouffleAPIRequest.urlRequest` 15 s | `C/API/SouffleAPIRequest.swift:35` |
| Machine : pause 0,8 s, requête 5 s, carte 15 s, bail du tap 0,5 s, flash 1 s, ⌘Z 30 s | `LiveCorrectionMachine.swift:6-17` |
| Application d'une correction : sélection AX 250 ms | `CorrectionInserter.swift:13` |
| Placement des soulignements relu chaque seconde | `Controller:58` |

Délais mesurés trouvés (sources) : aucune mesure de bout en bout de dictée dans `docs/` ni dans les commentaires. Ce qui existe :
- Cible `format=` sous 400 ms avec Haiku sans réflexion : `docs/roadmap.md:53` (objectif, non mesuré).
- « Haiku 5.5 at effort low formats a dictation in well under 0.5 s — to validate » : `tasks/v1.1/plan.md:30` (hypothèse).
- Seuil de décision : médiane `ms=` de Haiku sur 20 requêtes au-dessus de 800 ms → `idle` 1,2 s : `tasks/live-correction/plan.md:290`.
- Recherche : meilleurs chiffres publiés sans raisonnement, environ 1,1 à 1,2 s depuis les États-Unis, rien de prouvé sous 1 s : `docs/research/language-models.md:9`.
- Instrumentation en place : `DictationTimeline` (`hold`, `transcript`, `format`, `paste`, `afterRelease`, `DictationTimeline.swift:37-49`) et, dans les logs, `relay_ms` / `direct_ms` (`AnthropicClient.swift:87, 120, 165-168`) et `mint_ms` (`ScribeSocket.swift:75`). Le délai relâchement → collage est enregistré par dictée (`DictationRecord.latencyMs`) et la médiane affichée à l'accueil (`C/DictationStats.swift`, `HomePane.swift:17`).
- Aucune valeur chiffrée mesurée ne figure dans le code.

## 9. Tests et bancs

Tout `Tests/` est en Swift Testing (102 fichiers, 2 cibles : `SouffleCoreTests`, `SouffleStorageTests`). Il n'y a pas de test de la cible `Souffle` (app) : ni `ClaudeFormatter`, ni `DictationPipeline`, ni `AnthropicClient`, ni `PasteInserter`. Aucune ressource de test (pas de JSON, txt ou csv dans `Tests/`).

Tests liés au comportement :
- Textes d'instruction : `LiveCorrection/CorrectionExtrasTests.swift:51-68` (contenu de `CorrectionPrompt.system` et du prompt de sélection selon les extras et les consignes), `LiveCorrection/CorrectionReplyTests.swift:58-73` (`CorrectionPrompt` : `should_correct`, `corrected`, `changes`, six catégories, pas « Caret »). Aucun test sur `systemPrompt`, `commandPrompt` ni `SelectionDictation.prompt` (le test `SelectionDictationTests.swift` ne les cite pas, d'après le grep sur `SelectionDictation.prompt`).
- Réponses / analyse : `AnthropicResponseTests`, `AnthropicRequestTests`, `AnthropicStreamTests`, `AnthropicThinkingTests`, `FormattingErrorTests`, `FormattingModelTests`, `LiveCorrection/CorrectionReplyTests`, `CorrectionRestraintTests`, `CorrectionFilterTests`, `CorrectionDiffTests`, `LiveCorrectionMachineTests`, `LiveCorrectionAppRulesTests`, `LearnedWordsTests`, `RefusedChangesTests`, `DictatedLinesTests`, `TextBlockTests`, `SelectionCorrectionTests`.
- Dictée pure : `SmartDictationTests` (16 tests : `AppStyle`, `SpokenCommands`…), `WisprParityTests` (12), `TypographyTests` (7), `SelectionDictationTests` (7), `CutOffWordTests` (2), `SnippetExpander` (dans `SmartDictationTests`/`WisprParityTests`, à confirmer).
- Bancs :
  - `scripts/live-correction/bench/run.sh` : compile `SouffleCore` dans un paquet à part, appelle `claude -p` en ligne de commande (modèle Haiku, effort bas, prompt `CorrectionPrompt.system(extras)`, message `userMessage`), puis rejoue `CorrectionReply.parse`, `CorrectionRestraint.apply` et `CorrectionDiff`. Jeux de données : `scripts/live-correction/corpus/{tune,check,punctuation,negation}.txt` (194 / 197 / 75 / 73 lignes), format décrit dans `corpus/README.md`. `check.txt` n'est jamais lu en écrivant le prompt.
  - `BENCH_MODEL=… run.sh check` : mêmes lignes vers d'autres modèles via `scripts/models/Provider.swift` (OpenRouter, OVHcloud) ; `scripts/models/compare.sh` fait un tableau (juste, raté, faux, durée, prix).
  - `scripts/web-fields/` : champs web dans Chrome ; `scripts/meeting-bench`, `meeting-claude`, `transcript-bench` : réunions, hors périmètre.
  - Aucun banc de la mise en forme des dictées.
- Sans Swift : non. Tout est en Swift (`scripts/test.sh` appelle `swift test` avec le framework `Testing` des Command Line Tools). Python existe seulement dans `scripts/transcript-bench` (réunions). Pour rejouer hors Mac, il faudrait un toolchain Swift Linux : `SouffleCore` n'importe que `Foundation` (80 fichiers), plus `CoreGraphics` (3 : `GhostPlacement`, `CorrectionSpan`, `AccessibilityGeometry`) et `Observation` (1 : `Notetaker/UserNoteDrafts.swift`). Je n'ai pas vérifié qu'un Swift Linux le compile (`NSRegularExpression`, `UserDefaults`, `.folding(…)` y existent dans swift-corelibs-foundation, d'après mes connaissances, non vérifié ici).

## 10. `SouffleCore` (127 fichiers, environ 9 760 lignes sans `SouffleStorage`)

| Groupe | Lignes | Ce qu'il décide | Hors Foundation |
|---|---|---|---|
| Racine (59 fichiers : dictée, API Anthropic, touches, hotkey, sourdine) | 1 958 | `FnStateMachine`, `Typography`, `SpokenCommands`, `Snippets`, `SelectionDictation`, `AppStyle`, `Tone`, `AppCategory`, `PersonalDictionary`, `CutOffWord`, `AnthropicRequest/Response/Stream/Thinking/Error`, `FormattingModel`, `OutputMuteKeeper`… | `NSRegularExpression` (`SpokenCommands`, `Snippets`, `CorrectionAutomatic`), `folding(options:locale:)`, `NSString`. Pas de `NaturalLanguage` ni d'AppKit |
| `Account/` | 515 | `Account`, `AccountPlan`, `Billing`, `FreeWeek`, `Leaving`, `SignInLink` | `Foundation`, `Calendar`, dates |
| `API/` | 582 | `ServiceAccess`, `SouffleAPIRequest/Error`, `TranscriptionToken(s)`, `Feedback` | `Foundation` |
| `LiveCorrection/` | 2 607 (+ 261 en `Selection/`) | machine d'états, prompts, filtres, diff, règles, apprentissage (`LearnedWords` écrit dans `UserDefaults`) | `Foundation` ; `CoreGraphics` pour `GhostPlacement`, `CorrectionSpan`, `AccessibilityGeometry` ; Regex littérales Swift dans `CorrectionRestraint` |
| `Notetaker/` | 2 955 (+ 478 en `UserNotes/`) | réunions : détection d'appels, enregistreur, assemblage de transcription, notes, stockage (protocole) | `Foundation` ; `Observation` dans `UserNoteDrafts` ; `Calendar`/`TimeZone` dans `MeetingMarkdown`, `MeetingStore` |
| `Progress/` | 404 | niveaux, séries, calendrier d'activité, badges | `Foundation`, `Calendar` |

Dépendances externes du paquet : `lottie-spm` seulement (cible app). `SouffleStorage` (SQLite système, 1 400 lignes environ) est un autre module.

## 2 bis. Ce qui dépend de ce code (qui casserait)

- `ClaudeFormatter` : appelé seulement par `DictationPipeline` (grep de `ClaudeFormatter` dans `S/`).
- `AnthropicClient` : partagé par la dictée, la correction (`LiveCorrector`), la correction de sélection (`SelectionCorrector`), les notes de réunion (`MeetingNotesWriter`) et les questions (`MeetingAnswerer`) (`Notetaker.swift:33-35`). Toute modification de la requête touche les cinq.
- `AnthropicRequest.body` : partagé avec les bancs (`scripts/live-correction/bench` compile `SouffleCore` en entier avec `rsync`).
- `SelectionDictation.prompt`, `CorrectionPrompt.system` : utilisés par le banc via `rsync` de `Sources/SouffleCore` (`bench/run.sh:16`). Toute dépendance de `SouffleCore` vers AppKit ou l'app casserait le banc.
- `Preferences.dictionary` : lu par la dictée (`Pipeline:79`, `:112`), les `keyterms` (`DictationSession.swift:73`, `Notetaker.swift:42`) et le filtre de correction (`CorrectionHabits:15`). Un changement de stockage touche les quatre usages, plus `HomeModel:109, 265, 271` et `PaletteModel:156`.
- `Preferences.snippets` : `Pipeline:80, 97`, `HomeModel:112, 365, 372`, `PaletteModel:157`.
- `FocusedTextContext` : champs lus par `ClaudeFormatter`, `Pipeline`, `SecureFieldGuard`.
- `onPasted` → `LiveCorrectionController.dictated` (`AppDelegate.swift:97`) ; `onActiveChanged` → `dictationActiveChanged` (`:96`).
- Chaîne de sécurité : `SecureFieldGuard` est consulté en trois endroits (`Controller:154, 254`, `Pipeline:34`) ; `PasteInserter.isSecureInputActive` en plus (`DictationSession.swift:51`).

## 3. Contraintes

- `SouffleCore` pur : pas d'AppKit (`apps/macos/AGENTS.md`, `docs/architecture.md:15`, dépendance à sens unique). `LearnedWords` et `FocusedTextContext` montrent que `UserDefaults` y est déjà toléré (`LearnedWords.swift:22`).
- Règles racine (`/Users/mfumel/perso/souffle/AGENTS.md`) : pas d'interception clavier sur le thread principal ; rien lu ni dicté dans un champ mot de passe ; aucun contenu dicté dans les logs ; « rien de nouveau entre le collage et la coche » ; revendication « Conçu en France » mais jamais « hébergé en France ».
- Fichiers sensibles avec tests obligatoires (`AGENTS.md`) : hotkey, fn, credentials, permissions, insertion, contexte de texte, entitlements, bundle.
- Après tout changement dans `Dictation/Context/` ou `ApplyCancelRule` : lancer `scripts/web-fields/run.sh`. Après `Meetings/`, `TranscriptionTokens`, `ScribeSocket` : `scripts/meeting-bench/run.sh`.
- `CorrectionPrompt.version` (`live-6`) « à changer à chaque modification de la consigne » (`CorrectionPrompt.swift:4`). Pour une ligne sans extras, « la consigne mesurée au banc, au caractère près » (`:15`).
- Haiku n'accepte pas `fallbacks` ni l'en-tête beta (400) ; Sonnet refuse de couper la réflexion (`FormattingModel.swift:19-28`).
- Relais : plafond de jetons côté serveur (`FormattingModel.swift:30`) ; refus si la version de l'app est trop vieille (`SouffleAPIRequest.swift:3-5`, `upgrade_required`).
- Chaînes d'interface : vouvoiement, typographie française, espaces insécables (`InterfaceTypographyTests`).

## 4. Pièges connus (sources)

- Gel du Mac le 2026-12-11 par un tap actif sur le thread principal : `docs/architecture.md` décision 7 (`tasks/v1-hardening/plan.md`). La correction a un tap isolé pour Tab.
- Collage par-dessus un saut de ligne : change le style de la ligne suivante (Notes, 2026-12-13) ou réunit les deux (2026-12-12), d'où « jamais plus d'une ligne » (`C/LiveCorrection/TextBlock.swift:3-6`).
- Lecture AX trop lente confondue avec « texte disparu » : `tasks/live-correction/review.md:53, 375`.
- Une sélection posée tard par un navigateur : budget de 250 ms (`CorrectionInserter.swift:12-13`, `tasks/live-correction/plan.md:123`).
- La coupure de fin de mot « la 20- » d'ElevenLabs : `CutOffWord.swift:1-3`, queue de 200 ms (`DictationSession.swift:103-105`, `tasks/dictation-cut-off`).
- Mots à plus de 20 caractères dans les `keyterms` font refuser la connexion et échouer toutes les dictées (`C/PersonalDictionary.swift:25-27`).
- Un `+` dans une URL de socket se lit comme une espace côté serveur (`ElevenLabsRequest.swift:58`).
- Le jeton de dictée et la file des jetons : « chaque tap sur Globe ou fn+flèche demanderait sinon un des jetons comptés du jour » (`DictationSession.swift:6-8`).
- Un ⌘C sur un éditeur de code sans sélection copie la ligne : `AppStyle.copiesLineWithoutSelection` (`C/AppStyle.swift:19-23`).
- Erreur de documentation connue : `docs/architecture.md:11` (« one streaming request ») ne correspond pas au code (non-streaming).

## 5. Patrons

À suivre :
- Logique pure dans `SouffleCore` avec `enum` sans état et fonctions statiques, tests Swift Testing : par exemple `C/Typography.swift`, `C/SelectionDictation.swift`, tests `SmartDictationTests.swift`.
- Erreurs en `enum` typé, message court pour la pastille et détail dans les logs : `C/FormattingError.swift`, `C/AnthropicError.swift`.
- Appel Claude : un seul client partagé (`AnthropicClient.send`), le choix de la destination dans `ServiceAccess` (« le seul endroit qui choisit », `ServiceAccess.swift:2`).
- Lecture AX hors thread principal, avec budget et repli (`race(budget:fallback:)`, `FocusedTextContext.swift:35`, `S/System/Race.swift`).
- Log de chiffres seulement : `DictationTimeline.summary`, `SelectionCorrector.log` (`:212-217`).

À éviter :
- `AnthropicClient.stream` n'est pas utilisé par la dictée alors que la doc le décrit : ne pas copier la doc.
- Ancienne valeur `claude-opus-5-5` : conservée seulement par compatibilité de lecture (`FormattingModel.swift:10`).
- Mode automatique de la correction : codé, testé, non proposé (`CorrectionMode.swift:16-18`).
- Anciennes versions d'API / `max_tokens` 512 : `tasks/live-correction/explore.md:70` (caret d'origine) ; ne plus les utiliser.

## 6. Ce que je n'ai pas établi

- Côté serveur (`server/`, `server/src/relay/allowlist.rs`) : non lu, donc ce que le relais fait de `v1/messages` (liste d'autorisation, plafonds, en-têtes) n'est pas vérifié. L'écart réel entre `relay_ms` et `direct_ms` n'est mesuré nulle part dans les fichiers lus.
- Comportement exact de la dictée avec sélection quand le serveur Souffle refuse : lu à `Pipeline:90-95` (texte dit collé), mais non vérifié en exécution.
- Tailles de prompts : calculées par script sur la source, avec une estimation pour `CorrectionPrompt.system` (environ 4 200). Non confirmées par exécution.
- `URLRequest.timeoutInterval` est une inactivité, pas un plafond total : connaissance générale, non vérifiée ici ; les « 30 s » et « 5 s » le sont donc éventuellement moins strictement que lu.
- Délais réels de dictée sur ce Mac : aucun dans les fichiers lus hors `tasks/complet`, que je ne lis pas. Les logs `DictationTimeline` et les `latency_ms` de `souffle.db` en contiennent peut-être ; non consultés.
- `CorrectionAutomatic.swift`, `CorrectionSpan.swift`, `CorrectionStepBack.swift`, `AcceptKeyTap.swift`, `LiveCorrectionKeyObserver.swift`, `FieldReading.swift`, `AXNode.swift`, les prompts de réunion : survolés ou non lus.
- Tests : j'ai listé par nom et par grep, pas ouvert chaque fichier. Aucun test exécuté.
- Possibilité de compiler `SouffleCore` sous Linux : non testée.
- `Preferences.tone` ligne exacte : lue dans un extrait (ligne relative 63 du morceau affiché) ; numéro absolu non relevé.

FILES READ: environ 85 (fichiers entiers ou plages ciblées)
CONFIDENCE: 0.8
QUESTIONS FOR THE USER:
- La dictée avec sélection, quand le serveur Souffle refuse (budget, essai), doit-elle coller le texte dit à la place de la sélection, comme le fait le code (`DictationPipeline.swift:90-95`), ou ne rien toucher ? Le code ne distingue pas ce cas.
- Le périmètre « zones dictée et correction » inclut-il aussi les prompts de réunion, le streaming (`AnthropicClient.stream`) et `SouffleStorage` ? Je les ai laissés de côté.
- Doit-on traiter `docs/architecture.md:11` (streaming) comme un fait à corriger, ou le code non-streaming est-il l'état voulu ?
- `tasks/complet` : le dossier du chantier courant n'a pas été lu. Si des mesures de délai y sont déjà consignées, c'est à toi de les fournir.
