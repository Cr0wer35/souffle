/// Ton choisi par l'utilisateur pour une famille d'apps (onglet Style).
public enum Tone: String, CaseIterable, Codable, Sendable {
    case formal, casual, veryCasual

    public var label: String {
        switch self {
        case .formal: "Soigné"
        case .casual: "Naturel"
        case .veryCasual: "Très décontracté"
        }
    }

    public var example: String {
        switch self {
        case .formal: "Bonjour Claire, je vous envoie le devis demain matin."
        case .casual: "Salut Claire, je t’envoie le devis demain matin."
        case .veryCasual: "salut claire je t’envoie le devis demain matin"
        }
    }

    public var instruction: String {
        switch self {
        case .formal: "Tone: polished, full sentences, standard capitalisation and punctuation."
        case .casual: "Tone: natural and relaxed, standard capitalisation, light punctuation."
        case .veryCasual: "Tone: very casual, lowercase is fine, minimal punctuation, no full stop at the end."
        }
    }
}

extension AppStyle {
    /// Les familles d'apps dont l'utilisateur règle le ton. Le style technique garde les mots tels quels.
    public static let tonable: [AppStyle] = [.message, .mail, .document]

    public var title: String {
        switch self {
        case .technical: "Code et assistants IA"
        case .message: "Messageries"
        case .mail: "E-mails"
        case .document, .neutral: "Notes et autres apps"
        }
    }

    public var defaultTone: Tone {
        switch self {
        case .message: .casual
        case .mail, .document, .neutral, .technical: .formal
        }
    }

    /// Famille dont le ton s'applique : les apps inconnues suivent « Notes et autres apps ».
    public var toneFamily: AppStyle? {
        switch self {
        case .technical: nil
        case .neutral: .document
        default: self
        }
    }
}
