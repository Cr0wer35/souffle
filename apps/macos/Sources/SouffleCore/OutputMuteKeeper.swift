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
    public fileprivate(set) var lastKnown: LastKnown

    /// Ce que Souffle a vu de cette sortie en dernier ; la durée de vie de la note en dépend.
    public enum LastKnown: Codable, Equatable, Sendable {
        /// Branchée, et son réglage lu à cette heure.
        case seen(Date)
        /// La note vaut jusqu'au retour de la sortie, même des jours plus tard. Si elle revient pendant que Souffle est
        /// fermé et que l'utilisateur la recoupe, son choix est perdu : c'est rare, et un casque muet pour de bon est pire.
        case unplugged
    }

    /// Au lancement, une note plus vieille ne dit plus rien : l'utilisateur a pu remettre puis recouper le son. Après un
    /// arrêt brutal, ou parce que la sortie, restée branchée, n'a pas repris son réglage avant la fermeture.
    private static let crashLimit: TimeInterval = 3600

    func isTrusted(at now: Date) -> Bool {
        switch lastKnown {
        case .seen(let date): (0..<Self.crashLimit).contains(now.timeIntervalSince(date))
        case .unplugged: true
        }
    }
}

/// Coupe la sortie pendant une dictée et la rend après, quoi qu'il arrive entre-temps. Une note par sortie : elle est
/// enregistrée avant de couper, et effacée seulement quand le son est rendu ou que l'utilisateur l'a changé lui-même.
public struct OutputMuteKeeper<Outputs: AudioOutputs> {
    public enum CutResult: Equatable, Sendable {
        case cut, alreadySilent, noControl, refused, noOutput
    }

    public private(set) var records: [OutputCutRecord]
    private var isDictating = false
    /// Sorties dont la coupure a été lue sur l'appareil : seulement là, un son rallumé est le choix de l'utilisateur,
    /// pas un appareil lent à obéir, ni un casque qui revient avant d'avoir repris son réglage.
    private var confirmedCuts: Set<String> = []
    private let outputs: Outputs
    private let save: ([OutputCutRecord]) -> Void

    /// `saved` : ce qu'un arrêt brutal a laissé. À rendre par `giveBackPending`.
    public init(outputs: Outputs, saved: [OutputCutRecord], now: Date, save: @escaping ([OutputCutRecord]) -> Void) {
        self.outputs = outputs
        self.save = save
        records = saved.filter { $0.isTrusted(at: now) }
        if records != saved { save(records) }
    }

    public mutating func dictationStarted(at now: Date) -> CutResult {
        isDictating = true
        guard let uid = outputs.currentUID(), let controls = outputs.controls(of: uid) else { return .noOutput }
        if let record = records.first(where: { $0.deviceUID == uid }) {
            // Toujours coupée par nous (dictées rapprochées, ou pas encore rendue) : son état d'origine est déjà noté.
            switch OutputMuteRule.giveBack(record.cut, now: controls) {
            case .unreadable: return .cut
            case .giveBack:
                confirmedCuts.insert(uid)
                note(.seen(now), uid)
                return .cut
            case .leave: forget(uid)
            }
        }
        guard let cut = OutputMuteRule.cut(controls) else {
            return controls.isMuted == nil && controls.volume == nil ? .noControl : .alreadySilent
        }
        records.append(OutputCutRecord(deviceUID: uid, cut: cut, lastKnown: .seen(now)))
        save(records)
        guard apply(cut, to: uid) else {
            forget(uid)
            return .refused
        }
        soundChanged(on: uid)
        return .cut
    }

    public mutating func dictationEnded(at now: Date) {
        isDictating = false
        giveBackPending(at: now)
    }

    /// Rend ce qui peut l'être, sauf pendant une dictée. À appeler aussi quand une sortie apparaît.
    public mutating func giveBackPending(at now: Date) {
        for record in records {
            guard let controls = outputs.controls(of: record.deviceUID) else {
                noteUnplugged(record.deviceUID)
                continue
            }
            let verdict = OutputMuteRule.giveBack(record.cut, now: controls)
            if verdict == .unreadable { continue }
            // Même pendant une dictée : un plantage avant sa fin ne laisse que la note.
            note(.seen(now), record.deviceUID)
            if isDictating {
                follow(verdict, on: record.deviceUID)
            } else if verdict == .leave || undo(record) {
                forget(record.deviceUID)
            }
        }
    }

    /// Marque les sorties absentes. Séparé, pour être fait dès le débranchement : un plantage peut suivre aussitôt.
    public mutating func noteUnplugged() {
        for record in records where record.lastKnown != .unplugged && outputs.controls(of: record.deviceUID) == nil {
            noteUnplugged(record.deviceUID)
        }
    }

    private mutating func noteUnplugged(_ uid: String) {
        confirmedCuts.remove(uid)
        note(.unplugged, uid)
    }

    /// Le réglage d'une sortie a changé : rallumée pendant que Souffle la tient coupée, elle est à l'utilisateur, même
    /// s'il la recoupe avant la fin de la dictée.
    public mutating func soundChanged(on uid: String) {
        guard let record = records.first(where: { $0.deviceUID == uid }), let controls = outputs.controls(of: uid) else { return }
        follow(OutputMuteRule.giveBack(record.cut, now: controls), on: uid)
    }

    private mutating func follow(_ verdict: OutputMuteRule.GiveBack, on uid: String) {
        switch verdict {
        case .giveBack: confirmedCuts.insert(uid)
        case .leave where confirmedCuts.contains(uid): forget(uid)
        case .leave, .unreadable: break
        }
    }

    /// Une sortie branchée n'a pas répondu : à réessayer bientôt.
    public var needsRetry: Bool {
        !isDictating && records.contains { outputs.controls(of: $0.deviceUID) != nil }
    }

    private mutating func note(_ lastKnown: OutputCutRecord.LastKnown, _ uid: String) {
        guard let index = records.firstIndex(where: { $0.deviceUID == uid }), records[index].lastKnown != lastKnown else {
            return
        }
        records[index].lastKnown = lastKnown
        save(records)
    }

    private mutating func forget(_ uid: String) {
        confirmedCuts.remove(uid)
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
