import Testing
@testable import BlackjackCore

/// Cards by rank, suits don't matter for the rules. Deal order: player, dealer up, player, dealer hole, then draws.
private func shoe(_ ranks: [Int]) -> Shoe {
    Shoe(stacked: ranks.enumerated().map { Card($1, Card.Suit.allCases[$0 % 4]) })
}

@Suite struct HandTests {
    @Test func totalsCountAcesSoftThenHard() {
        #expect(Hand(bet: 1, cards: [Card(1, .spades), Card(6, .hearts)]).score == (17, true))
        #expect(Hand(bet: 1, cards: [Card(1, .spades), Card(6, .hearts), Card(10, .clubs)]).score == (17, false))
        #expect(Hand(bet: 1, cards: [Card(1, .spades), Card(1, .hearts)]).total == 12)
        #expect(Hand(bet: 1, cards: [Card(13, .spades), Card(12, .hearts), Card(2, .clubs)]).isBust)
        #expect(Hand(bet: 1, cards: [Card(1, .spades), Card(11, .hearts)]).isBlackjack)
    }

    @Test func sixDeckShoe() {
        var g = SystemRandomNumberGenerator()
        let s = Shoe(using: &g)
        #expect(s.cards.count == 312)
        #expect(s.cards.filter(\.isAce).count == 24)
        #expect((226...242).contains(s.cutCard))
    }
}

@Suite struct RoundTests {
    @Test func blackjackPaysThreeToTwo() {
        let r = Round(bet: 10, shoe: shoe([1, 9, 13, 7]))       // A K vs 9 7
        #expect(r.phase == .settled)
        #expect(r.outcomes == [Outcome(hand: 0, result: .blackjack, stake: 10, returned: 25)])
    }

    @Test func oddBlackjackRoundsDown() {
        let r = Round(bet: 5, shoe: shoe([1, 9, 13, 7]))
        #expect(r.outcomes[0].returned == 12)                    // 5 + 7.5 -> 12
    }

    @Test func dealerStandsOnSoft17() {
        var r = Round(bet: 10, shoe: shoe([10, 6, 8, 1, 5]))     // player 18; dealer 6 + A = soft 17
        r.apply(.stand)
        #expect(r.dealer.count == 2)
        #expect(r.outcomes[0].result == .win)
        #expect(r.outcomes[0].returned == 20)
    }

    @Test func dealerDrawsTo17AndCanBust() {
        var r = Round(bet: 10, shoe: shoe([10, 6, 2, 10, 9]))    // player 12; dealer 16, draws 9 -> 25
        r.apply(.stand)
        #expect(r.dealerHand.isBust)
        #expect(r.outcomes[0].result == .win)
    }

    @Test func playerBustLosesAndDealerDoesNotDraw() {
        var r = Round(bet: 10, shoe: shoe([10, 6, 6, 10, 9, 5]))
        r.apply(.hit)                                            // 10 + 6 + 9 = 25
        #expect(r.phase == .settled)
        #expect(r.dealer.count == 2)
        #expect(r.outcomes[0] == Outcome(hand: 0, result: .bust, stake: 10, returned: 0))
    }

    @Test func pushReturnsStake() {
        var r = Round(bet: 10, shoe: shoe([10, 10, 8, 8]))
        r.apply(.stand)
        #expect(r.outcomes[0].result == .push)
        #expect(r.outcomes[0].returned == 10)
    }

    @Test func doubleTakesExactlyOneCardAndDoublesTheBet() {
        var r = Round(bet: 10, shoe: shoe([6, 9, 5, 8, 3, 10]))  // 11 vs 9 up; double draws 3 -> 14; dealer 17
        #expect(r.legalActions.contains(.double))
        #expect(r.cost(of: .double) == 10)
        r.apply(.double)
        #expect(r.hands[0].cards.count == 3)
        #expect(r.hands[0].bet == 20)
        #expect(r.phase == .settled)
        #expect(r.outcomes[0].result == .lose)
    }

    @Test func splitMakesTwoHandsAndPlaysThemInOrder() {
        // 8 8 vs 6; draws: hand0 gets 3 (11), hand1 gets 10 (18); hand0 hits 10 (21 -> done); dealer 6+10=16 draws 7 = 23
        var r = Round(bet: 10, shoe: shoe([8, 6, 8, 10, 3, 10, 10, 7]))
        #expect(r.legalActions.contains(.split))
        r.apply(.split)
        #expect(r.hands.count == 2)
        #expect(r.phase == .playing(hand: 0))
        r.apply(.hit)
        #expect(r.hands[0].total == 21)
        #expect(r.phase == .playing(hand: 1))
        r.apply(.stand)
        #expect(r.phase == .settled)
        #expect(r.outcomes.map(\.result) == [.win, .win])
        #expect(r.totalStaked == 20)
        #expect(r.totalReturned == 40)
    }

    @Test func splitAcesGetOneCardEachAndTwentyOneIsNotBlackjack() {
        var r = Round(bet: 10, shoe: shoe([1, 9, 1, 8, 13, 5]))  // A A vs 9; aces get K and 5; dealer 17
        r.apply(.split)
        #expect(r.hands.map(\.total) == [21, 16])
        #expect(r.phase == .settled)
        #expect(r.outcomes[0].result == .win)                     // paid 1:1, not 3:2
        #expect(r.outcomes[0].returned == 20)
        #expect(r.outcomes[1].result == .lose)
    }

    @Test func insuranceOfferedUnderAnAceAndPaysTwoToOne() {
        var r = Round(bet: 10, shoe: shoe([10, 1, 9, 13]))      // player 19, dealer A K
        #expect(r.phase == .insurance)
        #expect(r.cost(of: .takeInsurance) == 5)
        r.apply(.takeInsurance)
        #expect(r.phase == .settled)
        #expect(r.events.contains(.dealerPeekedBlackjack))
        #expect(r.outcomes[0].result == .lose)
        #expect(r.totalStaked == 15)
        #expect(r.totalReturned == 15)                           // insurance 5 back + 10 winnings
    }

    @Test func declinedInsuranceWithoutDealerBlackjackPlaysOn() {
        var r = Round(bet: 10, shoe: shoe([10, 1, 9, 5]))
        r.apply(.declineInsurance)
        #expect(r.phase == .playing(hand: 0))
    }

    @Test func dealerPeeksUnderATen() {
        let r = Round(bet: 10, shoe: shoe([10, 12, 9, 1]))       // dealer Q A
        #expect(r.phase == .settled)
        #expect(r.outcomes[0].result == .lose)
        #expect(r.hands[0].cards.count == 2)
    }

    @Test func houseEdgeIsSmallOverManyRounds() {
        // Basic-strategy-ish player (stand on 17+, hit below 12, otherwise stand against 2-6): the
        // return should land a little under 100 %. Guards against payout bugs, not a strategy test.
        var g = SystemRandomNumberGenerator()
        var s = Shoe(using: &g)
        var staked = 0, back = 0
        for _ in 0..<40_000 {
            if s.needsShuffle || s.remaining < 30 { s = Shoe(using: &g) }
            var r = Round(bet: 10, shoe: s)
            if r.phase == .insurance { r.apply(.declineInsurance) }
            while case .playing(let i) = r.phase {
                let t = r.hands[i].total, up = r.dealerUp.value
                if t >= 17 || (t >= 12 && (2...6).contains(up) && up != 1) { r.apply(.stand) } else { r.apply(.hit) }
            }
            staked += r.totalStaked; back += r.totalReturned
            s = r.shoe
        }
        let rtp = Double(back) / Double(staked)
        #expect(rtp > 0.93 && rtp < 1.0, "return \(rtp)")
    }
}
