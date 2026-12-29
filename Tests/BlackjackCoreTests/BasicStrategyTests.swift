import Testing
@testable import BlackjackCore

/// Works out every decision from the odds of the next card (an endless shoe is close enough to six decks) and
/// checks that the advice is never more than a hair worse than the best alternative.
@Suite struct BasicStrategyTests {
    static let p: [Int: Double] = Dictionary(uniqueKeysWithValues: (1...10).map { ($0, $0 == 10 ? 4.0 / 13 : 1.0 / 13) })

    /// Totals as (hard count, holds an ace).
    static func total(_ hard: Int, _ ace: Bool) -> Int { ace && hard + 10 <= 21 ? hard + 10 : hard }

    /// Chance of each dealer result (0 = bust), given no blackjack under an ace or ten.
    static func dealer(_ up: Int) -> [Int: Double] {
        func run(_ h: Int, _ a: Bool) -> [Int: Double] {
            let t = total(h, a)
            if t > 21 { return [0: 1] }
            if t >= 17 { return [t: 1] }
            var out: [Int: Double] = [:]
            for (c, q) in p { for (k, v) in run(h + c, a || c == 1) { out[k, default: 0] += q * v } }
            return out
        }
        var out: [Int: Double] = [:], mass = 0.0
        for (c, q) in p where !(up == 1 && c == 10) && !(up == 10 && c == 1) {
            mass += q
            for (k, v) in run(up + c, up == 1 || c == 1) { out[k, default: 0] += q * v }
        }
        return out.mapValues { $0 / mass }
    }

    final class Table {
        let d: [Int: Double]
        var memo: [Int: Double] = [:]
        init(up: Int) { d = dealer(up) }
        func stand(_ t: Int) -> Double {
            t > 21 ? -1 : d.reduce(0) { $0 + $1.value * ($1.key < t ? 1 : $1.key == t ? 0 : -1) }
        }
        func hit(_ h: Int, _ a: Bool) -> Double {
            BasicStrategyTests.p.reduce(0) { $0 + $1.value * play(h + $1.key, a || $1.key == 1) }
        }
        func play(_ h: Int, _ a: Bool) -> Double {
            if h > 21 { return -1 }
            let k = h * 2 + (a ? 1 : 0)
            if let m = memo[k] { return m }
            let v = max(stand(total(h, a)), hit(h, a))
            memo[k] = v
            return v
        }
        func double(_ h: Int, _ a: Bool) -> Double {
            2 * BasicStrategyTests.p.reduce(0) { $0 + $1.value * ($1.key + h > 21 ? -1 : stand(total(h + $1.key, a || $1.key == 1))) }
        }
        func split(_ v: Int) -> Double {
            2 * BasicStrategyTests.p.reduce(0) { s, e in
                let h = v + e.key, a = v == 1 || e.key == 1
                return s + e.value * (v == 1 ? stand(total(h, a)) : max(play(h, a), double(h, a)))
            }
        }
        func value(_ x: Action, _ h: Int, _ a: Bool, _ first: Int) -> Double {
            switch x { case .stand: stand(total(h, a)); case .hit: hit(h, a); case .double: double(h, a); default: split(first) }
        }
    }

    @Test func adviceIsTheBestPlay() {
        for up in 1...10 {
            let t = Table(up: up)
            for a in 1...10 { for b in a...10 where !(a == 1 && b == 10) {
                let hand = Hand(bet: 1, cards: [Card(a, .spades), Card(b, .hearts)])
                for legal: Set<Action> in [[.hit, .stand], [.hit, .stand, .double], a == b ? [.hit, .stand, .double, .split] : [.hit, .stand, .double]] {
                    let mine = BasicStrategy.advice(hand: hand, dealerUp: Card(up, .clubs), legal: legal)
                    #expect(legal.contains(mine))
                    let hard = a + b, ace = a == 1
                    let best = legal.map { t.value($0, hard, ace, a) }.max()!
                    #expect(best - t.value(mine, hard, ace, a) < 0.012, "\(a),\(b) against \(up): \(mine)")
                }
            } }
        }
    }

    @Test func insuranceIsDeclined() {
        #expect(BasicStrategy.advice(hand: Hand(bet: 2, cards: [Card(10, .spades), Card(9, .hearts)]), dealerUp: Card(1, .clubs),
                                     legal: [.takeInsurance, .declineInsurance]) == .declineInsurance)
    }
}
