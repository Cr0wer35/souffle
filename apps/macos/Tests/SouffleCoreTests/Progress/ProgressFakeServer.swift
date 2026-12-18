import Foundation
import SouffleCore

/// Le serveur de la progression, réduit à ses règles (`apps/api/src/progress/record.rs`) : un total par compte, un lot
/// d'un autre numéro refusé avec celui du compte, un lot déjà reçu jamais recompté, une remise à zéro par son
/// identifiant, qui oublie les lots reçus. La dictée `i` pèse `10^i` mots : chaque chiffre des mots d'un lot ou d'un
/// total dit combien de fois elle y est.
struct ProgressFakeServer {
    enum Answer {
        /// `kept` : les mots que le compte garde sous l'identifiant de ce lot, les siens, ou ceux du premier lot reçu
        /// avec cet identifiant.
        case counted(ProgressTotal, kept: Int)
        case reset(epoch: Int)
    }

    private struct Account {
        let salt: Data
        var epoch = 0
        var words = 0
        var dictations = 0
        /// Les lots reçus depuis la dernière remise à zéro, avec leurs mots.
        var batches: [UUID: Int] = [:]
        var lastReset: UUID?
    }

    private var accounts: [UUID: Account]
    private(set) var deleted: Set<UUID> = []
    /// Les dictées qu'un total a tenues deux fois.
    private(set) var countedTwice: Set<Int> = []
    /// Les remises à zéro qui ont vidé un total, par compte.
    private(set) var erasesApplied: [UUID: Int] = [:]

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

    /// Les dictées du total du compte ; nil s'il est supprimé.
    func dictations(of account: UUID) -> Set<Int>? {
        accounts[account].map { Self.dictations(in: $0.words) }
    }

    mutating func post(_ body: ProgressBatchBody, to account: UUID) -> Answer {
        var row = accounts[account]!
        guard body.epoch == row.epoch else { return .reset(epoch: row.epoch) }
        if row.batches[body.id] == nil {
            row.batches[body.id] = body.words
            row.words += body.words
            row.dictations += body.dictations
            countedTwice.formUnion(Self.times(in: row.words).filter { $0.value > 1 }.keys)
        }
        accounts[account] = row
        return .counted(total(account), kept: row.batches[body.id]!)
    }

    /// `effective` : le total a été vidé ; faux quand l'identifiant est celui de la dernière remise à zéro.
    mutating func erase(_ id: UUID, of account: UUID) -> (epoch: Int, effective: Bool) {
        var row = accounts[account]!
        guard row.lastReset != id else { return (row.epoch, false) }
        row.epoch += 1
        row.words = 0
        row.dictations = 0
        row.batches = [:]
        row.lastReset = id
        accounts[account] = row
        erasesApplied[account, default: 0] += 1
        return (row.epoch, true)
    }

    mutating func delete(_ account: UUID) {
        accounts[account] = nil
        deleted.insert(account)
    }

    /// Les dictées que ces mots comptent.
    static func dictations(in words: Int) -> Set<Int> {
        Set(times(in: words).keys)
    }

    /// Combien de fois ces mots comptent chaque dictée.
    private static func times(in words: Int) -> [Int: Int] {
        var times: [Int: Int] = [:]
        var rest = words
        var index = 0
        while rest > 0 {
            if rest % 10 > 0 { times[index] = rest % 10 }
            rest /= 10
            index += 1
        }
        return times
    }
}
