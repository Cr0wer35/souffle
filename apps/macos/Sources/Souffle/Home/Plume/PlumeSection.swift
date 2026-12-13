import SwiftUI

/// Les trois parties de Plume : tout ce qui règle la façon dont Souffle écrit pour vous.
enum PlumeSection: CaseIterable, PageSection {
    case words, shortcuts, tone

    var title: String {
        switch self {
        case .words: "Mots"
        case .shortcuts: "Raccourcis"
        case .tone: "Ton"
        }
    }

    var icon: SouffleAnimation {
        switch self {
        case .words: .iconDictionary
        case .shortcuts: .iconSnippets
        case .tone: .iconStyle
        }
    }

    /// Une phrase en tête de la partie : à quoi elle sert, et où partent les données.
    var description: some View {
        Text(summary).font(AppFont.font(14)).foregroundStyle(Theme.secondaryText).fixedSize(horizontal: false, vertical: true)
    }

    private var summary: String {
        switch self {
        case .words:
            "Noms propres, marques, jargon\u{00A0}: Souffle les écrit exactement ainsi. Envoyés à ElevenLabs (50 mots au plus, facturés en plus avec vos propres clés) et à Claude\u{00A0}; la liste reste sur ce Mac."
        case .shortcuts:
            "Dites «\u{00A0}mon LinkedIn\u{00A0}»\u{00A0}: Souffle colle l’adresse complète. Pour un e-mail, une signature, un prompt que vous tapez souvent."
        case .tone:
            "Souffle reconnaît l’app où vous écrivez et adapte le ton. Dans le terminal, l’éditeur de code et les assistants IA, il garde vos mots techniques tels quels."
        }
    }
}
