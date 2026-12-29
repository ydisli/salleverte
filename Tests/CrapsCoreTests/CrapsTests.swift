import Testing
@testable import CrapsCore

@Suite struct CrapsTests {
    func returned(_ rs: [Resolution], _ b: CrapsBet) -> Int? { rs.first { $0.bet == b }?.returned }

    @Test func passLineComeOut() throws {
        var g = CrapsGame()
        try g.add(.pass, 10)
        #expect(returned(g.roll(Roll(3, 4)), .pass) == 20)          // natural
        try g.add(.pass, 10)
        #expect(returned(g.roll(Roll(1, 1)), .pass) == 0)           // craps
        try g.add(.pass, 10)
        #expect(g.roll(Roll(2, 2)).isEmpty)                          // point 4
        #expect(g.point == 4)
        #expect(throws: CrapsError.contract) { try g.take(.pass) }
        #expect(throws: CrapsError.notNow) { try g.add(.pass, 5) }
        try g.add(.passOdds, 30)                                     // 3x on 4
        #expect(throws: CrapsError.overLimit) { try g.add(.passOdds, 1) }
        #expect(g.roll(Roll(5, 6)).isEmpty)                          // 11 doesn't matter now
        let r = g.roll(Roll(1, 3))
        #expect(returned(r, .pass) == 20)
        #expect(returned(r, .passOdds) == 30 + 60)                   // 2:1
        #expect(g.point == nil)
    }

    @Test func sevenOutTakesPassAndPays() throws {
        var g = CrapsGame()
        try g.add(.pass, 10); try g.add(.dontPass, 10)
        _ = g.roll(Roll(3, 3))
        try g.add(.passOdds, 50); try g.add(.dontPassOdds, 60)
        let r = g.roll(Roll(6, 1))
        #expect(returned(r, .pass) == 0 && returned(r, .passOdds) == 0)
        #expect(returned(r, .dontPass) == 20)
        #expect(returned(r, .dontPassOdds) == 60 + 50)               // lay 6 pays 5:6
        #expect(g.point == nil)
    }

    @Test func dontPassBarTwelve() throws {
        var g = CrapsGame()
        try g.add(.dontPass, 10)
        let r = g.roll(Roll(6, 6))
        #expect(r.first?.kind == .push)
        #expect(g.bets[.dontPass] == 10)
        #expect(returned(g.roll(Roll(1, 2)), .dontPass) == 20)
    }

    @Test func comeBetTravelsAndWins() throws {
        var g = CrapsGame()
        try g.add(.pass, 10)
        _ = g.roll(Roll(4, 4))                                       // point 8
        try g.add(.come, 10)
        let r = g.roll(Roll(2, 3))                                   // come to 5
        #expect(r.contains { $0.kind == .moved(to: .comePoint(5)) })
        #expect(g.bets[.comePoint(5)] == 10)
        try g.add(.comeOdds(5), 40)
        #expect(throws: CrapsError.overLimit) { try g.add(.comeOdds(5), 2) }
        try g.add(.come, 10)
        let r2 = g.roll(Roll(1, 4))                                  // 5 again: old come 5 wins, new come moves to 5
        #expect(returned(r2, .comePoint(5)) == 20)
        #expect(returned(r2, .comeOdds(5)) == 40 + 60)               // 3:2
        #expect(g.bets[.comePoint(5)] == 10)
        #expect(g.bets[.comeOdds(5)] == nil)
    }

    @Test func comeOddsOffOnComeOut() throws {
        var g = CrapsGame()
        try g.add(.pass, 10)
        _ = g.roll(Roll(3, 3))                                       // point 6
        try g.add(.come, 10)
        _ = g.roll(Roll(4, 5))                                       // come to 9
        try g.add(.comeOdds(9), 20)
        _ = g.roll(Roll(3, 3))                                       // point made, come-out next
        #expect(g.isComeOut)
        let r = g.roll(Roll(5, 2))                                   // 7 on the come-out
        #expect(returned(r, .comePoint(9)) == 0)
        #expect(r.first { $0.bet == .comeOdds(9) }?.kind == .push)
    }

    @Test func fieldAndPropositions() throws {
        var g = CrapsGame()
        for (roll, field) in [(Roll(1, 1), 30), (Roll(6, 6), 40), (Roll(4, 5), 20), (Roll(3, 4), 0), (Roll(2, 3), 0)] {
            try g.add(.field, 10)
            #expect(returned(g.roll(roll), .field) == field)
            if let p = g.point { _ = g.roll(Roll(p / 2, p - p / 2)); _ = p }
        }
        var h = CrapsGame()
        try h.add(.anySeven, 10); try h.add(.anyCraps, 10); try h.add(.eleven, 10); try h.add(.aces, 10)
        let r = h.roll(Roll(1, 1))
        #expect(returned(r, .anySeven) == 0 && returned(r, .eleven) == 0)
        #expect(returned(r, .anyCraps) == 80)
        #expect(returned(r, .aces) == 310)
        #expect(h.bets.isEmpty)
    }

    @Test func placeAndHardways() throws {
        var g = CrapsGame()
        try g.add(.place(6), 12); try g.add(.hard(8), 10); try g.add(.place(4), 10)
        #expect(g.roll(Roll(3, 4)).isEmpty)                          // come-out 7: they're off
        _ = g.roll(Roll(2, 3))                                       // point 5
        var r = g.roll(Roll(2, 4))
        #expect(returned(r, .place(6)) == 14)                        // 7:6, bet stays
        #expect(g.bets[.place(6)] == 12)
        r = g.roll(Roll(4, 4))
        #expect(returned(r, .hard(8)) == 90)                         // 9:1, stays
        r = g.roll(Roll(1, 3))
        #expect(returned(r, .place(4)) == 18)                        // 9:5
        r = g.roll(Roll(5, 3))                                       // easy 8
        #expect(returned(r, .hard(8)) == 0)
        r = g.roll(Roll(6, 1))
        #expect(returned(r, .place(6)) == 0 && returned(r, .place(4)) == 0)
    }

    @Test func takingBetsDown() throws {
        var g = CrapsGame()
        try g.add(.pass, 10)
        #expect(try g.take(.pass) == 10)                             // allowed before a point
        try g.add(.dontPass, 10)
        _ = g.roll(Roll(5, 5))
        try g.add(.dontPassOdds, 20)
        #expect(try g.take(.dontPass) == 30)                         // odds come down with it
        #expect(g.bets.isEmpty)
    }

    /// Exact expected value of the pass line (-1.414 %) and don't pass (-1.364 %), by enumerating
    /// the come-out roll and the point races.
    @Test func houseEdges() {
        var pass = 0.0, dont = 0.0
        for a in 1...6 { for b in 1...6 {
            let t = a + b, p = 1.0 / 36
            switch t {
            case 7, 11: pass += p; dont -= p
            case 2, 3: pass -= p; dont += p
            case 12: pass -= p
            default:
                let ways = Double(6 - abs(7 - t))
                let w = ways / (ways + 6)
                pass += p * (2 * w - 1); dont += p * (1 - 2 * w)
            }
        } }
        #expect(abs(pass + 0.01414) < 0.0001)
        #expect(abs(dont + 0.01364) < 0.0001)
        // and the engine agrees over a long simulated session
        var g = CrapsGame(), rng = SystemRandomNumberGenerator()
        var staked = 0, back = 0
        for _ in 0..<400_000 {
            if g.isComeOut { try? g.add(.pass, 10); staked += 10 }
            back += g.roll(Roll.random(using: &rng)).filter { $0.bet == .pass }.reduce(0) { $0 + $1.returned }
        }
        let edge = 1 - Double(back) / Double(staked)
        #expect(edge > 0.003 && edge < 0.026, "edge \(edge)")
    }
}
