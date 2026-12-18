import Foundation

/// Échec d'un appel au serveur de Souffle, lu une seule fois ici et dit en français.
/// Le serveur répond `{code, message}` ; `message` est pour les développeurs, jamais affiché ni journalisé.
/// La valeur brute est le `code` du serveur : elle peut aller dans les journaux.
public enum SouffleAPIError: String, Error, CaseIterable, Sendable {
    case invalidRequest = "invalid_request"
    /// Lien ou code inconnu ou déjà utilisé ; code bloqué après cinq erreurs (le lien du même e-mail, lui, sert encore).
    case invalidLink = "invalid_link"
    case expiredLink = "expired_link"
    /// Code faux ; seul le code du dernier e-mail demandé ici est valable.
    case invalidCode = "invalid_code"
    case rateLimited = "rate_limited"
    case signedOut = "signed_out"
    case upgradeRequired = "upgrade_required"
    case upstreamUnavailable = "upstream_unavailable"
    /// Les mots ou les réunions de la semaine gratuite sont épuisés : payer, ou attendre qu'elle reparte.
    case weeklyLimitReached = "weekly_limit_reached"
    /// Un abonnement est en cours, ou l'offre à vie est déjà achetée : rien de plus à payer.
    case alreadyPaid = "already_paid"
    /// L'abonnement attend une carte qui marche : en changer, pas en prendre un deuxième.
    case cardRefused = "card_refused"
    /// Les cent places de l'offre à vie sont prises.
    case offerClosed = "offer_closed"
    /// Rien à arrêter ni à reprendre : jamais abonné, déjà fini, ou acheté à vie.
    case noSubscription = "no_subscription"
    /// La remise pour rester : déjà prise une fois, ou l'abonnement n'est plus mensuel et en cours.
    case offerUnavailable = "offer_unavailable"
    /// Les 14 jours pour changer d'avis sont passés, ou tout est déjà rendu.
    case withdrawClosed = "withdraw_closed"
    /// Bloqué par nous, à la main : seul un message au support y change quelque chose.
    case accountBlocked = "account_blocked"
    /// Dictée, réunions ou textes du jour épuisés. Le serveur compte en jours de Paris.
    case dailyLimitReached = "daily_limit_reached"
    /// Ce que Souffle offre chaque jour à tous les comptes gratuits réunis est épuisé : cet utilisateur n'y est pour rien.
    case freeBudgetReached = "free_budget_reached"
    /// Un lot de progression fait avant la dernière remise à zéro du compte : le corps donne le numéro du compte
    /// (`resetEpoch(in:)`), ce Mac vide le sien. Jamais montré.
    case progressReset = "progress_reset"
    case `internal` = "internal"
    /// Le serveur n'a pas pu être joint (hors ligne, serveur arrêté, adresse introuvable).
    case offline
    case timeout
    /// Le serveur a répondu oui, mais cette version ne sait pas lire sa réponse : redemander donnerait la même.
    case unreadableAnswer = "unreadable_answer"

    /// Ce que l'app constate seule : jamais un code du serveur.
    private static let local: Set<SouffleAPIError> = [.offline, .timeout, .unreadableAnswer]

    /// Réponse en erreur. Un code que cette version ne connaît pas (serveur plus récent) ou un corps illisible
    /// (proxy en panne) se rabat sur le statut HTTP : une ancienne version doit toujours pouvoir lire `/v1`.
    public init(status: Int, body: Data) {
        struct Body: Decodable { let code: String }
        let code = (try? JSONDecoder().decode(Body.self, from: body))?.code
        if let code, let known = SouffleAPIError(rawValue: code), !Self.local.contains(known) {
            self = known
            return
        }
        self = switch status {
        case 400: .invalidRequest
        case 401: .signedOut
        case 402: .weeklyLimitReached
        case 426: .upgradeRequired
        case 429: .rateLimited
        case 502, 503, 504: .upstreamUnavailable
        default: .internal
        }
    }

    /// Le numéro de remise à zéro du compte, dans le corps d'un refus `progress_reset` ; nil pour tout autre corps.
    public static func resetEpoch(in body: Data) -> Int? {
        struct Body: Decodable {
            let code: String
            let epoch: Int
        }
        guard let refusal = try? JSONDecoder().decode(Body.self, from: body), refusal.code == progressReset.rawValue else { return nil }
        return refusal.epoch
    }

    /// Échec du réseau : seul le délai dépassé se distingue, tout le reste revient à « injoignable ».
    public init(_ error: URLError) {
        self = error.code == .timedOut ? .timeout : .offline
    }

    /// Retrouvée dans ce qu'une dictée ratée remonte, quelle que soit l'étape ; nil si le serveur n'y est pour rien.
    public init?(in error: any Error) {
        switch error {
        case TranscriptionError.souffle(let failure), FormattingError.anthropic(.souffle(let failure)): self = failure
        default: return nil
        }
    }

    /// Attendre un peu peut suffire. Faux : seul l'utilisateur (ou minuit) y changera quelque chose.
    public var mayPassOnRetry: Bool {
        switch self {
        case .rateLimited, .upstreamUnavailable, .internal, .offline, .timeout: true
        case .invalidRequest, .invalidLink, .expiredLink, .invalidCode, .signedOut, .upgradeRequired,
             .weeklyLimitReached, .alreadyPaid, .cardRefused, .offerClosed, .noSubscription, .offerUnavailable,
             .withdrawClosed, .accountBlocked, .dailyLimitReached, .freeBudgetReached, .progressReset, .unreadableAnswer: false
        }
    }

    /// Phrase complète, affichée sous le champ dans la fenêtre. La pastille a la sienne (`pillMessage`).
    public var message: String {
        switch self {
        case .invalidRequest:
            "Vérifiez ce que vous avez saisi, puis réessayez."
        case .invalidLink:
            "Ce lien ou ce code n’est plus valable. Demandez un nouveau lien."
        case .expiredLink:
            "Ce lien a expiré\u{00A0}: il n’est valable que 15\u{00A0}minutes. Demandez un nouveau lien."
        case .invalidCode:
            "Code incorrect. Vérifiez-le, et utilisez le code du dernier e-mail reçu."
        case .rateLimited:
            "Trop de tentatives. Patientez quelques minutes avant de réessayer."
        case .signedOut:
            "Votre session a pris fin. Reconnectez-vous."
        case .upgradeRequired:
            "Cette version de Souffle n’est plus prise en charge. Installez la dernière version."
        case .upstreamUnavailable:
            "Le service est momentanément indisponible. Réessayez dans quelques minutes."
        case .weeklyLimitReached:
            "Votre semaine gratuite est utilisée. Elle repart sept jours après son début, ou continuez sans compter."
        case .alreadyPaid:
            "Vous avez déjà payé Souffle\u{00A0}: il n’y a rien de plus à régler."
        case .cardRefused:
            "Votre carte a été refusée. Changez-la dans Réglages\u{00A0}› Compte."
        case .offerClosed:
            "Toutes les places de l’offre à vie sont prises."
        case .noSubscription:
            "Vous n’avez plus d’abonnement en cours."
        case .offerUnavailable:
            "Cette offre n’est plus disponible pour votre abonnement."
        case .withdrawClosed:
            "Les 14\u{00A0}jours pour changer d’avis sont passés, ou votre achat vous a déjà été remboursé."
        case .accountBlocked:
            "Votre compte Souffle est bloqué. Écrivez-nous."
        case .dailyLimitReached:
            "Vous avez atteint la limite du jour. Elle repart à zéro à minuit, heure de Paris."
        case .freeBudgetReached:
            "La part gratuite de Souffle est épuisée pour aujourd’hui. Revenez demain."
        case .progressReset:
            "Votre progression a été remise à zéro sur un autre Mac."
        case .internal:
            "Une erreur est survenue de notre côté. Réessayez dans un instant."
        case .offline:
            "Impossible de joindre Souffle. Vérifiez votre connexion à Internet."
        case .timeout:
            "Souffle met trop de temps à répondre. Réessayez."
        case .unreadableAnswer:
            "Souffle ne peut pas transcrire pour l’instant. Vérifiez qu’il est à jour, ou réessayez plus tard."
        }
    }

    /// Quelques mots pour la pastille, qui n'a qu'une ligne, et pour les notes d'une réunion.
    public var pillMessage: String {
        switch self {
        case .invalidRequest: "Demande refusée par Souffle"
        case .invalidLink, .expiredLink: "Lien de connexion expiré"
        case .invalidCode: "Code incorrect"
        case .rateLimited: "Trop de demandes, réessayez"
        case .signedOut: "Connectez-vous à Souffle"
        case .upgradeRequired: "Installez la dernière version de Souffle"
        case .upstreamUnavailable: "Service indisponible, réessayez"
        case .weeklyLimitReached: "Semaine gratuite utilisée"
        case .alreadyPaid: "Souffle est déjà payé"
        case .cardRefused: "Carte refusée, à changer"
        case .offerClosed: "Offre à vie terminée"
        case .noSubscription: "Aucun abonnement en cours"
        case .offerUnavailable: "Offre plus disponible"
        case .withdrawClosed: "Délai de 14\u{00A0}jours passé"
        case .accountBlocked: "Compte Souffle bloqué"
        case .dailyLimitReached: "Limite du jour atteinte"
        case .freeBudgetReached: "Complet pour aujourd’hui, revenez demain"
        case .progressReset: "Progression remise à zéro"
        case .internal: "Erreur de Souffle, réessayez"
        case .offline, .timeout: "Serveur Souffle injoignable"
        case .unreadableAnswer: "Souffle en panne, réessayez plus tard"
        }
    }

    /// La dictée a été transcrite, mais sa mise en forme refusée : le texte est collé comme il a été dit, et la pastille
    /// dit pourquoi.
    public var pastedAsIsMessage: String {
        let reason = switch self {
        case .weeklyLimitReached: "semaine gratuite utilisée"
        case .accountBlocked: "compte bloqué"
        case .dailyLimitReached: "limite du jour atteinte"
        case .freeBudgetReached: "complet aujourd’hui"
        case .signedOut: "connectez-vous à Souffle"
        case .upgradeRequired: "mettez Souffle à jour"
        case .offline, .timeout: "serveur injoignable"
        case .rateLimited: "trop de demandes"
        case .upstreamUnavailable: "service indisponible"
        case .invalidRequest, .invalidLink, .expiredLink, .invalidCode, .alreadyPaid, .cardRefused, .offerClosed, .noSubscription,
             .offerUnavailable, .withdrawClosed, .progressReset, .internal, .unreadableAnswer:
            "erreur de Souffle"
        }
        return "Collé tel quel\u{00A0}: \(reason)"
    }
}

extension SouffleAPIError: LocalizedError {
    public var errorDescription: String? { message }
}
