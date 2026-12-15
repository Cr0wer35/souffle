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
                    infoRow(.voice, "Votre voix, pour la transcrire",
                            "Pendant que vous dictez, avec les mots de votre dictionnaire.")
                    RowDivider()
                    infoRow(.text, "Le texte dicté, pour le mettre en forme",
                            "Avec au plus 500 caractères avant le curseur et 500 après, le nom de l’app, vos mots et ceux de vos raccourcis, et le texte sélectionné si vous dictez par-dessus.")
                    RowDivider()
                    infoRow(.cursor, "Le texte tapé, pour le corriger",
                            "Seulement avec la correction en direct\u{00A0}: le paragraphe en cours, après une pause ou quand vous le demandez.\nS’il contient une dictée et que vous y tapez ensuite, il part en entier.")
                    RowDivider()
                    if model.notetakerEnabled {
                        infoRow(.people, "Vos réunions, pour la transcription et le compte rendu",
                                "Pendant un enregistrement\u{00A0}: votre micro et tout le son du Mac, sauf Souffle. Rien ne démarre sans votre clic.\nÀ la fin, pour le compte rendu\u{00A0}: la transcription, vos notes et vos consignes.\nÀ chaque question\u{00A0}: elle, la transcription et vos notes. La réponse reste sur ce Mac.\nCe que vous dictez avec Souffle pendant l’enregistrement n’en fait pas partie.")
                        RowDivider()
                    }
                    serverRows
                    RowDivider()
                    providersRow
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
            infoRow(.key, "Avec vos propres clés",
                    "Rien de ce que vous dictez ou tapez ne passe par nos serveurs\u{00A0}: tout part directement chez les prestataires ci-dessous.")
        } else {
            infoRow(.server, "Vos textes, par le serveur de Souffle",
                    "Ils le traversent pour être mis en forme ou corrigés, sans y être gardés ni journalisés, avec le numéro tiré au hasard de votre compte, jamais votre adresse. Votre voix n’y passe pas.")
        }
        if model.offersAccount, !usesOwnKeys || model.account.hasSession {
            RowDivider()
            infoRow(.person, "Votre compte, chez Souffle",
                    "Votre e-mail, le nom de ce Mac et la version de Souffle.\nUn relevé de ce qui passe par votre compte\u{00A0}: date, durée des dictées et des réunions, modèle et taille des textes.\nLes avis que vous nous envoyez, gardés 12\u{00A0}mois. Une dictée que vous signalez comme fausse\u{00A0}: ses textes, effacés dès que c’est réglé, au plus tard 30\u{00A0}jours après.\nLe compte est relu au lancement et à l’ouverture de la fenêtre.")
        }
    }

    /// Le seul endroit, hors clés personnelles, qui nomme un prestataire : les conditions d'ElevenLabs (transcription,
    /// 3.2) demandent de dire que le son et le texte passent par elle, ses filiales et ses prestataires.
    private var providersRow: some View {
        infoRow(.map, "Qui les traite",
                "Deux sociétés américaines\u{00A0}: vos données peuvent quitter l’Union européenne.\nLa voix et sa transcription\u{00A0}: ElevenLabs, ses filiales et ses prestataires. Les textes\u{00A0}: un service d’intelligence artificielle.")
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
                          detail: "Date, app, nombre de mots et délai. \(PrivacyPrompt.dictations(history.records.count)) gardées\(RecentSearches.all.isEmpty ? "" : ", avec vos dernières recherches ⌘K").") {
            Toggle("Garder l’historique des dictées", isOn: binding).toggleStyle(.souffle)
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
                   detail: "Transcription, notes et questions, \(kept). Aucun enregistrement audio n’est gardé.") { EmptyView() }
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
                          detail: "Ce que vous avez dit et ce que Souffle a écrit, pour relire, recopier ou signaler une erreur.") {
            Toggle("Garder aussi le texte", isOn: binding).toggleStyle(.souffle)
                .disabled(!history.isEnabled)
        }
    }

    private func infoRow(_ icon: LineIcon, _ title: String, _ detail: String) -> some View {
        SettingRow(title: title, detail: detail, icon: icon) { EmptyView() }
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
