import os

/// Journaux de Souffle. Jamais de contenu : ni texte dicté, ni contexte, ni touches, ni clés, ni adresse e-mail,
/// jeton ou code de connexion.
/// Lecture : `log stream --predicate 'subsystem == "com.cr0wer35.souffle"' --level info`
enum Log {
    private static let subsystem = "com.cr0wer35.souffle"

    static let hotkey = Logger(subsystem: subsystem, category: "hotkey")
    static let dictation = Logger(subsystem: subsystem, category: "dictation")
    static let audio = Logger(subsystem: subsystem, category: "audio")
    static let permissions = Logger(subsystem: subsystem, category: "permissions")
    static let credentials = Logger(subsystem: subsystem, category: "credentials")
    static let history = Logger(subsystem: subsystem, category: "history")
    static let ui = Logger(subsystem: subsystem, category: "ui")
    static let liveCorrection = Logger(subsystem: subsystem, category: "live-correction")
    /// Réunions : états, durées et nombres seulement ; jamais un titre, un nom ou du texte transcrit.
    static let meetings = Logger(subsystem: subsystem, category: "meetings")
    static let search = Logger(subsystem: subsystem, category: "search")
    static let account = Logger(subsystem: subsystem, category: "account")
}
