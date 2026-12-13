import Foundation

/// Les sorties audio du Mac, désignées par leur identité durable (`uid`).
public protocol AudioOutputs {
    /// La sortie choisie dans les réglages Son.
    func currentUID() -> String?
    /// nil : la sortie n'est pas branchée.
    func controls(of uid: String) -> OutputControls?
    /// Faux si l'appareil n'a pas pris le réglage.
    func setMuted(_ isMuted: Bool, on uid: String) -> Bool
    func setVolume(_ volume: Float, on uid: String) -> Bool
}

/// Une sortie que Souffle a coupée et pas encore rendue.
public struct OutputCutRecord: Codable, Equatable, Sendable {
    public let deviceUID: String
    public let cut: OutputCut
    public let date: Date
    /// Débranchée la dernière fois qu'on l'a cherchée : la note vaut jusqu'à son retour, même des jours plus tard. Si
    /// elle revient pendant que Souffle est fermé et que l'utilisateur la recoupe, son choix est perdu : c'est rare, et
    /// un casque muet pour de bon est pire.
    public fileprivate(set) var isUnplugged = false
}

/// Coupe la sortie pendant une dictée et la rend après, quoi qu'il arrive entre-temps. Une note par sortie : elle est
/// enregistrée avant de couper, et effacée seulement quand le son est rendu ou que l'utilisateur l'a changé lui-même.
public struct OutputMuteKeeper<Outputs: AudioOutputs> {
    public enum CutResult: Equatable, Sendable {
        case cut, alreadySilent, noControl, refused, noOutput
    }

    /// Après un arrêt brutal, une note plus vieille ne dit plus rien : l'utilisateur a pu remettre puis recouper le son.
    static var crashLimit: TimeInterval { 3600 }

    public private(set) var records: [OutputCutRecord]
    private var isDictating = false
    private let outputs: Outputs
    private let save: ([OutputCutRecord]) -> Void

    /// `saved` : ce qu'un arrêt brutal a laissé. À rendre par `giveBackPending`.
    public init(outputs: Outputs, saved: [OutputCutRecord], now: Date, save: @escaping ([OutputCutRecord]) -> Void) {
        self.outputs = outputs
        self.save = save
        records = saved.filter { $0.isUnplugged || (0..<Self.crashLimit).contains(now.timeIntervalSince($0.date)) }
        if records != saved { save(records) }
    }

    public mutating func dictationStarted(at now: Date) -> CutResult {
        isDictating = true
        guard let uid = outputs.currentUID(), let controls = outputs.controls(of: uid) else { return .noOutput }
        if let record = records.first(where: { $0.deviceUID == uid }) {
            // Toujours coupée par nous (dictées rapprochées, ou pas encore rendue) : son état d'origine est déjà noté.
            guard OutputMuteRule.giveBack(record.cut, now: controls) == .leave else {
                noteUnplugged(false, uid)
                return .cut
            }
            forget(uid)
        }
        guard let cut = OutputMuteRule.cut(controls) else {
            return controls.isMuted == nil && controls.volume == nil ? .noControl : .alreadySilent
        }
        records.append(OutputCutRecord(deviceUID: uid, cut: cut, date: now))
        save(records)
        guard apply(cut, to: uid) else {
            forget(uid)
            return .refused
        }
        return .cut
    }

    public mutating func dictationEnded() {
        isDictating = false
        giveBackPending()
    }

    /// Rend ce qui peut l'être, sauf pendant une dictée. À appeler aussi quand une sortie apparaît.
    public mutating func giveBackPending() {
        for record in records {
            guard let controls = outputs.controls(of: record.deviceUID) else {
                noteUnplugged(true, record.deviceUID)
                continue
            }
            let verdict = OutputMuteRule.giveBack(record.cut, now: controls)
            if verdict == .unreadable { continue }
            // Même pendant une dictée : un plantage avant sa fin ne laisse que la note.
            noteUnplugged(false, record.deviceUID)
            guard !isDictating else { continue }
            if verdict == .leave || undo(record) { forget(record.deviceUID) }
        }
    }

    /// Une sortie branchée n'a pas répondu : à réessayer bientôt.
    public var needsRetry: Bool {
        !isDictating && records.contains { outputs.controls(of: $0.deviceUID) != nil }
    }

    private mutating func noteUnplugged(_ isUnplugged: Bool, _ uid: String) {
        guard let index = records.firstIndex(where: { $0.deviceUID == uid }), records[index].isUnplugged != isUnplugged else {
            return
        }
        records[index].isUnplugged = isUnplugged
        save(records)
    }

    private mutating func forget(_ uid: String) {
        records.removeAll { $0.deviceUID == uid }
        save(records)
    }

    private func apply(_ cut: OutputCut, to uid: String) -> Bool {
        switch cut {
        case .mute: outputs.setMuted(true, on: uid)
        case .volume: outputs.setVolume(0, on: uid)
        }
    }

    private func undo(_ record: OutputCutRecord) -> Bool {
        switch record.cut {
        case .mute: outputs.setMuted(false, on: record.deviceUID)
        case .volume(let level): outputs.setVolume(level, on: record.deviceUID)
        }
    }
}
