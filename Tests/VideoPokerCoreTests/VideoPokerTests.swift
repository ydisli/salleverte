import Testing
import Foundation
import BlackjackCore
@testable import VideoPokerCore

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

/// Parses "As Kh 10d 2c" (ranks A 2-10 J Q K, suits s h d c).
func cards(_ s: String) -> [Card] {
    s.split(separator: " ").map { t in
        let suit: Card.Suit = ["s": .spades, "h": .hearts, "d": .diamonds, "c": .clubs][t.last!]!
        let r = String(t.dropLast())
        let rank = ["A": 1, "J": 11, "Q": 12, "K": 13][r] ?? Int(r)!
        return Card(rank, suit)
    }
}

func eval(_ s: String) -> PokerHand { VideoPoker.evaluate(cards(s)) }

@Suite struct VideoPokerTests {
    @Test func handClasses() {
        #expect(eval("As Ks Qs Js 10s") == .royalFlush)
        #expect(eval("10h Ah Jh Kh Qh") == .royalFlush)            // order doesn't matter
        #expect(eval("9s Ks Qs Js 10s") == .straightFlush)
        #expect(eval("As 2s 3s 4s 5s") == .straightFlush)          // steel wheel, not a royal
        #expect(eval("7c 7d 7h 7s 2c") == .fourOfAKind)
        #expect(eval("Ac Ad Ah As Kc") == .fourOfAKind)
        #expect(eval("7c 7d 7h 2s 2c") == .fullHouse)
        #expect(eval("Kc Kd 3h 3s 3c") == .fullHouse)
        #expect(eval("2h 9h Jh 4h Kh") == .flush)
        #expect(eval("As 2d 3h 4c 5s") == .straight)               // wheel
        #expect(eval("10s Jd Qh Kc As") == .straight)              // broadway
        #expect(eval("6s 7d 8h 9c 10s") == .straight)
        #expect(eval("Qs Kd Ah 2c 3s") == .nothing)                // no wrap-around
        #expect(eval("Js Qd Kh Ac 2s") == .nothing)
        #expect(eval("9c 9d 9h 2s 4c") == .threeOfAKind)
        #expect(eval("9c 9d 4h 4s Ac") == .twoPair)
        #expect(eval("2c 2d 3h 3s 4c") == .twoPair)
        #expect(eval("Jc Jd 2h 5s 9c") == .jacksOrBetter)
        #expect(eval("Ac 3d Ah 5s 9c") == .jacksOrBetter)
        #expect(eval("Qc Qd 2h 5s 9c") == .jacksOrBetter)
        #expect(eval("Kc 3d Kh 5s 9c") == .jacksOrBetter)
        #expect(eval("10c 10d 2h 5s 9c") == .nothing)              // low pair
        #expect(eval("2c 2d 7h 5s 9c") == .nothing)
        #expect(eval("Ac Kd Qh Js 9c") == .nothing)
        #expect(eval("2c 4d 6h 8s 10c") == .nothing)
    }

    @Test func handCountsOverAllDeals() {
        // Every five-card hand once: the textbook frequencies.
        var deck: [Card] = []
        for s in Card.Suit.allCases { for r in 1...13 { deck.append(Card(r, s)) } }
        var tally = [PokerHand: Int]()
        var h = [Card](repeating: deck[0], count: 5)
        for a in 0..<48 { h[0] = deck[a]
        for b in (a + 1)..<49 { h[1] = deck[b]
        for c in (b + 1)..<50 { h[2] = deck[c]
        for d in (c + 1)..<51 { h[3] = deck[d]
        for e in (d + 1)..<52 { h[4] = deck[e]
            tally[VideoPoker.evaluate(h), default: 0] += 1
        }}}}}
        #expect(tally[.royalFlush] == 4)
        #expect(tally[.straightFlush] == 36)
        #expect(tally[.fourOfAKind] == 624)
        #expect(tally[.fullHouse] == 3744)
        #expect(tally[.flush] == 5108)
        #expect(tally[.straight] == 10200)
        #expect(tally[.threeOfAKind] == 54912)
        #expect(tally[.twoPair] == 123552)
        #expect(tally[.jacksOrBetter] == 4 * 84480)                 // 4 of the 13 pair ranks
        #expect(tally.values.reduce(0, +) == 2_598_960)
    }

    @Test func payTable() {
        #expect(VideoPoker.pays(.royalFlush, coins: 1) == 250)
        #expect(VideoPoker.pays(.royalFlush, coins: 4) == 1000)
        #expect(VideoPoker.pays(.royalFlush, coins: 5) == 4000)
        let perCoin: [PokerHand: Int] = [.straightFlush: 50, .fourOfAKind: 25, .fullHouse: 9, .flush: 6,
                                         .straight: 4, .threeOfAKind: 3, .twoPair: 2, .jacksOrBetter: 1, .nothing: 0]
        for (h, p) in perCoin { for c in 1...5 { #expect(VideoPoker.pays(h, coins: c) == p * c) } }
        #expect(VideoPoker.payTable.count == 9)
        #expect(VideoPoker.payTable.map(\.hand) == Array(PokerHand.allCases.dropLast()))
        #expect(VideoPoker.payTable[0].perCoin == [250, 500, 750, 1000, 4000])
        #expect(VideoPoker.payTable[3].perCoin == [9, 18, 27, 36, 45])
        #expect(VideoPoker.payTable.allSatisfy { $0.perCoin.count == 5 })
    }

    @Test func roundDrawRespectsHolds() {
        let deck = cards("As Ad 7h 2c Kd 9s 3h 4c 5d")
        var r = VideoPokerRound(coins: 3, stacked: deck)
        #expect(r.hand == cards("As Ad 7h 2c Kd"))
        #expect(r.result == .jacksOrBetter && !r.drawn)
        r.held = [true, true, false, true, false]
        r.draw()
        #expect(r.drawn)
        #expect(r.hand == cards("As Ad 9s 2c 3h"))                  // replacements in deck order, left to right
        #expect(r.result == .jacksOrBetter)
        #expect(r.payout == 3)
        r.held = [false, false, false, false, false]
        r.draw()                                                     // only once
        #expect(r.hand == cards("As Ad 9s 2c 3h"))

        var r2 = VideoPokerRound(coins: 5, stacked: cards("2s 7d 9h Jc 4d Ks Qs Js 10s As"))
        r2.draw()                                                    // hold nothing
        #expect(r2.result == .royalFlush && r2.payout == 4000)

        var r3 = VideoPokerRound(coins: 1, stacked: cards("2s 7d 9h Jc 4d 3s"))
        r3.held = [true, true, true, true, false]
        r3.draw()
        #expect(r3.result == .nothing && r3.payout == 0)
    }

    @Test func randomRoundsDealFromOneDeck() {
        var rng = SplitMix64(seed: 99)
        for _ in 0..<200 {
            var r = VideoPokerRound(coins: 5, using: &rng)
            let first = r.hand
            r.held = [true, false, true, false, false]
            r.draw()
            #expect(Set(first + r.hand).count == 8)                  // 5 dealt + 3 fresh replacements
            #expect(r.hand[0] == first[0] && r.hand[2] == first[2])
        }
    }

    @Test func bestHoldSanity() {
        #expect(VideoPoker.bestHold(cards("As Ks Qs Js 10s"), coins: 5) == [true, true, true, true, true])
        // Four to a royal beats a high pair (pair of jacks).
        #expect(VideoPoker.bestHold(cards("As Ks Qs Js Jd"), coins: 5) == [true, true, true, true, false])
        // Four to a royal beats a low pair (tens).
        #expect(VideoPoker.bestHold(cards("Kh Qh 10c Jh 10h"), coins: 5) == [true, true, false, true, true])
        // Pat full house, flush and straight are held.
        #expect(VideoPoker.bestHold(cards("Kc Kd 3h 3s 3c"), coins: 5) == [true, true, true, true, true])
        #expect(VideoPoker.bestHold(cards("2h 9h Jh 4h 8h"), coins: 5) == [true, true, true, true, true])
        #expect(VideoPoker.bestHold(cards("6s 7d 8h 9c 10s"), coins: 1) == [true, true, true, true, true])
        // Three of a kind: hold the trips, draw two.
        #expect(VideoPoker.bestHold(cards("9c 2d 9h 9s 4c"), coins: 5) == [true, false, true, true, false])
        // A low pair over nothing.
        #expect(VideoPoker.bestHold(cards("3c 3d 8h 9s 2d"), coins: 5) == [true, true, false, false, false])
        // Two pair: hold both pairs.
        #expect(VideoPoker.bestHold(cards("9c 9d 4h 4s Ac"), coins: 5) == [true, true, true, true, false])
        // Four of a kind: the four are held (the kicker doesn't matter).
        let quads = VideoPoker.bestHold(cards("7c 7d 2s 7h 7s"), coins: 5)
        #expect(quads[0] && quads[1] && quads[3] && quads[4])
    }

    @Test func holdValuesExact() {
        // Holding a pat royal at 5 coins returns exactly 4000; holding a pat flush returns 30.
        let v = VideoPoker.holdValues(cards("As Ks Qs Js 10s"), coins: 5)
        #expect(v[31] == 4000)
        #expect(VideoPoker.holdValues(cards("2h 9h Jh 4h 8h"), coins: 5)[31] == 30)
        // Holding a pair of jacks and drawing three: the well-known 1.5365 per coin.
        let jj = VideoPoker.holdValues(cards("Jc Jd 2h 5s 9c"), coins: 1)[0b00011]
        #expect(abs(jj - 1.5365) < 0.0001, "\(jj)")
    }

    @Test func bestHoldIsFast() {
        let hands = ["2c 7d 9h Jc 4s", "As Ks Qs Js Jd", "3c 3d 8h 9s 2d", "Ah 5c 9d Ks 2h"].map(cards)
        var worst = Duration.zero
        for h in hands {
            var fastest = Duration.seconds(100)
            for _ in 0..<3 {
                let t0 = ContinuousClock.now
                _ = VideoPoker.bestHold(h, coins: 5)
                fastest = min(fastest, ContinuousClock.now - t0)
            }
            worst = max(worst, fastest)
        }
        #if DEBUG
        let limit = Duration.seconds(5)
        #else
        let limit = Duration.milliseconds(150)
        #endif
        #expect(worst < limit, "bestHold took \(worst)")
    }
}
