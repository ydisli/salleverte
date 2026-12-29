import Testing
import BlackjackCore
@testable import BaccaratCore

@Test func dragonTigerSettlement() {
    let c = DragonTigerCoup(dragon: Card(13, .spades), tiger: Card(1, .hearts))
    #expect(c.winner == .dragon)
    #expect(c.returned(.dragon, stake: 10) == 20)
    #expect(c.returned(.tiger, stake: 10) == 0)
    let t = DragonTigerCoup(dragon: Card(7, .clubs), tiger: Card(7, .clubs))
    #expect(t.winner == .tie && t.suitedTie)
    #expect(t.returned(.dragon, stake: 10) == 5)       // half back on a tie
    #expect(t.returned(.tie, stake: 10) == 90)
    #expect(t.returned(.suitedTie, stake: 10) == 510)
}

@Test func dragonTigerHouseEdges() {
    // the published edges: dragon / tiger 3.73 %, tie 32.77 %
    #expect(abs(1 - DragonTigerCoup.expectedReturn(.dragon) - 0.0373) < 0.001)
    #expect(abs(1 - DragonTigerCoup.expectedReturn(.tie) - 0.3277) < 0.001)
    #expect(DragonTigerCoup.expectedReturn(.suitedTie) < 1)
}
