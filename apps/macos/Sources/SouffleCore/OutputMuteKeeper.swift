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
///
/// Un son allumé alors que Souffle l'a coupé a plusieurs causes : l'utilisateur, mais aussi un réglage demandé et pas
/// encore pris, ou un appareil qui change de profil ou qui revient. Une seule lecture ne les sépare pas : effacer la note
/// à tort laisse la sortie muette pour de bon. C'est l'utilisateur quand la coupure avait été constatée et que le son
/// reste allumé `heardLongEnough`.
public struct OutputMuteKeeper<Outputs: AudioOutputs> {
    public enum CutResult: Equatable, Sendable {
        case cut, alreadySilent, noControl, refused, noOutput
    }

    /// Ce qui a été lu d'une sortie depuis sa coupure. Aucune valeur : la coupure n'a pas encore été constatée.
    private enum Observed {
        case silent
        case heard(since: Date)
    }

    public private(set) var records: [OutputCutRecord]
    private var observed: [String: Observed] = [:]
    private var isDictating = false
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
                observed[uid] = .silent
                note(.seen(now), uid)
                return .cut
            case .leave: forget(uid) // allumée, quelle qu'en soit la cause : elle se coupe de nouveau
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
        soundChanged(on: uid, at: now)
        return .cut
    }

    public mutating func dictationEnded(at now: Date) {
        isDictating = false
        giveBackPending(at: now)
    }

    /// Relit chaque sortie notée. À appeler aussi quand une sortie apparaît.
    public mutating func giveBackPending(at now: Date) {
        for record in records { check(record, at: now) }
    }

    /// Le réglage d'une sortie a changé, par Souffle ou par l'utilisateur.
    public mutating func soundChanged(on uid: String, at now: Date) {
        if let record = records.first(where: { $0.deviceUID == uid }) { check(record, at: now) }
    }

    /// Marque les sorties absentes. Séparé, pour être fait dès le débranchement : un plantage peut suivre aussitôt.
    public mutating func noteUnplugged() {
        for record in records where record.lastKnown != .unplugged && outputs.controls(of: record.deviceUID) == nil {
            noteUnplugged(record.deviceUID)
        }
    }

    /// Une sortie vient de se rallumer : à relire après `heardLongEnough`, même pendant une dictée.
    public var awaitsRecheck: Bool {
        observed.values.contains { if case .heard = $0 { true } else { false } }
    }

    /// Une sortie branchée attend encore son son : à réessayer bientôt.
    public var needsRetry: Bool {
        !isDictating && records.contains { outputs.controls(of: $0.deviceUID) != nil }
    }

    /// Les essais sont finis : une sortie allumée dont la coupure n'a jamais été constatée n'attend plus rien.
    public mutating func giveUp() {
        for record in records {
            guard let controls = outputs.controls(of: record.deviceUID),
                  OutputMuteRule.giveBack(record.cut, now: controls) == .leave else { continue }
            forget(record.deviceUID)
        }
    }

    /// La seule lecture qui décide du sort d'une note, pendant une dictée comme après.
    private mutating func check(_ record: OutputCutRecord, at now: Date) {
        let uid = record.deviceUID
        guard let controls = outputs.controls(of: uid) else { return noteUnplugged(uid) }
        let verdict = OutputMuteRule.giveBack(record.cut, now: controls)
        if verdict == .unreadable { return }
        // Même pendant une dictée : un plantage avant sa fin ne laisse que la note.
        note(.seen(now), uid)
        if verdict == .giveBack {
            observed[uid] = .silent
            if !isDictating, undo(record) { forget(uid) }
            return
        }
        switch observed[uid] {
        case nil: break
        case .silent: observed[uid] = .heard(since: now)
        case .heard(let since) where now.timeIntervalSince(since) >= OutputMuteRule.heardLongEnough: forget(uid)
        case .heard: break
        }
    }

    private mutating func noteUnplugged(_ uid: String) {
        observed[uid] = nil
        note(.unplugged, uid)
    }

    private mutating func note(_ lastKnown: OutputCutRecord.LastKnown, _ uid: String) {
        guard let index = records.firstIndex(where: { $0.deviceUID == uid }), records[index].lastKnown != lastKnown else {
            return
        }
        records[index].lastKnown = lastKnown
        save(records)
    }

    private mutating func forget(_ uid: String) {
        observed[uid] = nil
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
