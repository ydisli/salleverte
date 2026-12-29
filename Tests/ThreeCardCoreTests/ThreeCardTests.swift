import Testing
import BlackjackCore
@testable import ThreeCardCore

/// Small seeded generator so the tests are reproducible.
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

/// Parses "As Kh 10d" (ranks A 2-10 J Q K, suits s h d c).
func cards(_ s: String) -> [Card] {
    s.split(separator: " ").map { t in
        let suit: Card.Suit = ["s": .spades, "h": .hearts, "d": .diamonds, "c": .clubs][t.last!]!
        let r = String(t.dropLast())
        let rank = ["A": 1, "J": 11, "Q": 12, "K": 13][r] ?? Int(r)!
        return Card(rank, suit)
    }
}

func hand(_ s: String) -> ThreeCardHand { ThreeCardHand(cards(s)) }

func round(_ player: String, _ dealer: String, ante: Int = 10, pairPlus: Int = 0) -> ThreeCardRound {
    ThreeCardRound(ante: ante, pairPlus: pairPlus, stacked: cards(player + " " + dealer))
}

func returned(_ o: [ThreeCardRound.Outcome], _ b: ThreeCardBet) -> Int? { o.first { $0.bet == b }?.returned }

@Suite struct ThreeCardTests {
    @Test func ranks() {
        #expect(hand("5h 6h 7h").rank == .straightFlush)
        #expect(hand("Ah 2h 3h").rank == .straightFlush)
        #expect(hand("Qs Ks As").rank == .straightFlush)
        #expect(hand("9c 9d 9h").rank == .threeOfAKind)
        #expect(hand("5h 6c 7h").rank == .straight)
        #expect(hand("3d Ah 2c").rank == .straight)
        #expect(hand("Kd Ah Qc").rank == .straight)
        #expect(hand("Kd Ah 2c").rank == .highCard)              // no wrap-around
        #expect(hand("2h 9h Jh").rank == .flush)
        #expect(hand("Jc Jd 2h").rank == .pair)
        #expect(hand("2c 2d Ah").rank == .pair)
        #expect(hand("Ac Kd 9h").rank == .highCard)
    }

    @Test func rankOrder() {
        let ordered = ["Ac Kd Jh", "2c 2d 4h", "2h 4h 5h", "Ah 2c 3d", "2c 2d 2h", "Ah 2h 3h"].map(hand)
        #expect(ordered.map(\.rank) == [.highCard, .pair, .flush, .straight, .threeOfAKind, .straightFlush])
        for i in 0..<ordered.count - 1 { #expect(ordered[i] < ordered[i + 1]) }
        #expect(hand("2c 3d 4h") > hand("As Ks Js"))               // a straight beats a flush
        #expect(ThreeCardRank.straight > ThreeCardRank.flush)
    }

    @Test func tieBreaks() {
        // Straights: A-2-3 lowest, A-K-Q highest.
        #expect(hand("Ah 2c 3d") < hand("2h 3c 4d"))
        #expect(hand("Jh Qc Kd") < hand("Qh Kc Ad"))
        #expect(hand("Ah 2c 3d") == hand("As 2d 3h"))
        #expect(hand("Ah 2h 3h") < hand("2c 3c 4c"))               // also for straight flushes
        // Trips: ace high.
        #expect(hand("Kc Kd Kh") < hand("Ac Ad Ah"))
        #expect(hand("2c 2d 2h") < hand("3c 3d 3h"))
        // Pairs: the pair, then the kicker.
        #expect(hand("Kc Kd 2h") < hand("Ac Ad 2h"))
        #expect(hand("9c 9d 4h") < hand("9h 9s 5c"))
        #expect(hand("9c 9d Ah") > hand("9h 9s Kc"))
        #expect(hand("9c 9d 4h") == hand("9h 9s 4c"))
        // Flushes and high cards: highest card, then the next, then the last.
        #expect(hand("Ah 5h 3h") > hand("Kd Qd 10d"))
        #expect(hand("Ah 5h 3h") < hand("Ad 6d 2d"))
        #expect(hand("Ah 6h 3h") > hand("Ad 6d 2d"))
        #expect(hand("Ac 9d 4h") > hand("Kc Qd 10h"))
        #expect(hand("Ac 9d 4h") < hand("Ac 9d 5h"))
        #expect(hand("Qc 9d 4h") == hand("Qd 9h 4s"))
    }

    @Test func dealerQualifies() {
        #expect(round("2c 3d 5h", "Qc 4d 2h").dealerQualifies)
        #expect(round("2c 3d 5h", "Ac 4d 2h").dealerQualifies)
        #expect(round("2c 3d 5h", "Kc 4d 2h").dealerQualifies)
        #expect(!round("2c 3d 5h", "Jc 10d 8h").dealerQualifies)
        #expect(round("2c 3d 5h", "2s 2d 4c").dealerQualifies)      // any pair
        #expect(round("2c 3d 5h", "4s 6s 8s").dealerQualifies)      // any flush
    }

    @Test func foldLosesAnteOnly() {
        var r = round("2c 7d 9h", "Jc 10d 8h", pairPlus: 5)
        r.fold()
        #expect(r.folded && r.play == 0)
        #expect(r.settle() == [
            .init(bet: .ante, stake: 10, returned: 0),
            .init(bet: .pairPlus, stake: 5, returned: 0),
        ])
        // Pair plus is still paid on a folded pair, and a folded straight gets no ante bonus.
        var p = round("4c 4d 9h", "Ac Ad Kh", pairPlus: 5)
        p.fold()
        #expect(returned(p.settle(), .pairPlus) == 10)
        var s = round("4c 5d 6h", "Ac Ad Kh", pairPlus: 0)
        s.fold()
        #expect(s.settle() == [.init(bet: .ante, stake: 10, returned: 0)])
    }

    @Test func dealerDoesNotQualify() {
        var r = round("2c 7d 9h", "Jc 10d 8h")
        r.playHand()
        #expect(r.play == 10)
        #expect(r.settle() == [.init(bet: .ante, stake: 10, returned: 20), .init(bet: .play, stake: 10, returned: 10)])
    }

    @Test func dealerQualifiesBranches() {
        var win = round("Kc Kd 2h", "Qc 4d 2s")
        win.playHand()
        #expect(win.settle() == [.init(bet: .ante, stake: 10, returned: 20), .init(bet: .play, stake: 10, returned: 20)])

        var lose = round("Kc Jd 2h", "Ac 4d 2s")
        lose.playHand()
        #expect(lose.settle() == [.init(bet: .ante, stake: 10, returned: 0), .init(bet: .play, stake: 10, returned: 0)])

        var tie = round("Kc Qd 2h", "Kh Qs 2d")
        tie.playHand()
        #expect(tie.settle() == [.init(bet: .ante, stake: 10, returned: 10), .init(bet: .play, stake: 10, returned: 10)])
    }

    @Test func anteBonus() {
        // Straight beats a qualifying dealer: ante 1:1 + bonus 1:1.
        var s = round("4c 5d 6h", "Qc 4d 2s")
        s.playHand()
        #expect(s.anteBonus == 10)
        #expect(returned(s.settle(), .ante) == 30 && returned(s.settle(), .play) == 20)
        // Straight loses to a higher straight: ante and play lost, the bonus is still paid.
        var sl = round("4c 5d 6h", "8c 9d 10s")
        sl.playHand()
        #expect(returned(sl.settle(), .ante) == 10 && returned(sl.settle(), .play) == 0)
        // Trips vs non-qualifying dealer: ante 1:1 + 4:1, play pushes.
        var t = round("9c 9d 9h", "Jc 10d 8s")
        t.playHand()
        #expect(returned(t.settle(), .ante) == 20 + 40 && returned(t.settle(), .play) == 10)
        // Straight flush ties the dealer's: both push, bonus 5:1.
        var sf = round("4c 5c 6c", "4d 5d 6d")
        sf.playHand()
        #expect(returned(sf.settle(), .ante) == 10 + 50 && returned(sf.settle(), .play) == 10)
        // Flush and pair get no bonus.
        var f = round("2c 9c Jc", "Jd 10d 8s")
        f.playHand()
        #expect(f.anteBonus == 0)
    }

    @Test func pairPlusPays() {
        func pp(_ h: String) -> Int? {
            returned(ThreeCardRound(ante: 0, pairPlus: 10, stacked: cards(h + " 2s 3s 5d")).settle(), .pairPlus)
        }
        #expect(pp("Ac Kd 9h") == 0)
        #expect(pp("4c 4d 9h") == 20)
        #expect(pp("2h 9h Jh") == 50)
        #expect(pp("4c 5d 6h") == 70)
        #expect(pp("9c 9d 9h") == 310)
        #expect(pp("4c 5c 6c") == 410)
    }

    @Test func randomRoundsDealFromOneDeck() {
        var rng = SplitMix64(seed: 5)
        for _ in 0..<100 {
            let r = ThreeCardRound(ante: 5, pairPlus: 5, using: &rng)
            #expect(Set(r.player.cards + r.dealer.cards).count == 6)
        }
    }

    /// Exact pair plus return over all C(52,3) = 22100 player hands.
    @Test func exactPairPlusReturn() {
        var deck: [Card] = []
        for s in Card.Suit.allCases { for r in 1...13 { deck.append(Card(r, s)) } }
        var count = [ThreeCardRank: Int]()
        var returnedTotal = 0, hands = 0
        for a in 0..<50 { for b in (a + 1)..<51 { for c in (b + 1)..<52 {
            let h = ThreeCardHand([deck[a], deck[b], deck[c]])
            count[h.rank, default: 0] += 1
            returnedTotal += (ThreeCardRound.pairPlusPays[h.rank].map { $0 + 1 } ?? 0)
            hands += 1
        }}}
        #expect(hands == 22100)
        #expect(count == [.straightFlush: 48, .threeOfAKind: 52, .straight: 720, .flush: 1096, .pair: 3744, .highCard: 16440])
        #expect(returnedTotal == 22100 - 512)                        // house edge 512 / 22100
        let rtp = Double(returnedTotal) / Double(hands)
        #expect(abs(rtp - 0.9768) < 0.0001, "\(rtp)")
    }
}
