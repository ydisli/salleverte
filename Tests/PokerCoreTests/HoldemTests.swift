import Testing
import BlackjackCore
@testable import PokerCore

/// Deck for a stacked hand: hole cards dealt one at a time from the small blind round, then the board.
func holdemDeck(holes: [[String]], board: String, seatsFromSB: [Int]) -> [Card] {
    var d: [Card] = []
    for r in 0..<2 { for s in seatsFromSB { d += cards(holes[s][r]) } }
    d += cards(board)
    let used = Set(d)
    return d + Deck.fresh().filter { !used.contains($0) }
}

@Test func blindsAndUncontestedPot() {
    var h = HoldemHand(stacks: [1000, 1000, 1000], button: 0, smallBlind: 5, bigBlind: 10, deck: Deck.fresh())
    #expect(h.sbSeat == 1 && h.bbSeat == 2)
    #expect(h.toAct == 0)                  // under the gun is the button with three players
    #expect(h.pot == 15)
    h.apply(.fold)
    h.apply(.fold)
    #expect(h.isOver)
    #expect(h.seats[2].stack == 1005)
    #expect(h.awards == [HoldemHand.Award(amount: 15, winners: [2], handName: nil)])
}

@Test func headsUpButtonPostsSmallBlind() {
    let h = HoldemHand(stacks: [500, 500], button: 1, smallBlind: 5, bigBlind: 10, deck: Deck.fresh())
    #expect(h.sbSeat == 1 && h.bbSeat == 0)
    #expect(h.toAct == 1)
}

@Test func bigBlindGetsTheOption() {
    var h = HoldemHand(stacks: [1000, 1000, 1000], button: 0, smallBlind: 5, bigBlind: 10, deck: Deck.fresh())
    h.apply(.call)     // button
    h.apply(.call)     // small blind completes
    #expect(h.toAct == 2 && h.street == .preflop)
    h.apply(.check)
    #expect(h.street == .flop && h.board.count == 3)
    #expect(h.toAct == 1)                  // first live seat left of the button
}

@Test func showdownAndSidePot() {
    // seat 0 short (100) with aces; seats 1 and 2 deep with kings and queens
    let deck = holdemDeck(holes: [["As", "Ad"], ["Ks", "Kd"], ["Qs", "Qd"]], board: "2c 7h 9s 3d 4c", seatsFromSB: [1, 2, 0])
    var h = HoldemHand(stacks: [100, 1000, 1000], button: 0, smallBlind: 5, bigBlind: 10, deck: deck)
    h.apply(.raise(to: 100))               // seat 0 all in
    h.apply(.raise(to: 300))               // seat 1 raises
    h.apply(.call)                         // seat 2 calls
    #expect(h.street == .flop)
    h.apply(.raise(to: 200))               // seat 1 bets
    h.apply(.call)
    h.apply(.check); h.apply(.check)       // turn
    h.apply(.check); h.apply(.check)       // river
    #expect(h.isOver)
    // main pot 300 to the aces, side pot (200 + 200 + 200 + 200 = 800) to the kings
    #expect(h.seats[0].stack == 300)
    #expect(h.seats[1].stack == 1000 - 500 + 800)
    #expect(h.seats[2].stack == 500)
    #expect(h.seats.map(\.stack).reduce(0, +) == 2100)
}

@Test func splitPotOnTheBoard() {
    let deck = holdemDeck(holes: [["2s", "3d"], ["2h", "3c"]], board: "Ac Kc Qc Jc Tc", seatsFromSB: [1, 0])
    var h = HoldemHand(stacks: [500, 500], button: 1, smallBlind: 5, bigBlind: 10, deck: deck)
    h.apply(.call); h.apply(.check)
    for _ in 0..<3 { h.apply(.check); h.apply(.check) }
    #expect(h.isOver)
    #expect(h.seats[0].stack == 500 && h.seats[1].stack == 500)
    #expect(h.awards.first?.winners.count == 2)
}

@Test func allInRunsTheBoardOut() {
    var h = HoldemHand(stacks: [200, 200], button: 0, smallBlind: 5, bigBlind: 10, deck: Deck.fresh())
    h.apply(.raise(to: 200))
    h.apply(.call)
    #expect(h.isOver && h.board.count == 5)
    #expect(h.seats.map(\.stack).reduce(0, +) == 400)
}

@Test func botsPlayThousandsOfHandsConservingChips() {
    var rng = SystemRandomNumberGenerator()
    let bots = (0..<6).map { HoldemBot(looseness: Double($0) / 5, bluff: 0.05 + Double($0) * 0.01) }
    var stacks = Array(repeating: 1000, count: 6)
    var button = 0
    var hands = 0
    while hands < 120 && stacks.filter({ $0 > 0 }).count >= 2 {
        while stacks[button] == 0 { button = (button + 1) % 6 }
        var h = HoldemHand(stacks: stacks, button: button, smallBlind: 5, bigBlind: 10, deck: Deck.shuffled(using: &rng))
        var steps = 0
        while let s = h.toAct {
            h.apply(bots[s].decide(h, seat: s, using: &rng))
            steps += 1
            #expect(steps < 200)
            if steps >= 200 { return }
        }
        #expect(h.isOver)
        stacks = h.seats.map(\.stack)
        #expect(stacks.reduce(0, +) == 6000)
        button = (button + 1) % 6
        hands += 1
    }
    #expect(hands > 20)
}

@Test func equityIsSensible() {
    var rng = SystemRandomNumberGenerator()
    let aces = HoldemBot.equity(hole: cards("As Ah"), board: [], opponents: 1, trials: 3000, using: &rng)
    #expect(aces > 0.81 && aces < 0.88)
    let nuts = HoldemBot.equity(hole: cards("As Ks"), board: cards("Qs Js Ts"), opponents: 3, trials: 300, using: &rng)
    #expect(nuts > 0.99)
}

@Test func fastRankAgreesWithTheEvaluator() {
    var rng = SystemRandomNumberGenerator()
    for _ in 0..<4000 {
        let d = Deck.shuffled(using: &rng)
        let a = Array(d[0..<7]), b = Array(d[7..<14])
        let ha = PokerHand.best(a), hb = PokerHand.best(b)
        let fa = FastRank.score(a), fb = FastRank.score(b)
        #expect((ha < hb) == (fa < fb) && (ha == hb) == (fa == fb), "\(a) \(b)")
        #expect(fa >> 20 == ha.category.rawValue)
    }
}
