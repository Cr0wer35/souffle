import AppKit
import ApplicationServices
import SouffleCore
import os

/// Ce que les apps laissent voir d'un appel : qui utilise le micro (serveur audio), et, pour les seules apps qui
/// l'utilisent, les titres de leurs fenêtres (accessibilité). Lu hors du thread principal, dans un budget de temps.
///
/// Un signal par app parente (`CallDetector.parentBundleID`) : le micro apparaît souvent sur un processus
/// auxiliaire (« Google Chrome Helper », « modulehost ») et les titres sur l'app elle-même. `AXEnhancedUserInterface`
/// n'est jamais posé (T16).
enum CallSignalReader {
    private static let audioBudget: DispatchTimeInterval = .seconds(2)
    private static let audioReader = HALReader(label: "com.cr0wer35.souffle.call-signals.hal")
    private static let accessibilityBudget: Duration = .milliseconds(300)
    private static let messagingTimeout: Float = 0.25

    private struct WindowTexts: Sendable {
        var titles: [String] = []
        var url: String?
    }

    @MainActor
    static func signals() async -> [CallSignal] {
        guard let microphoneByApp = await microphoneUse() else { return [] }
        let windows = await windowTexts(of: Set(microphoneByApp.filter(\.value).keys))
        return microphoneByApp.keys.sorted().map { app in
            CallSignal(bundleID: app, usesMicrophone: microphoneByApp[app] ?? false,
                       windowTitles: windows[app]?.titles ?? [], url: windows[app]?.url)
        }
    }

    /// Pour chaque app parente qui a un processus audio, si elle utilise le micro. Serveur audio seul, sans
    /// accessibilité : c'est tout ce qui est lu pendant un enregistrement. Nil hors budget.
    @MainActor
    static func microphoneUse() async -> [String: Bool]? {
        guard let processes = await audioReader.read(budget: audioBudget, { try? AudioProcessList.read() }) else {
            Log.audio.error("Call signals: audio process list unavailable or over budget")
            return nil
        }
        var microphoneByApp: [String: Bool] = [:]
        for process in processes {
            guard let bundleID = process.bundleID else { continue }
            let parent = CallDetector.parentBundleID(bundleID)
            microphoneByApp[parent] = (microphoneByApp[parent] ?? false) || process.isRunningInput
        }
        return microphoneByApp
    }

    /// Titres des fenêtres des apps données (identifiants parents en minuscules). Vide sans Accessibilité ou si
    /// les apps ne répondent pas dans le budget.
    @MainActor
    private static func windowTexts(of apps: Set<String>) async -> [String: WindowTexts] {
        guard !apps.isEmpty, AXIsProcessTrusted() else { return [:] }
        // Les identifiants du serveur audio sont comparés en minuscules : « com.google.Chrome » doit correspondre.
        let pids: [(app: String, pid: pid_t)] = NSWorkspace.shared.runningApplications.compactMap { running in
            guard let id = running.bundleIdentifier?.lowercased(), apps.contains(id) else { return nil }
            return (id, running.processIdentifier)
        }
        guard !pids.isEmpty else { return [:] }
        let texts = await race(budget: accessibilityBudget, fallback: nil) { () -> [String: WindowTexts]? in
            Dictionary(pids.map { ($0.app, readWindows(pid: $0.pid)) }, uniquingKeysWith: { first, second in
                WindowTexts(titles: first.titles + second.titles, url: first.url ?? second.url)
            })
        }
        if texts == nil { Log.audio.notice("Call signals: window titles over budget") }
        return texts ?? [:]
    }

    // MARK: - Lecture AX (thread quelconque)

    private static func readWindows(pid: pid_t) -> WindowTexts {
        let app = AXUIElementCreateApplication(pid)
        AXUIElementSetMessagingTimeout(app, messagingTimeout)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return WindowTexts() }
        let titles = windows.compactMap { stringAttribute($0, kAXTitleAttribute) }.filter { !$0.isEmpty }
        // L'URL de la page, quand le navigateur l'expose comme document de la fenêtre.
        let url = windows.lazy.compactMap { stringAttribute($0, kAXDocumentAttribute) }.first { $0.hasPrefix("http") }
        return WindowTexts(titles: titles, url: url)
    }

    private static func stringAttribute(_ element: AXUIElement, _ attribute: String) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value as? String
    }
}
