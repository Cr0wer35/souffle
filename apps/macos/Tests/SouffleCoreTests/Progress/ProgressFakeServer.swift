import Foundation
import SouffleCore

/// Le serveur de la progression, réduit à ses règles (`apps/api/src/progress/record.rs`) : un total par compte, un lot
/// d'un autre numéro refusé avec celui du compte, un lot déjà reçu jamais recompté, une remise à zéro par son
/// identifiant. Il note chaque dictée comptée, même effacée depuis : la dictée `i` pèse `10^i` mots, chaque chiffre
/// des mots d'un lot dit combien de fois elle y est.
struct ProgressFakeServer {
    enum Answer {
        case counted(ProgressTotal)
        case reset(epoch: Int)
    }

    private struct Account {
        let salt: Data
        var epoch = 0
        var words = 0
        var dictations = 0
        var batches: Set<UUID> = []
        var lastReset: UUID?
    }

    private var accounts: [UUID: Account]
    private(set) var deleted: Set<UUID> = []
    /// Pour chaque compte, combien de fois chaque dictée y a été comptée.
    private(set) var counted: [UUID: [Int: Int]] = [:]
    /// Les `DELETE` reçus, qu'ils aient effacé ou non.
    private(set) var erasesAsked = 0

    init(accounts: [UUID]) {
        self.accounts = Dictionary(uniqueKeysWithValues: accounts.enumerated().map { index, account in
            (account, Account(salt: Data(repeating: UInt8(index + 1), count: 32)))
        })
    }

    func total(_ account: UUID) -> ProgressTotal {
        let row = accounts[account]!
        return ProgressTotal(account: account, epoch: row.epoch, salt: row.salt, words: row.words,
                             dictations: row.dictations)
    }

    mutating func post(_ body: ProgressBatchBody, to account: UUID) -> Answer {
        var row = accounts[account]!
        guard body.epoch == row.epoch else { return .reset(epoch: row.epoch) }
        if row.batches.insert(body.id).inserted {
            row.words += body.words
            row.dictations += body.dictations
            note(words: body.words, for: account)
        }
        accounts[account] = row
        return .counted(total(account))
    }

    /// `effective` : le total a été vidé ; faux quand l'identifiant est celui de la dernière remise à zéro.
    mutating func erase(_ id: UUID, of account: UUID) -> (epoch: Int, effective: Bool) {
        erasesAsked += 1
        var row = accounts[account]!
        guard row.lastReset != id else { return (row.epoch, false) }
        row.epoch += 1
        row.words = 0
        row.dictations = 0
        row.batches = []
        row.lastReset = id
        accounts[account] = row
        return (row.epoch, true)
    }

    mutating func delete(_ account: UUID) {
        accounts[account] = nil
        deleted.insert(account)
    }

    /// Combien de fois la dictée `index` a été comptée, tous comptes réunis.
    func timesCounted(_ index: Int) -> Int {
        counted.values.reduce(0) { $0 + ($1[index] ?? 0) }
    }

    private mutating func note(words: Int, for account: UUID) {
        var rest = words
        var index = 0
        while rest > 0 {
            if rest % 10 > 0 { counted[account, default: [:]][index, default: 0] += rest % 10 }
            rest /= 10
            index += 1
        }
    }
}
