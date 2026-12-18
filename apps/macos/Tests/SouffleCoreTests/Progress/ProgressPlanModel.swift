import Foundation

/// Où chaque dictée doit aller d'après le plan (`tasks/progress-account/plan.md`), écrit sans regarder le registre :
/// ce qui a le droit de se perdre, et à quel compte une remise à zéro est due. Les dictées sont désignées par leur
/// numéro.
struct ProgressPlanModel {
    /// Le compte de la progression de ce Mac ; nil : jamais envoyée, elle ira au premier compte lu (Decisions,
    /// « Signing in with another address »).
    private(set) var macAccount: UUID?
    /// Le total de la connexion ouverte a dit son compte.
    private(set) var sessionKnown = false
    /// Les dictées de la progression de ce Mac.
    private var held: Set<Int> = []
    /// Faites dans une connexion dont le compte n'est pas encore connu, quand la progression a déjà un compte : elles
    /// vont au compte de la connexion, ou à celui de ce Mac si elle se ferme avant.
    private var newcomers: Set<Int> = []
    /// Gardées pour un autre compte connecté ici avant, jusqu'à son retour.
    private var aside: [UUID: Set<Int>] = [:]
    /// Effacées, ou d'un compte supprimé : elles peuvent ne jamais arriver.
    private(set) var mayBeLost: Set<Int> = []
    /// Les comptes à qui une remise à zéro faite ici est due.
    private(set) var erasesOwed: Set<UUID> = []
    /// Remis à zéro dans la connexion avant que son total ait dit son compte : dû au compte que ce total nommera.
    private var eraseOnArrival = false
    /// Supprimés avant que le total de la connexion les ait nommés, alors qu'ils étaient le compte de ce Mac. Plan,
    /// « Tried and failed » : « a wipe limited to an owner known to be that account » ; ce Mac ne le sait pas, sa
    /// progression reste à ce compte et ne part plus. Ni le plan ni ce passage ne disent quoi faire de mieux.
    private var stranded: Set<UUID> = []

    init() {}

    mutating func sessionOpened() {
        sessionKnown = false
        eraseOnArrival = false
    }

    mutating func dictated(_ index: Int, sessionOpen: Bool) {
        if sessionOpen, !sessionKnown, macAccount != nil { newcomers.insert(index) } else { held.insert(index) }
        markStranded()
    }

    /// La progression de ce Mac va à un compte supprimé qu'il n'a pas reconnu.
    var ownedByAStrandedAccount: Bool {
        macAccount.map(stranded.contains) ?? false
    }

    /// Le total de la connexion nomme `account`.
    mutating func read(_ account: UUID) {
        if eraseOnArrival {
            // Plan, « Remettre à zéro » : « the account the next total names is erased » ; ce que ce Mac gardait pour
            // lui date d'avant.
            mayBeLost.formUnion(aside.removeValue(forKey: account) ?? [])
            erasesOwed.insert(account)
            eraseOnArrival = false
        }
        switch macAccount {
        case nil:
            held.formUnion(aside.removeValue(forKey: account) ?? [])
        case account?:
            break
        case let previous?:
            aside[previous] = held
            held = aside.removeValue(forKey: account) ?? []
        }
        macAccount = account
        held.formUnion(newcomers)
        newcomers = []
        sessionKnown = true
    }

    /// Déconnexion, ou session refusée : ce qui attendait le compte de la connexion reste à ce Mac, et la remise à
    /// zéro qui attendait ce compte n'attend plus.
    mutating func sessionClosed() {
        held.formUnion(newcomers)
        newcomers = []
        markStranded()
        eraseOnArrival = false
        sessionKnown = false
    }

    /// Le compte `account` de la connexion est supprimé : ce qui allait à lui ne va plus nulle part (plan, phase 1 :
    /// « gone with the account ») ; la progression de ce Mac n'est la sienne que si son total l'a dit (« Tried and
    /// failed » : « a wipe limited to an owner known to be that account »).
    mutating func accountDeleted(_ account: UUID) {
        if sessionKnown {
            mayBeLost.formUnion(held)
            held = []
            macAccount = nil
        } else {
            mayBeLost.formUnion(newcomers)
            newcomers = []
            // Ce Mac ne sait pas que c'était sa progression : elle reste ici, au compte supprimé.
            if macAccount == account { stranded.insert(account) }
        }
        mayBeLost.formUnion(aside.removeValue(forKey: account) ?? [])
        erasesOwed.remove(account)
        sessionClosed()
    }

    /// Plan, « Remettre à zéro » : « Without network, the Mac empties at once » ; dû au compte de la connexion, à
    /// celui que son total nommera, ou, déconnecté, au compte de ce Mac.
    mutating func erasedHere(sessionOpen: Bool) {
        mayBeLost.formUnion(held.union(newcomers))
        held = []
        newcomers = []
        eraseOnArrival = sessionOpen && !sessionKnown
        if !eraseOnArrival, let macAccount { erasesOwed.insert(macAccount) }
    }

    private mutating func markStranded() {
        if ownedByAStrandedAccount { mayBeLost.formUnion(held) }
    }

    /// Le serveur a vidé le total de `account`. Faux s'il ne lui était dû aucune remise à zéro.
    mutating func erasedOnServer(_ account: UUID) -> Bool {
        erasesOwed.remove(account) != nil
    }
}
