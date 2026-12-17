import SwiftUI

/// Fenêtre principale, d'après la maquette « Fenêtre principale et réglages ».
/// Seuls les onglets dont la fonction existe sont affichés.
struct HomeView: View {
    /// Taille d'ouverture et taille minimale : les onglets sont dessinés pour elle, la fenêtre ne fait que grandir.
    static let minimumSize = CGSize(width: 1000, height: 660)

    @Bindable var model: HomeModel

    var body: some View {
        HStack(spacing: 0) {
            // Au-dessus du contenu : les bulles de nom débordent sur lui quand la barre est repliée.
            HomeSidebar(model: model).zIndex(1)
            Group {
                switch model.tab {
                case .home: HomePane(model: model)
                case .history: HistoryPane(model: model)
                case .meetings: if let meetings = model.meetings { MeetingsPane(model: model, meetings: meetings) }
                case .progress: ProgressPane(model: model)
                case .plume: PlumePane(model: model)
                case .settings: SettingsPane(model: model)
                case .privacy: PrivacyPane(model: model)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 44)
            .padding(.top, 48)
            .padding(.bottom, 32)
            .transition(.opacity)
            .id(model.tab)
            .task(id: model.tab) { await model.replayReveal() }
        }
        .frame(minWidth: Self.minimumSize.width, maxWidth: .infinity, minHeight: Self.minimumSize.height, maxHeight: .infinity)
        .background(Color.white)
        // Sur la ligne des boutons rouge, orange et vert, juste à leur droite : on sort de la marge de la barre de titre.
        .overlay(alignment: .topLeading) {
            SidebarToggle(model: model).padding(.leading, 78).padding(.top, 3).ignoresSafeArea()
        }
        .overlay {
            if let celebration = model.celebration {
                CelebrationView(celebration: celebration) { model.showNextCelebration() }
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(Motion.reveal, value: model.celebration)
        .overlay {
            switch model.offers.sheet {
            case .offers(let reason):
                OffersSheet(reason: reason, model: model.offers, billing: model.billing, week: model.freeWeek, insights: model.insights)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            case .thanks(let offer):
                ThanksSheet(offer: offer, close: model.offers.close).transition(.opacity.combined(with: .scale(scale: 0.96)))
            case nil:
                EmptyView()
            }
        }
        .animation(Motion.reveal, value: model.offers.sheet)
        .overlay {
            if let sheet = model.leaving.sheet {
                LeavingSheet(sheet: sheet, model: model.leaving, billing: model.billing.billing, trialEnd: model.trialEnd)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
            }
        }
        .animation(Motion.reveal, value: model.leaving.sheet)
        .onChange(of: model.plan, initial: true) { _, plan in
            if model.animatesReveal { Task { await model.offers.announceTrialEnd(plan) } }
        }
        // De retour du navigateur, un paiement est peut-être passé.
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            model.billing.checkIfAwaited()
        }
        .overlay {
            if model.feedback.isShown {
                FeedbackSheet(model: model.feedback).transition(.opacity)
            }
        }
        .animation(Motion.reveal, value: model.feedback.isShown)
        // Ce qui a été gagné fenêtre fermée est fêté à l'ouverture, puis à chaque nouvelle dictée.
        .onAppear { if model.celebration == nil { model.showNextCelebration() } }
        .onChange(of: model.progress.pending.count) { _, count in
            if count > 0, model.celebration == nil { model.showNextCelebration() }
        }
        .animation(.easeOut(duration: 0.2), value: model.tab)
    }
}
