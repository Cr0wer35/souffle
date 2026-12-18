import Foundation

/// Ce que le plan attend d'un Mac (`tasks/progress-account/plan.md`), écrit sans regarder le registre : à quel compte
/// va chaque dictée, ce qui a le droit de se perdre, quand « Remettre à zéro » se peut et à quel compte elle est due.
/// Les dictées sont désignées par leur numéro.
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
    /// Effacées, d'un compte supprimé, ou ajoutées par le Mac d'origine à un lot que sa copie envoie aussi : elles
    /// peuvent ne jamais arriver.
    private(set) var mayBeLost: Set<Int> = []
    /// Les comptes à qui une remise à zéro faite ici est due, tant que le serveur n'y a pas répondu.
    private(set) var erasesOwed: Set<UUID> = []
    /// Supprimés avant que le total de la connexion les ait nommés, alors qu'ils étaient le compte de ce Mac. Plan,
    /// « Known limits » : ce Mac ne le sait pas, sa progression reste à ce compte et ne part plus.
    private var stranded: Set<UUID> = []

    init() {}

    mutating func sessionOpened() {
        sessionKnown = false
    }

    /// Les dictées que rejoint celle qui se fait maintenant.
    func landing(sessionOpen: Bool) -> Set<Int> {
        landsWithNewcomers(sessionOpen: sessionOpen) ? newcomers : held
    }

    private func landsWithNewcomers(sessionOpen: Bool) -> Bool {
        sessionOpen && !sessionKnown && macAccount != nil
    }

    mutating func dictated(_ index: Int, sessionOpen: Bool) {
        if landsWithNewcomers(sessionOpen: sessionOpen) { newcomers.insert(index) } else { held.insert(index) }
        markStranded()
    }

    /// Plan, « A Mac copied to another » : « What can be lost: dictations the original Mac adds to the batch that was
    /// open at the copy ».
    mutating func letGo(_ index: Int) {
        mayBeLost.insert(index)
    }

    /// La progression de ce Mac va à un compte supprimé qu'il n'a pas reconnu.
    var ownedByAStrandedAccount: Bool {
        macAccount.map(stranded.contains) ?? false
    }

    /// Le compte où chaque dictée doit finir, connexions fermées ; aucun pour celles qui sont effacées ou parties
    /// avec un compte supprimé.
    var destinations: [Int: UUID] {
        var destinations: [Int: UUID] = [:]
        for (account, kept) in aside {
            for index in kept { destinations[index] = account }
        }
        if let macAccount {
            for index in held { destinations[index] = macAccount }
        }
        return destinations
    }

    /// Le total de la connexion nomme `account`.
    mutating func read(_ account: UUID) {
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

    /// Déconnexion, ou session refusée : ce qui attendait le compte de la connexion reste à ce Mac.
    mutating func sessionClosed() {
        held.formUnion(newcomers)
        newcomers = []
        markStranded()
        sessionKnown = false
    }

    /// Le compte `account` de la connexion est supprimé : ce qui allait à lui ne va plus nulle part (plan, phase 1 :
    /// « gone with the account »), ni la remise à zéro qui lui était due ; la progression de ce Mac n'est la sienne
    /// que si son total l'a dit (« Tried and failed » : « a wipe limited to an owner known to be that account »).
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

    /// Plan, « Tried and failed » : « no reset while signed in and the account not yet named ».
    func canErase(sessionOpen: Bool) -> Bool {
        !sessionOpen || sessionKnown
    }

    /// « Remettre à zéro », là où le plan le permet : ce Mac se vide tout de suite, et l'effacement est dû à son
    /// compte, rendu ici ; jamais envoyée, il n'y a rien à effacer ailleurs. Ce qui est gardé pour d'autres comptes
    /// reste, comme ce qui leur est dû.
    mutating func erasedHere() -> UUID? {
        emptyThisMac()
        if let macAccount { erasesOwed.insert(macAccount) }
        return macAccount
    }

    /// Une remise à zéro que le plan ne permet pas, et qu'un registre fautif a faite quand même (règle (e)) : la
    /// personne a vu ce Mac se vider, rien de nouveau n'est dû puisque aucun compte n'est nommé, et ce qui était dû
    /// le reste.
    mutating func emptiedOutsideThePlan() {
        emptyThisMac()
    }

    private mutating func emptyThisMac() {
        mayBeLost.formUnion(held.union(newcomers))
        held = []
        newcomers = []
    }

    private mutating func markStranded() {
        if ownedByAStrandedAccount { mayBeLost.formUnion(held) }
    }

    /// Le serveur a répondu à une remise à zéro de `account`. Faux s'il ne lui en était dû aucune.
    mutating func erasedOnServer(_ account: UUID) -> Bool {
        erasesOwed.remove(account) != nil
    }
}
