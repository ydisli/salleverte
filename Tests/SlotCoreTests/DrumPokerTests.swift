import Testing
@testable import SlotCore

@Suite struct DrumPokerTests {
    /// Stops showing these cards (rank, suit), or nil if two share a drum or one isn't on the machine.
    func stops(_ cards: [(Int, Int)]) -> [Int]? {
        var s = [Int?](repeating: nil, count: 5)
        for (r, u) in cards {
            guard let d = DrumPoker.drums.firstIndex(where: { $0.contains(DrumCard(rank: r, suit: u)) }), s[d] == nil else { return nil }
            s[d] = DrumPoker.drums[d].firstIndex(of: DrumCard(rank: r, suit: u))
        }
        return s.contains { $0 == nil } ? nil : s.map { $0! }
    }

    @Test func fiftyCardsEachOnce() {
        #expect(DrumPoker.drums.count == 5 && DrumPoker.drums.allSatisfy { $0.count == 10 })
        let all = DrumPoker.drums.flatMap { $0 }
        #expect(Set(all).count == 50)
        #expect(all.allSatisfy { (1...13).contains($0.rank) && (0...3).contains($0.suit) })
        #expect(!all.contains(DrumCard(rank: 10, suit: 0)) && !all.contains(DrumCard(rank: 11, suit: 1)))
        for d in DrumPoker.drums { #expect(Set(d.map(\.rank)).count == 10, "a rank twice on one drum") }
    }

    @Test func everyKindOfHandCanCome() {
        #expect(stops([(1, 2), (13, 2), (12, 2), (11, 2), (10, 2)]) != nil && stops([(1, 3), (13, 3), (12, 3), (11, 3), (10, 3)]) != nil)
        for low in 2...9 { for suit in 0..<4 {
            let gone = suit == 0 ? 10 : suit == 1 ? 11 : 0
            if !(low...(low + 4)).contains(gone) { #expect(stops((low...(low + 4)).map { ($0, suit) }) != nil, "run from \(low), suit \(suit)") }
        } }
        var tally = [Int](repeating: 0, count: 10)
        for n in 0..<100_000 { tally[DrumPoker.evaluate(stops: digits(n), coins: 1)?.line ?? 9] += 1 }
        #expect(tally == [2, 27, 110, 330, 313, 322, 3830, 6450, 7539, 81077])
    }

    func digits(_ n: Int) -> [Int] { [n % 10, n / 10 % 10, n / 100 % 10, n / 1000 % 10, n / 10_000] }

    @Test func handClasses() {
        func l(_ c: [(Int, Int)]) -> Int? { DrumPoker.line(c.map { DrumCard(rank: $0.0, suit: $0.1) }) }
        #expect(l([(10, 2), (1, 2), (12, 2), (11, 2), (13, 2)]) == 0)
        #expect(l([(1, 0), (2, 0), (3, 0), (4, 0), (5, 0)]) == 1)
        #expect(l([(7, 0), (7, 1), (7, 2), (7, 3), (2, 0)]) == 2)
        #expect(l([(7, 0), (7, 1), (7, 2), (2, 3), (2, 0)]) == 3)
        #expect(l([(7, 1), (9, 1), (2, 1), (3, 1), (13, 1)]) == 4)
        #expect(l([(10, 2), (1, 1), (12, 2), (11, 2), (13, 2)]) == 5)
        #expect(l([(12, 0), (13, 1), (1, 2), (2, 3), (3, 0)]) == nil)      // no wrapping
        #expect(l([(7, 0), (7, 1), (7, 2), (3, 3), (2, 0)]) == 6)
        #expect(l([(7, 0), (7, 1), (3, 2), (3, 3), (2, 0)]) == 7)
        #expect(l([(13, 0), (13, 1), (3, 2), (4, 3), (2, 0)]) == 8 && l([(1, 0), (1, 1), (3, 2), (4, 3), (6, 0)]) == 8)
        #expect(l([(12, 0), (12, 1), (3, 2), (4, 3), (2, 0)]) == nil)
        let royal = stops([(1, 2), (13, 2), (12, 2), (11, 2), (10, 2)])!
        let e = DrumPoker.evaluate(stops: royal, coins: 5)
        #expect(e?.line == 0 && e?.name == "Royal flush" && e?.coins == 500)
        #expect(DrumPoker.paytable.map(\.perCoin) == DrumPoker.paytable.map(\.perCoin).sorted(by: >))
    }

    @Test func respinKeepsTheHeldDrums() {
        var g = SplitMix64(seed: 3)
        var seen = Set<Int>()
        for _ in 0..<500 {
            let s = DrumPoker.firstSpin(using: &g)
            let t = DrumPoker.respin(stops: s, held: [true, false, true, false, true], using: &g)
            #expect(t[0] == s[0] && t[2] == s[2] && t[4] == s[4] && t.allSatisfy { (0..<10).contains($0) })
            seen.insert(t[1])
        }
        #expect(seen.count == 10)
    }

    @Test func bestHoldSanity() {
        for suit in [2, 3] {
            let royal = stops([1, 13, 12, 11, 10].map { ($0, suit) })!
            let b = DrumPoker.bestHold(stops: royal, coins: 5)
            #expect(b.held == [true, true, true, true, true] && b.expected == 500)
        }
        // no hold beats what the exhaustive average over the other drums gives
        var g = SplitMix64(seed: 8)
        for _ in 0..<20 {
            let s = DrumPoker.firstSpin(using: &g)
            var top = 0.0
            for h in 0..<32 {
                let free = (0..<5).filter { h & (1 << $0) == 0 }
                var ways = 1; for _ in free { ways *= 10 }
                var won = 0
                for n in 0..<ways {
                    var t = s, x = n
                    for d in free { t[d] = x % 10; x /= 10 }
                    won += DrumPoker.evaluate(stops: t, coins: 2)?.coins ?? 0
                }
                top = max(top, Double(won) / Double(ways))
            }
            #expect(abs(DrumPoker.bestHold(stops: s, coins: 2).expected - top) < 1e-9)
        }
        // four of a kind is never broken up
        for n in 0..<100_000 where DrumPoker.evaluate(stops: digits(n), coins: 1)?.line == 2 {
            let s = digits(n), ranks = DrumPoker.hand(stops: s).map(\.rank), held = DrumPoker.bestHold(stops: s, coins: 1).held
            #expect((0..<5).allSatisfy { d in held[d] || ranks.filter { $0 == ranks[d] }.count == 1 })
        }
    }

    @Test func returnIsExactAndSimulationAgrees() {
        let exact = DrumPoker.returnToPlayer(coins: 1)
        #expect(abs(exact - 0.9654) < 0.0005, "return \(exact)")
        #expect((1...5).allSatisfy { DrumPoker.returnToPlayer(coins: $0) == exact })
        var g = SplitMix64(seed: 1890), won = 0, hits = 0
        let n = 4_000_000
        for _ in 0..<n {
            let s = DrumPoker.firstSpin(using: &g)
            let t = DrumPoker.respin(stops: s, held: DrumPoker.bestHold(stops: s, coins: 1).held, using: &g)
            if let p = DrumPoker.evaluate(stops: t, coins: 1) { won += p.coins; hits += 1 }
        }
        #expect(abs(Double(won) / Double(n) - exact) < 0.01, "simulated \(Double(won) / Double(n))")
        #expect(abs(Double(hits) / Double(n) - 0.432) < 0.005)
    }
}
