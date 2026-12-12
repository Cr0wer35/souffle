import Foundation
import SouffleCore

/// Demande à Claude la correction d'un paragraphe en cours de frappe.
/// Haiku, effort bas, sans réflexion (`AnthropicClient` l'active seul si l'API la refuse), réponse JSON courte.
struct LiveCorrector: Sendable {
    private static let model = FormattingModel.fast
    private static let timeout: Duration = .seconds(5)
    /// Enveloppe JSON et marge : la réponse redit le paragraphe, environ un jeton pour deux à quatre caractères.
    private static let replyOverheadTokens = 64

    let client: AnthropicClient

    /// nil si la réponse n'est pas l'objet JSON attendu, ou si Claude a refusé.
    func correct(_ block: TextBlock) async throws(AnthropicError) -> CorrectionReply? {
        let text = try await client.send(
            system: CorrectionPrompt.system,
            userMessage: CorrectionPrompt.userMessage(block: block.text),
            model: Self.model,
            maxTokens: block.text.utf16.count / 2 + Self.replyOverheadTokens,
            timeout: Self.timeout,
            log: Log.liveCorrection
        )
        return text.flatMap(CorrectionReply.parse)
    }
}
