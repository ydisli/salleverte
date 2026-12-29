import BlackjackCore

// MARK: - Casino War

/// Casino War, as dealt in most casinos (six decks).
/// - One card each, aces high. Higher card wins even money; lower loses.
/// - On a tie the player either surrenders half the bet or goes to war: raises an amount equal to the
///   bet, the dealer burns three cards and deals one more to each. If the player's war card is equal
///   or higher, the raise wins even money and the original bet pushes; otherwise both lose.
/// - The optional Tie bet pays 10 to 1 on the first two cards tying.
/// With an infinite deck and always going to war the house edge is 5/169 ≈ 2.96 %.
public struct CasinoWarRound: Sendable {
    public enum Stage: Sendable { case tied, done }
    public static let tableMax = 5_000
    public static let tiePays = 10

    public let bet: Int, tieBet: Int
    public let player: Card, dealer: Card
    public let burn: [Card]
    public let warPlayer: Card, warDealer: Card
    public private(set) var raise = 0
    public private(set) var surrendered = false
    public private(set) var wentToWar = false

    /// Deck order: player, dealer, three burns, player's war card, dealer's war card.
    public init(bet: Int, tieBet: Int, deck: [Card]) {
        precondition(deck.count >= 7)
        self.bet = bet; self.tieBet = tieBet
        player = deck[0]; dealer = deck[1]
        burn = Array(deck[2..<5])
        warPlayer = deck[5]; warDealer = deck[6]
    }

    public static func value(_ c: Card) -> Int { c.rank == 1 ? 14 : c.rank }
    public var isTie: Bool { Self.value(player) == Self.value(dealer) }
    public var stage: Stage { isTie && !wentToWar && !surrendered ? .tied : .done }

    public mutating func goToWar() { guard stage == .tied else { return }; wentToWar = true; raise = bet }
    public mutating func surrender() { guard stage == .tied else { return }; surrendered = true }

    public func settle() -> [BetOutcome] {
        var out: [BetOutcome] = []
        if tieBet > 0 { out.append(BetOutcome("tie", stake: tieBet, returned: isTie ? tieBet * (Self.tiePays + 1) : 0)) }
        let p = Self.value(player), d = Self.value(dealer)
        if p > d { out.append(BetOutcome("bet", stake: bet, returned: bet * 2)) }
        else if p < d { out.append(BetOutcome("bet", stake: bet, returned: 0)) }
        else if surrendered { out.append(BetOutcome("bet", stake: bet, returned: bet / 2)) }
        else if wentToWar {
            let won = Self.value(warPlayer) >= Self.value(warDealer)
            out.append(BetOutcome("bet", stake: bet, returned: won ? bet : 0))
            out.append(BetOutcome("war", stake: raise, returned: won ? raise * 2 : 0))
        }
        return out
    }

    /// Expected return per unit bet with an infinite deck, always going to war (no Tie bet).
    public static func infiniteDeckReturn() -> Double {
        var ev = 0.0
        for p in 2...14 { for d in 2...14 {
            if p > d { ev += 1 } else if p < d { ev -= 1 } else {
                var war = 0.0
                for wp in 2...14 { for wd in 2...14 { war += wp >= wd ? 1 : -2 } }   // +1 on the raise, or -1 on each bet
                ev += war / 169
            }
        } }
        return ev / 169
    }
}

// MARK: - Mississippi Stud

/// Mississippi Stud: an Ante, two cards to the player and three community cards turned one at a time.
/// Before each community card the player bets 1, 2 or 3 times the ante (3rd, 4th and 5th street) or
/// folds, losing what is on the table. The final five-card hand pays every bet at the same odds:
/// royal 500, straight flush 100, four of a kind 40, full house 10, flush 6, straight 4, three of a
/// kind 3, two pair 2, jacks or better 1, a pair of sixes to tens pushes, anything else loses.
public struct MississippiRound: Sendable {
    public enum Street: Int, Sendable { case third, fourth, fifth, done }
    public static let tableMax = 1_000      // the ante; street bets go up to three times it
    public static let streets = ["3rd", "4th", "5th"]

    public let ante: Int
    public let player: [Card], community: [Card]
    public private(set) var bets: [Int] = []
    public private(set) var folded = false

    /// Deck order: the player's two cards, then the three community cards.
    public init(ante: Int, deck: [Card]) {
        precondition(deck.count >= 5)
        self.ante = ante
        player = Array(deck[0..<2]); community = Array(deck[2..<5])
    }

    public var street: Street { folded ? .done : Street(rawValue: bets.count)! }
    /// Community cards face up so far (one more after each street bet).
    public var communityShown: Int { bets.count }
    public var wagered: Int { ante + bets.reduce(0, +) }

    public mutating func bet(_ times: Int) {
        guard street != .done, (1...3).contains(times) else { return }
        bets.append(ante * times)
    }
    public mutating func fold() { guard street != .done else { return }; folded = true }

    public var hand: PokerHand { PokerHand(five: player + community) }

    /// Pays n to 1; 0 is a push; nil loses.
    public static func pays(_ h: PokerHand) -> Int? {
        if h.isRoyal { return 500 }
        switch h.category {
        case .straightFlush: return 100
        case .fourOfAKind: return 40
        case .fullHouse: return 10
        case .flush: return 6
        case .straight: return 4
        case .threeOfAKind: return 3
        case .twoPair: return 2
        case .pair: return h.kickers[0] >= 11 ? 1 : h.kickers[0] >= 6 ? 0 : nil
        default: return nil
        }
    }

    public func settle() -> [BetOutcome] {
        let stakes = [("ante", ante)] + bets.enumerated().map { (Self.streets[$0.offset], $0.element) }
        if folded { return stakes.map { BetOutcome($0.0, stake: $0.1, returned: 0) } }
        guard let p = Self.pays(hand) else { return stakes.map { BetOutcome($0.0, stake: $0.1, returned: 0) } }
        return stakes.map { BetOutcome($0.0, stake: $0.1, returned: $0.1 * (p + 1)) }
    }
}
