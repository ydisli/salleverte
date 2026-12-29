import Testing
import BlackjackCore
@testable import PokerCore

@Test func warHighCardWins() {
    let r = CasinoWarRound(bet: 100, tieBet: 10, deck: cards("As Kd 2c 3c 4c 5c 6c"))
    #expect(r.stage == .done)
    #expect(r.settle() == [BetOutcome("tie", stake: 10, returned: 0), BetOutcome("bet", stake: 100, returned: 200)])
}

@Test func warTieThenWar() {
    var r = CasinoWarRound(bet: 100, tieBet: 10, deck: cards("9s 9d 2c 3c 4c Jh Jc"))
    #expect(r.stage == .tied)
    r.goToWar()
    // the tie bet pays 10 to 1; tying again wins the raise and pushes the bet
    #expect(r.settle() == [BetOutcome("tie", stake: 10, returned: 110), BetOutcome("bet", stake: 100, returned: 100), BetOutcome("war", stake: 100, returned: 200)])
    var lost = CasinoWarRound(bet: 100, tieBet: 0, deck: cards("9s 9d 2c 3c 4c 5h Jc"))
    lost.goToWar()
    #expect(lost.settle() == [BetOutcome("bet", stake: 100, returned: 0), BetOutcome("war", stake: 100, returned: 0)])
}

@Test func warSurrenderReturnsHalf() {
    var r = CasinoWarRound(bet: 100, tieBet: 0, deck: cards("9s 9d 2c 3c 4c 5h Jc"))
    r.surrender()
    #expect(r.settle() == [BetOutcome("bet", stake: 100, returned: 50)])
}

@Test func warHouseEdge() {
    #expect(abs(CasinoWarRound.infiniteDeckReturn() - (-5.0 / 169.0)) < 1e-12)
}

@Test func mississippiStreetsAndPays() {
    var r = MississippiRound(ante: 10, deck: cards("Jh Jd 4c 9s 2d"))
    #expect(r.street == .third)
    r.bet(3); #expect(r.street == .fourth && r.communityShown == 1)
    r.bet(1); r.bet(2)
    #expect(r.street == .done && r.wagered == 70)
    // a pair of jacks pays 1 to 1 on everything
    #expect(r.settle() == [BetOutcome("ante", stake: 10, returned: 20), BetOutcome("3rd", stake: 30, returned: 60),
                           BetOutcome("4th", stake: 10, returned: 20), BetOutcome("5th", stake: 20, returned: 40)])
}

@Test func mississippiPushesAndFolds() {
    var r = MississippiRound(ante: 10, deck: cards("8h 8d 4c 9s 2d"))
    r.bet(1); r.bet(1); r.bet(1)
    #expect(r.settle().allSatisfy { $0.returned == $0.stake })          // sixes to tens push
    var f = MississippiRound(ante: 10, deck: cards("2h 7d 4c 9s Kd"))
    f.bet(1); f.fold()
    #expect(f.street == .done)
    #expect(f.settle() == [BetOutcome("ante", stake: 10, returned: 0), BetOutcome("3rd", stake: 10, returned: 0)])
    #expect(MississippiRound.pays(PokerHand(five: cards("Ts Js Qs Ks As"))) == 500)
    #expect(MississippiRound.pays(PokerHand(five: cards("5s 5d Qs 9h 2c"))) == nil)
}
