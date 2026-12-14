import Foundation
import SouffleCore

/// Demande à Claude la correction d'un paragraphe en cours de frappe.
/// Haiku, effort bas, sans réflexion (`AnthropicClient` l'active seul si l'API la refuse), réponse JSON courte.
struct LiveCorrector: Sendable {
    private static let model = FormattingModel.fast
    private static let timeout: Duration = .seconds(5)
    /// Un texte sélectionné peut être long, et la personne attend sa réponse.
    private static let selectionTimeout: Duration = .seconds(25)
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

    /// Un texte sélectionné, toutes ses lignes en une demande. La réponse est brute : les gardes s'appliquent ligne par
    /// ligne (`SelectionLines.outcome`). nil si elle est illisible, ou si Claude a refusé.
    func correct(_ selection: SelectionLines, style: AppStyle, extras: CorrectionExtras,
                 instructions: String) async throws(AnthropicError) -> CorrectionReply? {
        let request = selection.request
        // La liste des changements peut être plus longue que le texte.
        return try await client.send(
            system: CorrectionPrompt.system(extras, for: .selection(instructions: instructions)),
            userMessage: CorrectionPrompt.userMessage(block: request, style: style),
            model: Self.model,
            maxTokens: request.utf16.count * 3 + Self.replyOverheadTokens,
            timeout: Self.selectionTimeout,
            log: Log.liveCorrection
        ).flatMap(CorrectionReply.parse)
    }
}
