import Testing
import BlackjackCore
@testable import PokerCore

func cards(_ s: String) -> [Card] {
    s.split(separator: " ").map { t in
        let suit: Card.Suit = ["s": .spades, "h": .hearts, "d": .diamonds, "c": .clubs][t.last!]!
        let r = String(t.dropLast())
        let rank = ["A": 1, "J": 11, "Q": 12, "K": 13, "T": 10][r] ?? Int(r)!
        return Card(rank, suit)
    }
}

@Test func allFiveCardHandsCountCorrectly() {
    // the textbook distribution of the 2,598,960 five-card hands
    let deck = Deck.fresh()
    var count = [PokerCategory: Int]()
    var royals = 0
    for a in 0..<48 { for b in (a+1)..<49 { for c in (b+1)..<50 { for d in (c+1)..<51 { for e in (d+1)..<52 {
        let h = PokerHand(five: [deck[a], deck[b], deck[c], deck[d], deck[e]])
        count[h.category, default: 0] += 1
        if h.isRoyal { royals += 1 }
    } } } } }
    #expect(count[.straightFlush] == 40)
    #expect(royals == 4)
    #expect(count[.fourOfAKind] == 624)
    #expect(count[.fullHouse] == 3744)
    #expect(count[.flush] == 5108)
    #expect(count[.straight] == 10200)
    #expect(count[.threeOfAKind] == 54912)
    #expect(count[.twoPair] == 123552)
    #expect(count[.pair] == 1098240)
    #expect(count[.highCard] == 1302540)
}

@Test func rankingAndKickers() {
    #expect(PokerHand(five: cards("As Ks Qs Js Ts")).isRoyal)
    #expect(PokerHand(five: cards("5d 4c 3h 2s Ad")).kickers == [5])          // the wheel
    #expect(PokerHand(five: cards("5d 4c 3h 2s Ad")) < PokerHand(five: cards("6d 5c 4h 3s 2d")))
    #expect(PokerHand(five: cards("Kd Kc 8h 8s 2d")) > PokerHand(five: cards("Kh Ks 7h 7s Ad")))
    #expect(PokerHand(five: cards("Kd Kc 8h 8s 2d")) == PokerHand(five: cards("Kh Ks 8d 8c 2c")))
    #expect(PokerHand(five: cards("9d 9c 9h 4s 4d")).kickers == [9, 4])
    let best = PokerHand.best(cards("2h 7c As Ks Qs Js Ts"))
    #expect(best.isRoyal)
    #expect(PokerHand.best(cards("Ah Kh 2c 3d 4s 5h 9h")).category == .straight)
}

@Test func uthFlowAndSettlement() {
    // player A♠ A♥ makes trip aces; dealer 9♣ 8♣ has four clubs only, ace high: does not qualify
    var r = UTHRound(ante: 10, trips: 5, deck: cards("As Ah 9c 8c Ad Kc 4c 2h 7s"))
    #expect(r.betOptions == [4, 3])
    r.bet(4)
    #expect(!r.dealerQualifies)
    let o = Dictionary(uniqueKeysWithValues: r.settle().map { ($0.bet, $0.returned) })
    #expect(o["play"] == 80)          // 40 at 1:1
    #expect(o["ante"] == 10)          // dealer didn't qualify: ante pushes
    #expect(o["trips"] == 20)         // trips pay 3:1
    #expect(o["blind"] == 10)         // below a straight: blind pushes
}

@Test func uthDealerNotQualifyingPushesAnte() {
    var r = UTHRound(ante: 10, trips: 0, deck: cards("As Ah 9c 8d Ad Kc 4s 2h 7s"))
    r.check(); r.check()
    #expect(r.boardShown == 5)
    r.bet(1)
    let o = Dictionary(uniqueKeysWithValues: r.settle().map { ($0.bet, $0.returned) })
    #expect(!r.dealerQualifies)
    #expect(o["ante"] == 10 && o["play"] == 20 && o["blind"] == 10)
}

@Test func uthFlushBlindPaysThreeToTwo() {
    var r = UTHRound(ante: 10, trips: 0, deck: cards("Ah 9h Kc Kd 2h 5h Th Qs 3c"))
    r.bet(3)
    let o = Dictionary(uniqueKeysWithValues: r.settle().map { ($0.bet, $0.returned) })
    #expect(r.dealerQualifies)
    #expect(o["blind"] == 25 && o["ante"] == 20 && o["play"] == 60)
}

@Test func uthFoldLosesAnteAndBlind() {
    var r = UTHRound(ante: 10, trips: 0, deck: cards("2h 7c Kc Kd 9s 5h Th Qs 3c"))
    r.check(); r.check(); r.fold()
    #expect(r.settle().allSatisfy { $0.returned == 0 })
}

@Test func caribbeanStud() {
    // dealer A K high qualifies; player pair of twos beats it; call pays 1:1
    var r = CaribbeanRound(ante: 10, deck: cards("2h 2c 7d 9s Jc As Kd 8c 6h 3s"))
    #expect(r.dealerQualifies)
    r.callHand()
    let o = Dictionary(uniqueKeysWithValues: r.settle().map { ($0.bet, $0.returned) })
    #expect(o["ante"] == 20 && o["call"] == 40)
    // dealer A Q high does not qualify
    var n = CaribbeanRound(ante: 10, deck: cards("2h 3c 7d 9s Jc As Qd 8c 6h 3s"))
    #expect(!n.dealerQualifies)
    n.callHand()
    let p = Dictionary(uniqueKeysWithValues: n.settle().map { ($0.bet, $0.returned) })
    #expect(p["ante"] == 20 && p["call"] == 20)
    // a flush pays 5 to 1 on the call
    var f = CaribbeanRound(ante: 10, deck: cards("2h 6h 7h 9h Jh As Kd Kc 6c 3s"))
    f.callHand()
    #expect(f.settle().first { $0.bet == "call" }?.returned == 120)
}

@Test func letItRide() {
    var r = LetItRideRound(unit: 10, deck: cards("Th Tc 4d 9s 2c"))
    r.decide(pull: false)
    r.decide(pull: true)
    #expect(r.staked == 20)
    let o = r.settle()
    #expect(o.map(\.bet) == ["1", "$"])
    #expect(o.allSatisfy { $0.returned == 20 })        // tens pay 1:1
    var l = LetItRideRound(unit: 10, deck: cards("9h 9c 4d Ks 2c"))
    l.decide(pull: true); l.decide(pull: true)
    #expect(l.settle().map(\.returned) == [0])         // nines lose
}
