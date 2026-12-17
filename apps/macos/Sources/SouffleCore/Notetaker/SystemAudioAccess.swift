/// Ce qu'on sait de la permission « son du Mac ». macOS ne permet pas de la lire (T2) : on la déduit de ce que les
/// enregistrements ont capté, et on la garde d'un lancement à l'autre. Valeur brute stockée telle quelle.
public enum SystemAudioAccess: String, Sendable {
    /// Aucun enregistrement n'a encore capté le son du Mac : la demande viendra au premier.
    case notAsked = "not_asked"
    /// Un enregistrement a capté du son.
    case works
    /// Que des zéros pendant qu'une autre app jouait du son : la permission est sans doute refusée.
    case looksBlocked = "looks_blocked"

    /// Ce que la dernière capture a montré ; elle l'emporte sur les précédentes (permission rendue, ou retirée).
    public enum Evidence: Sendable {
        case soundCaptured
        case silentWhileAudioPlays
    }

    public func after(_ evidence: Evidence) -> SystemAudioAccess {
        switch evidence {
        case .soundCaptured: .works
        case .silentWhileAudioPlays: .looksBlocked
        }
    }
}
