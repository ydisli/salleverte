import Testing
import BlackjackCore
@testable import PokerCore

@Test func caribbeanAdvice() {
    // any pair calls, less than ace-king folds
    #expect(PokerAdvice.caribbeanCallEV(player: cards("2s 2d 5h 8c Jd"), dealerUp: cards("Ac")[0]) > -1)
    #expect(PokerAdvice.caribbeanCallEV(player: cards("As Qd 5h 8c Jd"), dealerUp: cards("9c")[0]) < -1)
}

@Test func letItRideAdvice() {
    #expect(PokerAdvice.rideEV(cards("Ts Td 5h")) > 0)
    #expect(PokerAdvice.rideEV(cards("Ts Js Qs")) > 0)
    #expect(PokerAdvice.rideEV(cards("As Kd 5h")) < 0)
    #expect(PokerAdvice.rideEV(cards("9s Td Jh Qc")) > 0)       // open-ended with high cards
    #expect(PokerAdvice.rideEV(cards("2s 2d 5h 9c")) < 0)
}

@Test func mississippiAdvice() {
    #expect(PokerAdvice.mississippi(seen: cards("Js Jd"), wagered: 1) == 3)
    #expect(PokerAdvice.mississippi(seen: cards("5s 5d"), wagered: 1) == 3)      // any pair is worth three
    #expect(PokerAdvice.mississippi(seen: cards("2s 7d"), wagered: 1) == nil)
    #expect(PokerAdvice.mississippi(seen: cards("As 4d"), wagered: 1) == 1)
}

@Test func ultimateAdvice() {
    func round(_ s: String) -> UTHRound { UTHRound(ante: 10, trips: 0, deck: cards(s)) }
    #expect(PokerAdvice.ultimate(round("As 2d 3c 4c 9h Td Jc 5s 6d")) == 4)
    #expect(PokerAdvice.ultimate(round("2s 2d 3c 4c 9h Td Jc 5s 6d")) == nil)
    #expect(PokerAdvice.ultimate(round("Js 9d 3c 4c 9h Td Jc 5s 6d")) == nil)
    var r = round("9s 4d 3c 8c 9h Td Jc 5s 6d"); r.check()
    #expect(PokerAdvice.ultimate(r) == 2)
    var low = round("2s 3d 9c 8c Ah Kd Qc 9s 7d"); low.check(); low.check()
    #expect(PokerAdvice.ultimate(low) == nil)
    var pair = round("9s 4d 3c 8c 9h Td Jc 5s 6d"); pair.check(); pair.check()
    #expect(PokerAdvice.ultimate(pair) == 1)
}
