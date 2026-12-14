import SouffleCore
import SwiftUI

/// Confidentialité : ce qui part en ligne, ce qui reste sur ce Mac, et une action par donnée.
/// Rien ne s'efface sans confirmation (`PrivacyPrompt`).
struct PrivacyPane: View {
    let model: HomeModel

    var body: some View {
        ScrollView {
            PrivacyContent(model: model)
        }
        .scrollIndicators(.never)
        // Le nombre de réunions que « Supprimer toutes les réunions » effacerait.
        .task { await model.storedMeetings.refresh() }
    }
}

/// Contenu de la page, séparé de son défilement pour pouvoir être rendu en image (ScreenRenderer).
struct PrivacyContent: View {
    @Bindable var model: HomeModel

    var body: some View {
        VStack(alignment: .leading, spacing: PaneLayout.sectionSpacing) {
            PaneHeader(title: "Confidentialité",
                       subtitle: "Ce que Souffle envoie, ce qu’il garde sur ce Mac, et la main sur vos données.")
            TitledSection("Ce qui part en ligne") {
                RowGroup {
                    infoRow("waveform", "Votre voix, vers ElevenLabs",
                            "Pendant que vous dictez, pour la transcription. Avec les mots de votre dictionnaire.")
                    RowDivider()
                    infoRow("text.quote", "Le texte dicté, vers Anthropic",
                            "Pour la mise en forme, avec au plus 500 caractères autour du curseur\u{00A0}; en mode commande, le texte sélectionné.")
                    RowDivider()
                    infoRow("character.cursor.ibeam", "Le texte tapé, vers Anthropic",
                            "Seulement avec la correction en direct\u{00A0}: le paragraphe en cours, après une pause de frappe ou quand vous le demandez. S’il contient une dictée et que vous y tapez ensuite, il part en entier.")
                    RowDivider()
                    if model.notetakerEnabled {
                        infoRow("person.2.wave.2", "Réunions, vers ElevenLabs puis Anthropic",
                                "Pendant un enregistrement que vous avez lancé, votre micro et tout le son du Mac (sauf Souffle) partent vers ElevenLabs pour la transcription\u{00A0}; à la fin, la transcription et vos notes partent vers Anthropic, qui écrit le compte rendu. Une question posée sur une réunion part avec elles, et n’est pas gardée. Ce que vous dictez pendant un enregistrement fait aussi partie de la réunion, même si le curseur est dans un champ mot de passe.")
                        RowDivider()
                    }
                    serverRows
                }
            }
            TitledSection("Vos données sur ce Mac") {
                if !model.history.isSaved {
                    SettingWarning(message: "L’historique enregistré sur ce Mac n’a pas pu être ouvert\u{00A0}: les dictées affichées sont celles de cette session, et l’effacement ne peut pas l’atteindre. Quittez puis relancez Souffle.")
                }
                if let failure = model.storedMeetings.failure {
                    SettingWarning(message: failure.message)
                }
                RowGroup {
                    historyRow
                    RowDivider()
                    textRow
                    RowDivider()
                    SettingRow(title: "Effacer l’historique",
                               detail: "Supprime les dictées gardées. Votre progression et vos badges restent.") {
                        Button("Effacer…") { model.privacyPrompt = .clearHistory(count: model.history.records.count) }
                            .buttonStyle(SecondaryButtonStyle(size: .row, destructive: true))
                            .disabled(model.history.records.isEmpty)
                    }
                    RowDivider()
                    SettingRow(title: "Progression",
                               detail: "Mots, jours, apps et badges, sans aucun texte.") {
                        Button("Remettre à zéro…") { model.privacyPrompt = .resetProgress }
                            .buttonStyle(SecondaryButtonStyle(size: .row))
                            .disabled(model.progress.snapshot.dictations == 0)
                    }
                    if model.notetakerEnabled || model.storedMeetings.count > 0 { meetingsRows }
                    RowDivider()
                    SettingRow(title: model.offersAccount ? "Votre connexion et vos clés" : "Vos clés",
                               detail: "Dans le Trousseau de macOS, jamais dans un fichier.") { EmptyView() }
                }
            }
            Text("\(model.notetakerEnabled ? "Hors enregistrement d’une réunion, rien" : "Rien") n’est dicté dans un champ mot de passe\u{00A0}: ni audio envoyé, ni texte collé.")
                .font(AppFont.font(13)).foregroundStyle(Theme.secondaryText)
        }
        .frame(maxWidth: PaneLayout.formWidth, alignment: .leading)
        .padding(.bottom, 24)
        .confirmationDialog(model.privacyPrompt?.title ?? "", isPresented: promptShown, presenting: model.privacyPrompt) { prompt in
            actions(for: prompt)
        } message: { prompt in
            Text(prompt.message)
        }
    }

    // MARK: - Lignes

    /// Ce que voient nos serveurs : rien avec ses propres clés, les textes de passage avec un compte, et le compte
    /// lui-même dès qu'il y en a un.
    @ViewBuilder
    private var serverRows: some View {
        let usesOwnKeys = model.keys.areInUse || !model.offersAccount
        if usesOwnKeys {
            infoRow("key", "Avec vos propres clés",
                    "Rien de ce que vous dictez ou tapez ne passe par nos serveurs\u{00A0}: tout part directement chez ElevenLabs et Anthropic.")
        } else {
            infoRow("server.rack", "Vos textes, par le serveur de Souffle",
                    "Ils le traversent pour aller chez Anthropic, sans y être gardés ni journalisés. Votre voix n’y passe pas.")
        }
        if model.offersAccount, !usesOwnKeys || model.account.hasSession {
            RowDivider()
            infoRow("person.crop.circle", "Votre compte, chez Souffle",
                    "Votre e-mail, le nom de ce Mac, la version de Souffle et un relevé de ce qui passe par votre compte\u{00A0}: date, durée des dictées et des réunions, modèle et taille des textes. Le compte est relu au lancement et à l’ouverture de la fenêtre.")
        }
    }

    private var historyRow: some View {
        let history = model.history
        let binding = Binding(
            get: { history.isEnabled },
            set: { on in
                if !on, !history.records.isEmpty {
                    model.privacyPrompt = .stopHistory(count: history.records.count)
                } else {
                    history.isEnabled = on
                }
            }
        )
        return SettingRow(title: "Garder l’historique des dictées",
                          detail: "Date, app, nombre de mots et délai. \(PrivacyPrompt.dictations(history.records.count)) gardées\(RecentSearches.all.isEmpty ? "" : ", avec vos dernières recherches \(model.searchShortcut.label)").") {
            Toggle("Garder l’historique des dictées", isOn: binding).labelsHidden().toggleStyle(.switch).tint(Theme.lime600)
        }
    }

    /// Ce qui est gardé des réunions et de quoi tout supprimer (pas pendant un enregistrement) : Notetaker allumé, ou
    /// éteint tant qu'il en reste.
    @ViewBuilder
    private var meetingsRows: some View {
        let count = model.storedMeetings.count
        let kept = model.meetingRetention.days == nil
            ? "jusqu’à ce que vous les supprimiez"
            : "pendant \(MeetingsSettings.label(model.meetingRetention))"
        RowDivider()
        SettingRow(title: "Vos réunions",
                   detail: "Transcription et notes, \(kept). Aucun enregistrement audio n’est gardé.") { EmptyView() }
        RowDivider()
        SettingRow(title: "Supprimer toutes les réunions",
                   detail: model.meetings?.isRecording == true
                       ? "Possible une fois l’enregistrement en cours arrêté."
                       : "\(PrivacyPrompt.meetings(count)) gardées sur ce Mac. Vos dictées ne sont pas touchées.") {
            Button("Supprimer…") {
                // Recompté au clic : une réunion a pu se terminer depuis l'affichage.
                Task {
                    await model.storedMeetings.refresh()
                    let ids = model.storedMeetings.finishedIDs
                    if !ids.isEmpty { model.privacyPrompt = .deleteMeetings(ids: ids) }
                }
            }
                .buttonStyle(SecondaryButtonStyle(size: .row, destructive: true))
                .disabled(count == 0 || model.meetings?.isRecording == true)
        }
    }

    private var textRow: some View {
        let history = model.history
        let binding = Binding(
            get: { history.keepsText },
            set: { on in
                if !on, history.textCount > 0 {
                    model.privacyPrompt = .stopTexts(count: history.textCount)
                } else {
                    history.keepsText = on
                }
            }
        )
        return SettingRow(title: "Garder aussi le texte",
                          detail: "Pour relire et recopier vos dictées dans l’Historique.") {
            Toggle("Garder aussi le texte", isOn: binding).labelsHidden().toggleStyle(.switch).tint(Theme.lime600)
                .disabled(!history.isEnabled)
        }
    }

    private func infoRow(_ symbol: String, _ title: String, _ detail: String) -> some View {
        SettingRow(title: title, detail: detail, symbol: symbol) { EmptyView() }
    }

    /// Les recherches récentes peuvent contenir des mots dictés, et les mots appris par la correction sont des mots
    /// tapés : ils partent avec l'historique, et avec les textes.
    private func clearHistory() {
        model.history.clear()
        RecentSearches.clear()
        model.eraseLearnedWords()
    }

    private func eraseTexts() {
        model.history.eraseTexts()
        RecentSearches.clear()
        model.eraseLearnedWords()
    }

    // MARK: - Confirmations

    private var promptShown: Binding<Bool> {
        Binding(get: { model.privacyPrompt != nil }, set: { if !$0 { model.privacyPrompt = nil } })
    }

    @ViewBuilder
    private func actions(for prompt: PrivacyPrompt) -> some View {
        let history = model.history
        switch prompt {
        case .stopHistory(let count):
            Button("Arrêter, garder les \(PrivacyPrompt.dictations(count))") { history.isEnabled = false }
            Button("Arrêter et effacer les \(PrivacyPrompt.dictations(count))", role: .destructive) {
                history.isEnabled = false
                clearHistory()
            }
        case .clearHistory(let count):
            Button("Effacer \(PrivacyPrompt.dictations(count))", role: .destructive) { clearHistory() }
        case .stopTexts(let count):
            Button("Arrêter, garder les textes déjà enregistrés") { history.keepsText = false }
            Button("Arrêter et effacer le texte des \(PrivacyPrompt.dictations(count))", role: .destructive) {
                history.keepsText = false
                eraseTexts()
            }
        case .resetProgress:
            Button("Remettre à zéro", role: .destructive) { model.progress.reset() }
        case .deleteMeetings(let ids):
            Button("Supprimer \(PrivacyPrompt.meetings(ids.count))", role: .destructive) {
                // Exactement les réunions comptées : un enregistrement lancé pendant la question n'en fait pas partie,
                // et le stockage n'efface jamais une réunion en cours.
                Task { await model.storedMeetings.deleteAll(ids) }
            }
        }
        Button("Annuler", role: .cancel) {}
    }
}
