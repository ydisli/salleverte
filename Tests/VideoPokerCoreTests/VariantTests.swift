import Testing
import BlackjackCore
@testable import VideoPokerCore

private func hand(_ s: String) -> [Card] {
    s.split(separator: " ").map { t in
        let suit: Card.Suit = ["s": .spades, "h": .hearts, "d": .diamonds, "c": .clubs][t.last!]!
        let r = String(t.dropLast())
        return Card(["A": 1, "T": 10, "J": 11, "Q": 12, "K": 13][r] ?? Int(r)!, suit)
    }
}

@Test func jacksOrBetterMatchesTheOriginalEvaluator() {
    var rng = SystemRandomNumberGenerator()
    for _ in 0..<5000 {
        var d: [Card] = []
        for s in Card.Suit.allCases { for r in 1...13 { d.append(Card(r, s)) } }
        d.shuffle(using: &rng)
        let h = Array(d.prefix(5))
        #expect(VideoPokerGame.jacksOrBetter.evaluate(h) == VideoPoker.evaluate(h).rawValue)
    }
}

@Test func bonusQuads() {
    let bp = VideoPokerGame.bonusPoker, ddb = VideoPokerGame.doubleDoubleBonus
    #expect(bp.lines[bp.evaluate(hand("As Ah Ad Ac 9s"))] == "Four aces")
    #expect(bp.lines[bp.evaluate(hand("3s 3h 3d 3c 9s"))] == "Four 2s 3s 4s")
    #expect(bp.lines[bp.evaluate(hand("8s 8h 8d 8c 9s"))] == "Four 5s thru kings")
    #expect(bp.lines[bp.evaluate(hand("8s 8h 8d 9c 9s"))] == "Full house")
    #expect(bp.lines[bp.evaluate(hand("Js Jh 4d 9c 2s"))] == "Jacks or better")
    #expect(ddb.lines[ddb.evaluate(hand("As Ah Ad Ac 3s"))] == "Four aces + 2, 3, 4")
    #expect(ddb.lines[ddb.evaluate(hand("As Ah Ad Ac 9s"))] == "Four aces")
    #expect(ddb.lines[ddb.evaluate(hand("4s 4h 4d 4c As"))] == "Four 2s 3s 4s + A–4")
    #expect(ddb.lines[ddb.evaluate(hand("4s 4h 4d 4c 9s"))] == "Four 2s 3s 4s")
    #expect(ddb.lines[ddb.evaluate(hand("Ks Kh Kd Kc 2s"))] == "Four 5s thru kings")
    #expect(ddb.pays(line: 2, coins: 5) == 2000)
    #expect(ddb.evaluate(hand("2s 7h 9d Jc Ks")) == ddb.lines.count)
}

@Test func deucesWild() {
    let dw = VideoPokerGame.deucesWild
    func name(_ s: String) -> String { let l = dw.evaluate(hand(s)); return l < dw.lines.count ? dw.lines[l] : "nothing" }
    #expect(name("As Ks Qs Js Ts") == "Natural royal")
    #expect(name("2s 2h 2d 2c 9s") == "Four deuces")
    #expect(name("As Ks 2s Js Ts") == "Wild royal")
    #expect(name("2s 2h Qs Qd Qc") == "Five of a kind")
    #expect(name("2s 5h 6h 7h 8h") == "Straight flush")
    #expect(name("2s 3h 4h 5h Ah") == "Straight flush")      // the wheel with a deuce
    #expect(name("2s 9h 9d 9c Kh") == "Four of a kind")
    #expect(name("2s 9h 9d Kc Kh") == "Full house")
    #expect(name("2s 9h 4h Kh Jh") == "Flush")
    #expect(name("2s 9h Td Jc Kh") == "Straight")
    #expect(name("2s 9h 9d 4c Kh") == "Three of a kind")
    #expect(name("Kd 9h 9d 4c Kh") == "nothing")              // two pair pays nothing here
    #expect(name("3s 4h 5d 6c 7h") == "Straight")
}

@Test func deucesHintHoldsTheDeuces() {
    // a lone deuce with junk: hold the deuce only
    let hold = VideoPoker.bestHold(hand("2s 7h 9d Jc 4s"), coins: 5, game: .deucesWild)
    #expect(hold == [true, false, false, false, false])
    // four to a royal in Bonus Poker beats a low pair
    let bp = VideoPoker.bestHold(hand("As Ks Qs Js 3h"), coins: 5, game: .bonusPoker)
    #expect(bp == [true, true, true, true, false])
}
