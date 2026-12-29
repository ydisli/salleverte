import Testing
import BlackjackCore
@testable import BaccaratCore

/// Small seeded generator so the simulation is reproducible.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// A card with this baccarat value (0 → a king).
func v(_ value: Int, _ s: Card.Suit = .spades) -> Card { Card(value == 0 ? 13 : value, s) }

/// Deals P1, B1, P2, B2, then the extra cards in order, from a stacked shoe.
func coup(p: (Int, Int), b: (Int, Int), then extra: [Int] = [5, 5]) -> Coup {
    var shoe = BaccaratShoe(stacked: [v(p.0), v(b.0), v(p.1), v(b.1)] + extra.map { v($0, .hearts) })
    return Baccarat.deal(from: &shoe)
}

@Suite struct BaccaratTests {
    @Test func valuesAndTotals() {
        #expect(Baccarat.value(Card(1, .spades)) == 1)
        for r in 2...9 { #expect(Baccarat.value(Card(r, .hearts)) == r) }
        for r in 10...13 { #expect(Baccarat.value(Card(r, .clubs)) == 0) }
        #expect(Baccarat.total([Card(7, .spades), Card(8, .hearts)]) == 5)
        #expect(Baccarat.total([Card(13, .spades), Card(12, .hearts)]) == 0)
        #expect(Baccarat.total([Card(9, .spades), Card(9, .hearts), Card(9, .clubs)]) == 7)
        #expect(Baccarat.total([Card(1, .spades), Card(10, .hearts)]) == 1)
    }

    @Test func naturalsStopEverything() {
        let c1 = coup(p: (4, 4), b: (3, 4))                     // player natural 8, banker 7
        #expect(c1.isNatural && c1.player.count == 2 && c1.banker.count == 2)
        #expect(c1.winner == .player)
        let c2 = coup(p: (0, 0), b: (9, 0))                     // banker natural 9 vs player 0
        #expect(c2.isNatural && c2.player.count == 2 && c2.banker.count == 2)
        #expect(c2.winner == .banker)
        let c3 = coup(p: (5, 4), b: (6, 3))                     // 9 v 9
        #expect(c3.isNatural && c3.winner == .tie)
        let c4 = coup(p: (8, 0), b: (0, 0))                     // natural 8 stops banker drawing on 0
        #expect(c4.banker.count == 2 && c4.winner == .player)
        #expect(!coup(p: (3, 4), b: (3, 3)).isNatural)
    }

    @Test func playerDrawsOnZeroToFive() {
        for t in 0...7 {
            let c = coup(p: (t, 0), b: (7, 0))                  // banker 7 never draws
            #expect(c.player.count == (t <= 5 ? 3 : 2), "player \(t)")
            #expect(c.banker.count == 2)
        }
    }

    @Test func bankerWhenPlayerStands() {
        for pt in 6...7 {
            for bt in 0...7 {
                let c = coup(p: (pt, 0), b: (bt, 0))
                #expect(c.player.count == 2)
                #expect(c.banker.count == (bt <= 5 ? 3 : 2), "player stands \(pt), banker \(bt)")
            }
        }
    }

    /// Every cell of the banker's third-card table: rows banker total 0-7, columns player's third card 0-9.
    @Test func bankerThirdCardTable() {
        let table: [[Bool]] = [
            //  0     1     2     3     4     5     6     7     8     9
            [true, true, true, true, true, true, true, true, true, true],         // 0
            [true, true, true, true, true, true, true, true, true, true],         // 1
            [true, true, true, true, true, true, true, true, true, true],         // 2
            [true, true, true, true, true, true, true, true, false, true],        // 3
            [false, false, true, true, true, true, true, true, false, false],     // 4
            [false, false, false, false, true, true, true, true, false, false],   // 5
            [false, false, false, false, false, false, true, true, false, false], // 6
            [false, false, false, false, false, false, false, false, false, false], // 7
        ]
        for bt in 0...7 {
            for p3 in 0...9 {
                let c = coup(p: (0, 0), b: (bt, 0), then: [p3, 2])
                #expect(c.player.count == 3 && Baccarat.value(c.player[2]) == p3)
                #expect(c.banker.count == (table[bt][p3] ? 3 : 2), "banker \(bt), player third \(p3)")
                #expect(Baccarat.bankerDraws(bankerTotal: bt, playerThird: v(p3)) == table[bt][p3])
            }
        }
    }

    @Test func stackedShoeProducesExpectedCoup() {
        // P: 2♠ 3♠ (5) draws 4♦ → 9.  B: K♥ 6♥ (6) with player third 4 → stands. Player wins 9-6.
        let order = [Card(2, .spades), Card(13, .hearts), Card(3, .spades), Card(6, .hearts), Card(4, .diamonds), Card(9, .clubs)]
        var shoe = BaccaratShoe(stacked: order)
        let c = Baccarat.deal(from: &shoe)
        #expect(c.player == [Card(2, .spades), Card(3, .spades), Card(4, .diamonds)])
        #expect(c.banker == [Card(13, .hearts), Card(6, .hearts)])
        #expect(c.playerTotal == 9 && c.bankerTotal == 6 && c.winner == .player && !c.isNatural)
        #expect(c.order.map(\.isPlayer) == [true, false, true, false, true])
        #expect(c.order.map(\.card) == Array(order.prefix(5)))
        #expect(shoe.remaining == 1 && !shoe.needsShuffle)

        // Both third cards: P 10 A (1) draws 7 → 8; B 2 Q (2) draws 5 → 7. Order ends P3, B3.
        let c2 = coup(p: (0, 1), b: (2, 0), then: [7, 5])
        #expect(c2.order.map(\.isPlayer) == [true, false, true, false, true, false])
        #expect(c2.playerTotal == 8 && c2.bankerTotal == 7 && c2.winner == .player)
    }

    @Test func shoeCutCard() {
        var rng = SplitMix64(seed: 7)
        var shoe = BaccaratShoe(using: &rng)
        #expect(shoe.cards.count == 416)
        #expect((12...16).contains(shoe.cards.count - shoe.cutCard))
        var counts: [Card: Int] = [:]
        for c in shoe.cards { counts[c, default: 0] += 1 }
        #expect(counts.count == 52 && counts.values.allSatisfy { $0 == 8 })
        while !shoe.needsShuffle { _ = shoe.draw() }
        #expect(shoe.position == shoe.cutCard)
    }

    @Test func settlement() {
        let playerWin = coup(p: (4, 5), b: (3, 4))              // 9 v 7
        let bankerWin = coup(p: (3, 3), b: (4, 4))              // 6 v 8
        let tie = coup(p: (3, 3), b: (2, 4))                    // 6 v 6
        #expect(playerWin.winner == .player && bankerWin.winner == .banker && tie.winner == .tie)

        func r(_ bet: BaccaratBet, _ stake: Int, _ c: Coup) -> Int {
            Baccarat.settle([bet: stake], c).first!.returned
        }
        #expect(r(.player, 10, playerWin) == 20)
        #expect(r(.player, 10, bankerWin) == 0)
        #expect(r(.player, 10, tie) == 10)                      // push
        #expect(r(.banker, 10, bankerWin) == 19)                // 9.5 rounded down
        #expect(r(.banker, 100, bankerWin) == 195)
        #expect(r(.banker, 1, bankerWin) == 1)                  // 0.95 rounds down to nothing
        #expect(r(.banker, 20, bankerWin) == 39)
        #expect(r(.banker, 10, playerWin) == 0)
        #expect(r(.banker, 10, tie) == 10)                      // push
        #expect(r(.tie, 10, tie) == 90)
        #expect(r(.tie, 10, playerWin) == 0)

        let pairs = coup(p: (3, 3), b: (0, 0))                  // player 3♠3♠, banker K♠K♠
        #expect(r(.playerPair, 10, pairs) == 120 && r(.bankerPair, 10, pairs) == 120)
        #expect(r(.playerPair, 10, playerWin) == 0 && r(.bankerPair, 10, playerWin) == 0)
        // 10 and K are both worth 0 but are not a pair.
        var shoe = BaccaratShoe(stacked: [Card(10, .spades), Card(2, .hearts), Card(13, .spades), Card(2, .clubs), Card(5, .clubs), Card(5, .hearts)])
        let notPair = Baccarat.deal(from: &shoe)
        #expect(!notPair.isPlayerPair && notPair.isBankerPair)

        let s = Baccarat.settle([.tie: 5, .banker: 10, .player: 0, .playerPair: 2], tie)
        #expect(s == [
            Baccarat.Settlement(bet: .banker, stake: 10, returned: 10),
            Baccarat.Settlement(bet: .tie, stake: 5, returned: 45),
            Baccarat.Settlement(bet: .playerPair, stake: 2, returned: 24),
        ])
    }

    /// Exact edges for an infinite deck (each card value 0 with probability 4/13, 1-9 with 1/13 each),
    /// by enumerating the six cards that might be dealt.
    @Test func infiniteDeckHouseEdges() {
        var w = [Double](repeating: 0, count: 3)                // P, B, T probabilities
        var pp = Double(0)
        func weight(_ x: Int) -> Double { x == 0 ? 4.0 / 13 : 1.0 / 13 }
        for a in 0..<10 { for b in 0..<10 { for c in 0..<10 { for d in 0..<10 {
            let pt = (a + c) % 10, bt = (b + d) % 10
            let w4 = weight(a) * weight(b) * weight(c) * weight(d)
            for e in 0..<10 { for f in 0..<10 {
                var p = pt, bk = bt
                var used5 = false, used6 = false
                if pt < 8 && bt < 8 {
                    var third: Card? = nil
                    if pt <= 5 { p = (pt + e) % 10; third = v(e); used5 = true }
                    if Baccarat.bankerDraws(bankerTotal: bt, playerThird: third) {
                        bk = (bt + (used5 ? f : e)) % 10
                        if used5 { used6 = true } else { used5 = true }
                    }
                }
                // Only count each distinct prefix once: skip unused trailing cards beyond the first value.
                if !used5 && e != 0 { continue }
                if !used6 && f != 0 { continue }
                let pw = w4 * (used5 ? weight(e) : 1) * (used6 ? weight(f) : 1)
                w[p > bk ? 0 : bk > p ? 1 : 2] += pw
                pp += pw
            }}
        }}}}
        #expect(abs(pp - 1) < 1e-9)
        let playerEdge = w[1] - w[0]
        let bankerEdge = w[0] - 0.95 * w[1]
        #expect(abs(bankerEdge - 0.0106) < 0.0005, "banker \(bankerEdge)")
        #expect(abs(playerEdge - 0.0124) < 0.0005, "player \(playerEdge)")
        #expect(abs(w[2] - 0.0952) < 0.002, "tie \(w[2])")
    }

    @Test func simulatedHouseEdges() {
        var rng = SplitMix64(seed: 2026)
        var shoe = BaccaratShoe(using: &rng)
        let n = 200_000
        var playerNet = 0, bankerNet = 0
        for _ in 0..<n {
            if shoe.needsShuffle { shoe = BaccaratShoe(using: &rng) }
            let c = Baccarat.deal(from: &shoe)
            for s in Baccarat.settle([.player: 100, .banker: 100], c) {
                if s.bet == .player { playerNet += s.returned - s.stake } else { bankerNet += s.returned - s.stake }
            }
        }
        let bankerEdge = -Double(bankerNet) / Double(n * 100)
        let playerEdge = -Double(playerNet) / Double(n * 100)
        #expect(abs(bankerEdge - 0.0106) < 0.006, "banker \(bankerEdge)")
        #expect(abs(playerEdge - 0.0124) < 0.006, "player \(playerEdge)")
    }
}
