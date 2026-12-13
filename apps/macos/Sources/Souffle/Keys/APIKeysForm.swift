import AppKit
import Observation
import SouffleCore

/// Saisie des deux clés API de l'utilisateur (Réglages › Avancé).
@MainActor
@Observable
final class APIKeysForm {
    var transcriptionKey: String
    var anthropicKey: String
    /// Retour affiché après un collage ou un enregistrement.
    var feedback: String?

    /// Les deux clés sont enregistrées : tout passe par elles, rien par le serveur de Souffle. Les écrans disent ce qui
    /// part où d'après ceci.
    private(set) var areInUse: Bool
    /// Confirmation de « Retirer mes clés » ouverte.
    var confirmsRemoval = false

    /// Par défaut, les clés enregistrées ; le rendu des écrans passe des valeurs fictives sans lire le Trousseau.
    init(transcriptionKey: String? = nil, anthropicKey: String? = nil, areInUse: Bool? = nil) {
        self.transcriptionKey = transcriptionKey ?? Credentials.get(.transcription) ?? ""
        self.anthropicKey = anthropicKey ?? Credentials.get(.anthropic) ?? ""
        self.areInUse = areInUse ?? Self.areStored
    }

    private static var areStored: Bool {
        if case .ownKeys = Credentials.access { return true }
        return false
    }

    var transcriptionKeyValid: Bool { APIKeyKind(recognizing: transcriptionKey) == .transcription }
    var anthropicKeyValid: Bool { APIKeyKind(recognizing: anthropicKey) == .anthropic }
    var isComplete: Bool { transcriptionKeyValid && anthropicKeyValid }

    /// Repart des clés enregistrées : une fenêtre qui s'ouvre n'hérite pas des modifications non
    /// enregistrées d'une autre.
    func reload() {
        transcriptionKey = Credentials.get(.transcription) ?? ""
        anthropicKey = Credentials.get(.anthropic) ?? ""
        areInUse = Self.areStored
        feedback = nil
    }

    /// Colle la clé du presse-papiers dans le bon champ, quel que soit l'ordre choisi par l'utilisateur.
    func pasteFromClipboard() {
        let key = (NSPasteboard.general.string(forType: .string) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        switch APIKeyKind(recognizing: key) {
        case .transcription:
            transcriptionKey = key
            feedback = "Clé ElevenLabs ajoutée."
        case .anthropic:
            anthropicKey = key
            feedback = "Clé Anthropic ajoutée."
        case nil:
            feedback = "Le presse-papiers ne contient pas de clé ElevenLabs (sk_…) ni Anthropic (sk-ant-…)."
        }
    }

    /// Renvoie false si le Trousseau a refusé ; le message est alors dans `feedback`.
    @discardableResult
    func save() -> Bool {
        // Jamais de clé vide ou mal formée dans le Trousseau : elle bloquerait toutes les dictées.
        guard isComplete else {
            feedback = "Les deux clés doivent être valides avant d’enregistrer."
            return false
        }
        let saved = Credentials.set(transcriptionKey, for: .transcription)
            && Credentials.set(anthropicKey, for: .anthropic)
        areInUse = Self.areStored
        feedback = saved ? "Clés enregistrées dans le Trousseau." : "Impossible d’enregistrer les clés dans le Trousseau. Réessayez."
        return saved
    }

    /// Après confirmation : les clés quittent le Trousseau, et Souffle repasse par le compte.
    func remove() {
        let removed = Credentials.set("", for: .transcription) && Credentials.set("", for: .anthropic)
        reload()
        feedback = removed ? "Clés retirées de ce Mac." : "Impossible de retirer les clés du Trousseau. Réessayez."
    }

    func openCreationPage(for kind: APIKeyKind) {
        let url = switch kind {
        case .transcription: URL(string: "https://elevenlabs.io/app/developers/api-keys")!
        case .anthropic: URL(string: "https://platform.claude.com/settings/keys")!
        }
        NSWorkspace.shared.open(url)
    }
}
