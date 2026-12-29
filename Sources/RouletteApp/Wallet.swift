import Foundation
import Observation

/// The player's virtual credits, shared by every table. Saved between sessions. Demo / snapshot runs
/// (ROULETTE_DEMO) use a throwaway balance so they never touch the saved one.
@MainActor @Observable
final class Wallet {
    static let starting = 10_000
    private static let persistent = ProcessInfo.processInfo.environment["ROULETTE_DEMO"] == nil

    var balance: Int {
        didSet { if Self.persistent { UserDefaults.standard.set(balance, forKey: "credits") } }
    }

    /// The app may be closed while chips are on a table: what is kept is what the player owned before the open round.
    func keep(_ credits: Int) { if Self.persistent { UserDefaults.standard.set(credits, forKey: "credits") } }

    /// Every round played, by the game's id.
    private(set) var ledger: [String: LedgerLine] = [:]

    func record(_ game: String, staked: Int, returned: Int) {
        ledger[game, default: LedgerLine()].rounds += 1
        add(game, staked: staked, returned: returned)
    }
    /// A spin or a draw that belongs to a round already counted.
    func add(_ game: String, staked: Int = 0, returned: Int) {
        ledger[game, default: LedgerLine()].staked += staked
        ledger[game]!.returned += returned
        ledger[game]!.best = max(ledger[game]!.best, returned)
        save()
    }
    func clearLedger() { ledger = [:]; save() }
    private func save() { if Self.persistent, let d = try? JSONEncoder().encode(ledger) { UserDefaults.standard.set(d, forKey: "ledger") } }

    init() {
        if Self.persistent, let d = UserDefaults.standard.data(forKey: "ledger"), let l = try? JSONDecoder().decode([String: LedgerLine].self, from: d) { ledger = l }
        if Self.persistent, UserDefaults.standard.object(forKey: "credits") != nil {
            balance = UserDefaults.standard.integer(forKey: "credits")
        } else {
            balance = Self.starting
        }
    }
}
