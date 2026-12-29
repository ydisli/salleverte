import Testing
@testable import RouletteCore

@Suite struct RulesTests {
    @Test func wheelHasEveryNumberOnce() {
        #expect(EuropeanRoulette.wheelOrder.count == 37)
        #expect(Set(EuropeanRoulette.wheelOrder) == Set(0...36))
    }

    @Test func coloursAlternateAroundTheWheel() {
        let order = EuropeanRoulette.wheelOrder
        #expect(EuropeanRoulette.colour(of: 0) == .green)
        for i in 1..<36 {
            #expect(EuropeanRoulette.colour(of: order[i]) != EuropeanRoulette.colour(of: order[i + 1]))
        }
        #expect(EuropeanRoulette.redNumbers.count == 18)
    }

    @Test func payouts() {
        typealias R = EuropeanRoulette
        #expect(R.payout(stake: 10, bet: .straight(17), result: 17) == 360)
        #expect(R.payout(stake: 10, bet: .straight(17), result: 18) == 0)
        #expect(R.payout(stake: 10, bet: .split(17, 20), result: 20) == 180)
        #expect(R.payout(stake: 10, bet: .street(row: 6), result: 17) == 120)
        #expect(R.payout(stake: 10, bet: .corner(17, 18, 20, 21), result: 21) == 90)
        #expect(R.payout(stake: 10, bet: .sixLine(firstRow: 1), result: 6) == 60)
        #expect(R.payout(stake: 10, bet: .column(2), result: 17) == 30)
        #expect(R.payout(stake: 10, bet: .dozen(2), result: 13) == 30)
        #expect(R.payout(stake: 10, bet: .red, result: 32) == 20)
        #expect(R.payout(stake: 10, bet: .black, result: 0) == 0)
        #expect(R.payout(stake: 10, bet: .even, result: 0) == 0)
        #expect(R.payout(stake: 10, bet: .high, result: 19) == 20)
    }
}

@Suite struct PhysicsTests {
    @Test func ballSettlesInAPocket() {
        var settled = 0
        var times: [Double] = []
        var impactsDiamond = 0
        for i in 0..<12 {
            var rng = SplitMix64(seed: UInt64(i))
            let l = BallSimulation.Launch(rotorAngle0: 0, rotorOmega: 2.2,
                                          ballAngle0: Double.random(in: 0...6.28, using: &rng),
                                          ballSpeed: Double.random(in: 3.7...4.5, using: &rng))
            let r = BallSimulation.run(l)
            if r.settled { settled += 1; times.append(r.settleTime) }
            impactsDiamond += r.impacts.filter { $0.kind == 1 }.count
            // where does the ball leave the track?
            let leave = r.frames.first { f in
                let rr = (f.position.x * f.position.x + f.position.z * f.position.z).squareRoot()
                return rr < 0.35
            }?.t ?? -1
            print("sim \(i): speed \(l.ballSpeed) settled \(r.settled) t=\(r.settleTime) leaveTrack=\(leave) number \(r.number) impacts \(r.impacts.count)")
        }
        print("settled \(settled)/12, diamond hits \(impactsDiamond), times \(times)")
        #expect(settled >= 10)
    }

    @Test func plannerLandsOnTheChosenNumber() {
        for n in 0...36 {
            let r = RouletteSpinPlanner.plan(target: n, rotorAngle0: 1.0, rotorOmega: 2.2, launchAngle: 0.5, seed: 42)
            #expect(r.settled)
            #expect(r.number == n)
        }
    }
}

@Suite struct BettingTests {
    typealias L = BettingLayout
    func center(_ n: Int) -> L.Point { L.cellRect(n).center }

    @Test func numbersReadLikeARealLayout() {
        // 1 nearest the player in the first column, 3 on the far side, 36 at the far end
        #expect(L.cell(of: 1) == (0, 2))
        #expect(L.cell(of: 3) == (0, 0))
        #expect(L.cell(of: 34) == (11, 2))
        for n in 0...36 { #expect(L.spot(at: center(n))?.bet == .straight(n)) }
    }

    @Test func linesMakeInsideBets() {
        let r17 = L.cellRect(17), r18 = L.cellRect(18)
        // between 17 and 20 (same row, next column)
        #expect(L.spot(at: L.Point(r17.x + r17.w - 2, r17.center.y))?.bet == .split(17, 20))
        // between 17 and 18 (same column, row above)
        #expect(L.spot(at: L.Point(r17.center.x, r17.y + 2))?.bet == .split(17, 18))
        // corner 17-18-20-21
        #expect(L.spot(at: L.Point(r18.x + r18.w - 3, r18.y + r18.h - 3))?.bet == .corner(17, 18, 20, 21))
        // street 13-14-15: line below the column on the player side
        let r13 = L.cellRect(13)
        #expect(L.spot(at: L.Point(r13.center.x, r13.y + r13.h + 10))?.bet == .street(row: 5))
        // six line 13-18
        #expect(L.spot(at: L.Point(r13.x + r13.w - 2, r13.y + r13.h + 10))?.bet == .sixLine(firstRow: 5))
        // zero splits, trio and first four
        let r1 = L.cellRect(1), r2 = L.cellRect(2)
        #expect(L.spot(at: L.Point(r1.x + 3, r1.center.y))?.bet == .split(0, 1))
        #expect(L.spot(at: L.Point(r2.x + 3, r2.y + 3))?.bet == .trio(2, 3))
        #expect(L.spot(at: L.Point(r1.x + 3, r1.y + r1.h + 10))?.bet == .firstFour)
    }

    @Test func outsideBets() {
        let r13 = L.cellRect(13), r36 = L.cellRect(36)
        #expect(L.spot(at: L.Point(r13.center.x, r13.y + r13.h + 120))?.bet == .dozen(2))
        #expect(L.spot(at: L.Point(r36.x + r36.w + 100, r36.center.y))?.bet == .column(3))
        #expect(L.spot(at: L.Point(r13.x + 10, 1300))?.bet == .red)
        #expect(L.spot(at: L.Point(L.cellRect(34).x + 50, 1300))?.bet == .high)
        #expect(L.spot(at: L.Point(10, 10)) == nil)
    }

    @Test func everyBetCoversWhatItSays() {
        var anchors = 0
        for n in 0...36 { if L.anchor(for: .straight(n)) != nil { anchors += 1 } }
        #expect(anchors == 37)
        #expect(EuropeanRoulette.Bet.trio(1, 2).numbers == [0, 1, 2])
        #expect(EuropeanRoulette.Bet.firstFour.odds == 8)
    }

    @Test func boardSettles() {
        var b = BetBoard()
        b.place(.straight(17), amount: 10)
        b.place(.red, amount: 50)
        b.place(.split(17, 20), amount: 5)
        b.place(.straight(17), amount: 5)
        #expect(b.total == 70)
        let won = b.settle(result: 17)          // 17 is black
        #expect(won[.straight(17)] == 15 * 36)
        #expect(won[.split(17, 20)] == 5 * 18)
        #expect(won[.red] == nil)
        #expect(b.undo()?.amount == 5)
        #expect(b.stakes[.straight(17)] == 10)
        #expect(b.removeLast(on: .red) == 50)
        #expect(b.total == 15)
    }
}

@Suite struct LaPartageTests {
    @Test func evenMoneyBetsGetHalfBackOnZero() {
        let red = EuropeanRoulette.Bet.red
        #expect(EuropeanRoulette.payout(stake: 100, bet: red, result: 0, laPartage: true) == 50)
        #expect(EuropeanRoulette.payout(stake: 100, bet: red, result: 0) == 0)
        #expect(EuropeanRoulette.payout(stake: 100, bet: red, result: 1, laPartage: true) == 200)
        #expect(EuropeanRoulette.payout(stake: 100, bet: .dozen(1), result: 0, laPartage: true) == 0)
    }

    @Test func houseEdgeOnEvenMoneyHalves() {
        var back = 0
        for n in 0...36 { back += EuropeanRoulette.payout(stake: 100, bet: .red, result: n, laPartage: true) }
        let edge = 1 - Double(back) / (37 * 100)
        #expect(abs(edge - 0.0135) < 0.0001)
    }
}
