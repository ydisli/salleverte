import Testing
import BlackjackCore
@testable import VideoPokerCore

/// `cards`, with "Jo" for the joker.
private func vp(_ s: String) -> [VPCard] { s.split(separator: " ").map { $0 == "Jo" ? .joker : .card(cards(String($0))[0]) } }

@Suite struct JokerPokerTests {
    let game = VideoPokerGame.jokerPoker
    func name(_ s: String) -> String { let l = game.evaluate(vp(s)); return l < game.lines.count ? game.lines[l] : "nothing" }

    @Test func hands() {
        #expect(name("As Ks Qs Js 10s") == "Natural royal")
        #expect(name("9s 9h 9d 9c Jo") == "Five of a kind")
        #expect(name("As Ks Jo Js 10s") == "Wild royal")
        #expect(name("Jo 5h 6h 7h 8h") == "Straight flush")
        #expect(name("Jo Ah 2h 3h 5h") == "Straight flush")
        #expect(name("5h 6h 7h 8h 9h") == "Straight flush")
        #expect(name("Jo 9h 9d 9c Kh") == "Four of a kind")
        #expect(name("9s 9h 9d 9c Kh") == "Four of a kind")
        #expect(name("Jo 9h 9d Kc Kh") == "Full house")
        #expect(name("Jo 2h 9h Jh Kh") == "Flush")
        #expect(name("Jo 9h 10d Jc Kh") == "Straight")
        #expect(name("Jo Ah 10d Jc Kh") == "Straight")
        #expect(name("Jo Ah 2d 3c 4h") == "Straight")
        #expect(name("Jo 9h 9d Jc Kh") == "Three of a kind")
        #expect(name("9s 9h 4d 4c Kh") == "Two pair")
        #expect(name("Jo 2h 7d Jc Kh") == "Kings or better" && name("Jo 2h 7d Jc Ah") == "Kings or better")
        #expect(name("Ks Kh 7d Jc 2h") == "Kings or better")
        #expect(name("Jo 2h 7d Jc Qh") == "nothing" && name("Qs Qh 7d Jc 2h") == "nothing")
        #expect(name("Jo Ah 2d Qc Kh") == "Kings or better")              // no wrap-around
    }

    @Test func table() {
        #expect(game.pays(line: 0, coins: 5) == 4000 && game.pays(line: 0, coins: 4) == 1000)
        #expect(game.lines.count == game.perCoin.count && game.pays(line: game.lines.count, coins: 5) == 0)
        #expect(game.deck.count == 53 && Set(game.deck).count == 53)
        #expect(VideoPokerGame.allCases.filter { $0 != .jokerPoker }.allSatisfy { $0.deck.count == 52 && !$0.deck.contains(.joker) })
    }

    /// The direct classification of a joker hand is the best the joker can do as any card.
    @Test func jokerPlaysAsTheBestCard() {
        var rng = SplitMix64(seed: 53)
        for _ in 0..<3000 {
            let four = Array(game.deck.dropLast().shuffled(using: &rng).prefix(4))
            let l = game.evaluate(four + [.joker])
            // a natural royal made with the joker is the wild royal; five of a kind has no natural form
            let best = game.deck.dropLast().map { c in
                let h = four + [c]
                if Set(h.map(\.rankIndex)).count == 1 { return 1 }
                let n = game.evaluate(h)
                return n == 0 ? 2 : n
            }.min()!
            #expect(l == best, "\(four)")
            if l != best { break }
            let s = game.standIn(four + [.joker])
            #expect(Array(s.prefix(4)) == four.compactMap(\.card))
        }
        #expect(game.standIn(vp("Jo Ks Qs Js 10s")) == cards("As Ks Qs Js 10s"))
        #expect(game.standIn(vp("9s 9h 9d 9c Jo")).allSatisfy { $0.rank == 9 })
    }

    @Test func holds() {
        #expect(VideoPoker.bestHold(vp("As Ks Qs Js 10s"), coins: 5, game: game) == [true, true, true, true, true])
        #expect(VideoPoker.bestHold(vp("As Ks Jo Js 10s"), coins: 5, game: game) == [true, true, true, true, true])
        #expect(VideoPoker.bestHold(vp("9s 9h 9d 9c Jo"), coins: 5, game: game) == [true, true, true, true, true])
        // the joker is never thrown away
        var rng = SplitMix64(seed: 11)
        for _ in 0..<10 {
            let h = Array(game.deck.dropLast().shuffled(using: &rng).prefix(4)) + [.joker]
            #expect(VideoPoker.bestHold(h, coins: 5, game: game)[4], "\(h)")
        }
    }

    /// Expected values against drawing every card and pair of cards by hand, with and without the joker in the deal.
    @Test func holdValuesAgainstBruteForce() {
        var rng = SplitMix64(seed: 21)
        for k in 0..<12 {
            var h = Array(game.deck.dropLast().shuffled(using: &rng).prefix(5))
            if k % 2 == 0 { h[k % 5] = .joker }
            let rest = game.deck.filter { !h.contains($0) }
            #expect(rest.count == 48)
            let v = VideoPoker.holdValues(h, coins: 5, game: game)
            for hold in 0..<32 where hold.nonzeroBitCount >= 3 {
                let free = (0..<5).filter { hold & (1 << $0) == 0 }
                var won = 0, ways = 0
                for a in rest.indices { for b in rest.indices where free.count == 2 ? b > a : b == a {
                    var t = h
                    if free.count > 0 { t[free[0]] = rest[a] }
                    if free.count > 1 { t[free[1]] = rest[b] }
                    won += game.pays(line: game.evaluate(t), coins: 5); ways += 1
                } }
                #expect(abs(v[hold] - Double(won) / Double(ways)) < 1e-9, "\(h) \(hold)")
            }
        }
    }

    @Test func rounds() {
        var r = VideoPokerRound(coins: 5, game: game, stackedCards: vp("As Ks 2d Js 10s Jo 3c"))
        r.held = [true, true, false, true, true]
        r.draw()
        #expect(r.cards == vp("As Ks Jo Js 10s") && r.hand == cards("As Ks Qs Js 10s"))
        #expect(r.lineName == "Wild royal" && r.gamePayout == 500)
        var rng = SplitMix64(seed: 4), jokers = 0
        for _ in 0..<5300 { if VideoPokerRound(coins: 1, game: game, using: &rng).cards.contains(.joker) { jokers += 1 } }
        #expect(abs(Double(jokers) / 5300 - 5.0 / 53) < 0.02)
        for _ in 0..<200 { #expect(!VideoPokerRound(coins: 1, using: &rng).cards.contains(.joker)) }
    }
}

/// Every table's return, worked out over all deals and holds, against what the machine states.
@Test(arguments: VideoPokerGame.allCases) func statedReturnsAreExact(_ game: VideoPokerGame) {
    let exact = [VideoPokerGame.jacksOrBetter: 0.995439, .bonusPoker: 0.991660, .doubleDoubleBonus: 0.989808, .deucesWild: 0.997283, .jokerPoker: 0.989372]
    #if DEBUG
    // a few seconds each when optimised, minutes when not
    #expect(abs(exact[game]! * 100 - game.returnPercent) < 0.006)
    #else
    let r = exactReturn(game)
    #expect(abs(r - exact[game]!) < 0.000001, "\(game) \(r)")
    #expect(abs(r * 100 - game.returnPercent) < 0.006)
    // the textbook 20 / 7 / 5 full-pay table, 100.65 %, checks the joker's rules against the published figure
    if game == .jokerPoker { #expect(abs(exactReturn(game, perCoin: [250, 200, 100, 50, 20, 7, 5, 3, 2, 1, 1]) - 1.0065) < 0.00005) }
    #endif
}

@Suite struct TriplePlayTests {
    @Test func threeDrawsFromThreeDecks() {
        var r = MultiHandRound(coins: 5, dealt: cards("As Ks Qs Js 3h"), decks: [cards("10s 2c"), cards("Ah 2c"), cards("10s 4d")])
        #expect(r.bet == 15 && r.hands.count == 3 && r.hands.allSatisfy { $0 == r.dealt })
        #expect(r.bestHold == [true, true, true, true, false])
        r.held = r.bestHold
        r.draw()
        #expect(r.drawn && r.hands == [cards("As Ks Qs Js 10s"), cards("As Ks Qs Js Ah"), cards("As Ks Qs Js 10s")])
        #expect(r.lineNames == ["Royal flush", "Jacks or better", "Royal flush"])
        #expect(r.payouts == [4000, 5, 4000] && r.totalPayout == 8005)
        r.held = [false, false, false, false, false]
        r.draw()                                                     // only once
        #expect(r.totalPayout == 8005)
    }

    @Test func randomRounds() {
        var rng = SplitMix64(seed: 3), same = 0
        for _ in 0..<500 {
            var r = MultiHandRound(coins: 1, using: &rng)
            r.held = [true, false, true, false, true]
            r.draw()
            for h in r.hands {
                #expect(h[0] == r.dealt[0] && h[2] == r.dealt[2] && h[4] == r.dealt[4])
                #expect(Set(r.dealt + h).count == 7)                 // replacements never repeat a dealt card
            }
            if Set(r.hands).count == 1 { same += 1 }
        }
        #expect(same < 5)
    }

    /// Holding the same cards, three hands return on average three times the single hand's expected value.
    @Test func sameReturnAsOneHand() {
        let dealt = cards("Jc Jd 2h 5s 9c")
        let one = VideoPoker.holdValues(dealt, coins: 1)[0b00011]
        var rng = SplitMix64(seed: 12), won = 0
        let rest = VideoPokerGame.jacksOrBetter.deck.compactMap(\.card).filter { !dealt.contains($0) }
        let n = 100_000
        for _ in 0..<n {
            var r = MultiHandRound(coins: 1, dealt: dealt, decks: (0..<3).map { _ in rest.shuffled(using: &rng) })
            r.held = [true, true, false, false, false]
            r.draw()
            won += r.totalPayout
        }
        #expect(abs(Double(won) / Double(3 * n) / one - 1) < 0.015)
    }
}
