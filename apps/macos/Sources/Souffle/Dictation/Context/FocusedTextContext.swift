import AppKit
import ApplicationServices
import Carbon
import os
import SouffleCore

/// Ce qui entoure le curseur au moment où la dictée commence.
struct FocusedTextContext: Sendable {
    var appName: String?
    var bundleID: String?
    var textBefore = ""
    var selectedText = ""
    var textAfter = ""
    /// Le texte dicté remplacera la sélection : une consigne dictée sans ctrl peut donc la réécrire.
    var selectionCanBeRewritten = false
    /// Champ mot de passe ou saisie sécurisée active : on n'y lit rien et on n'y colle rien.
    var isSecure = false
    /// La lecture a dépassé son budget : on ne sait pas si le champ est sécurisé, il faudra revérifier.
    var readTimedOut = false
}

/// Lit le champ focalisé via l'API d'accessibilité, hors du thread principal et dans un budget de temps :
/// une app lente à répondre ne retarde jamais la dictée, qui part alors sans contexte.
enum FocusedTextReader {
    private static let maxCharacters = 500

    @MainActor
    static func read(budget: Duration = .milliseconds(300)) async -> FocusedTextContext {
        let app = NSWorkspace.shared.frontmostApplication
        let base = FocusedTextContext(appName: app?.localizedName, bundleID: app?.bundleIdentifier)
        guard AXIsProcessTrusted() else { return base }
        let pid = app?.processIdentifier
        var timedOut = base
        timedOut.readTimedOut = true
        let context = await race(budget: budget, fallback: timedOut) { readText(into: base, pid: pid) }
        if context.readTimedOut { Log.dictation.notice("Context read over budget: dictation continues without context") }
        return context
    }

    /// Le champ focalisé est-il sécurisé ? `nil` si l'app n'a pas répondu dans le budget.
    @MainActor
    static func focusedFieldIsSecure(budget: Duration = .milliseconds(300)) async -> Bool? {
        guard AXIsProcessTrusted() else { return nil }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        return await race(budget: budget, fallback: nil) { () -> Bool? in
            if IsSecureEventInputEnabled() { return true }
            return AXNode.focused(orIn: pid).map(isSecure) ?? false
        }
    }

    // MARK: - Lecture AX (thread quelconque)

    private static func readText(into base: FocusedTextContext, pid: pid_t?) -> FocusedTextContext {
        var context = base
        if IsSecureEventInputEnabled() {
            context.isSecure = true
            return context
        }
        guard let node = AXNode.focused(orIn: pid) else { return context }
        if isSecure(node) {
            context.isSecure = true
            return context
        }
        guard let field = FieldReading(node) else { return context }
        guard let range = field.likelySelection else {
            // Des mots sélectionnés dont on ignore la place : on sait au moins lesquels.
            context.selectedText = field.selectedText ?? ""
            return withRewritableSelection(context, isWeb: field.isWeb)
        }

        let text = field.text as NSString
        let location = min(max(range.lowerBound, 0), text.length)
        let length = min(range.count, text.length - location)
        let beforeStart = max(0, location - maxCharacters)
        let afterEnd = min(text.length, location + length + maxCharacters)
        context.textBefore = text.substring(with: NSRange(location: beforeStart, length: location - beforeStart))
        context.selectedText = text.substring(with: NSRange(location: location, length: length))
        context.textAfter = text.substring(with: NSRange(location: location + length, length: afterEnd - location - length))
        return withRewritableSelection(context, isWeb: field.isWeb)
    }

    private static func withRewritableSelection(_ read: FocusedTextContext, isWeb: Bool) -> FocusedTextContext {
        var context = read
        context.selectionCanBeRewritten = SelectionDictation.applies(
            selectedText: context.selectedText, bundleID: context.bundleID, isWeb: isWeb)
        return context
    }

    private static func isSecure(_ node: AXNode) -> Bool {
        node.subrole == (kAXSecureTextFieldSubrole as String)
    }
}
