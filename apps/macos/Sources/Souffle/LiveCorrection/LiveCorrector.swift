import Foundation
import SouffleCore

/// Demande à Claude la correction d'un paragraphe en cours de frappe.
/// Haiku, effort bas, sans réflexion (`AnthropicClient` l'active seul si l'API la refuse), réponse JSON courte.
struct LiveCorrector: Sendable {
    private static let model = FormattingModel.fast
    private static let timeout: Duration = .seconds(5)
    /// La réponse redit le paragraphe (environ un jeton pour deux à quatre caractères), plus l'enveloppe JSON et la liste
    /// des changements avec leur catégorie.
    private static let replyOverheadTokens = 256

    let client: AnthropicClient

    /// nil si la réponse n'est pas l'objet JSON attendu, ou si Claude a refusé.
    /// `stillTyping` : demandée par une pause, et non par la personne.
    func correct(_ block: TextBlock, style: AppStyle, extras: CorrectionExtras, stillTyping: Bool) async throws(AnthropicError) -> CorrectionReply? {
        let text = try await client.send(
            system: CorrectionPrompt.system(extras),
            userMessage: CorrectionPrompt.userMessage(block: block.text, style: style),
            model: Self.model,
            maxTokens: block.text.utf16.count / 2 + Self.replyOverheadTokens,
            timeout: Self.timeout,
            log: Log.liveCorrection
        )
        return text.flatMap(CorrectionReply.parse).map {
            CorrectionRestraint.apply($0, to: block, style: style, extras: extras, stillTyping: stillTyping)
        }
    }
}
