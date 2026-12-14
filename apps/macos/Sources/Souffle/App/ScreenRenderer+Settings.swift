import SouffleCore
import SwiftUI

extension ScreenRenderer {
    /// Chaque onglet des Réglages, dans la fenêtre à sa taille minimale, puis son contenu en entier.
    static func renderSettings(_ home: HomeModel, to directory: URL) throws {
        for section in SettingsSection.available(account: home.offersAccount) {
            home.settingsSection = section
            try renderSettingsPage(home, name: "settings-\(section)", to: directory)
            try write(settingsContent(home), name: "settings-\(section)-content", to: directory)
        }
        home.settingsSection = .dictation
    }

    static func renderSettingsPage(_ home: HomeModel, name: String, to directory: URL) throws {
        home.tab = .settings
        home.revealedTab = .settings
        try write(HomeView(model: home).frame(width: HomeView.minimumSize.width, height: HomeView.minimumSize.height),
                  name: name, to: directory)
    }

    static func settingsContent(_ model: HomeModel) -> some View {
        SettingsContent(model: model).frame(width: 690).padding(40).background(Color.white)
    }

    /// Les trois modes de correction, à six instants de leur démonstration.
    static func renderCorrectionDemo(to directory: URL) throws {
        let sheet = Grid(alignment: .topLeading, horizontalSpacing: 28, verticalSpacing: 28) {
            ForEach([0.8, 2.0, 2.6, 3.6, 4.1, 4.8], id: \.self) { time in
                GridRow {
                    ForEach(CorrectionMode.offered, id: \.self) { mode in
                        CorrectionScene(mode: mode, hint: mode == .onDemand ? .gesture(.rightOption) : .tab, moment: .init(at: time))
                            .frame(width: 189)
                    }
                }
            }
        }
        try writePiece(sheet.padding(28).background(Color.white), name: "correction-demo", to: directory, width: 680)
    }
}
