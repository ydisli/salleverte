import BlackjackCore

// MARK: - Ultimate Texas Hold'em

/// Ultimate Texas Hold'em, the standard rules.
/// - Ante and Blind (equal) are required; Trips is optional. Player and dealer get two cards, five
///   community cards are dealt face down.
/// - Before the flop the player checks or bets 3× or 4× the ante (Play). After the flop, if still
///   unbet, checks or bets 2×. After the river, if still unbet, bets 1× or folds.
/// - Showdown: best five of seven each. The dealer qualifies with a pair or better; if not, the Ante
///   pushes. Player wins: Play pays 1:1, Ante 1:1 (if qualified), Blind pays its table on a straight or
///   better and pushes below. Dealer wins: Ante, Blind and Play lose. Equal hands push all three.
/// - Folding loses Ante and Blind. Trips is paid on the player's own hand, fold or not.
public struct UTHRound: Sendable {
    public enum Street: Int, Sendable { case preflop, flop, river, showdown }
    public static let tableMax = 5_000
    /// Blind pays (to 1); a flush pays 3 to 2.
    public static func blindPays(_ h: PokerHand) -> (num: Int, den: Int)? {
        if h.isRoyal { return (500, 1) }
        switch h.category {
        case .straightFlush: return (50, 1)
        case .fourOfAKind: return (10, 1)
        case .fullHouse: return (3, 1)
        case .flush: return (3, 2)
        case .straight: return (1, 1)
        default: return nil
        }
    }
    public static func tripsPays(_ h: PokerHand) -> Int? {
        if h.isRoyal { return 50 }
        switch h.category {
        case .straightFlush: return 40
        case .fourOfAKind: return 30
        case .fullHouse: return 8
        case .flush: return 6
        case .straight: return 5
        case .threeOfAKind: return 3
        default: return nil
        }
    }

    public let ante: Int, trips: Int
    public var blind: Int { ante }
    public let player: [Card], dealer: [Card], board: [Card]
    public private(set) var street: Street = .preflop
    public private(set) var play = 0
    public private(set) var folded = false

    /// Deck order: player 2, dealer 2, board 5.
    public init(ante: Int, trips: Int, deck: [Card]) {
        precondition(deck.count >= 9 && ante > 0 && trips >= 0)
        self.ante = ante; self.trips = trips
        player = Array(deck[0..<2]); dealer = Array(deck[2..<4]); board = Array(deck[4..<9])
    }

    /// Community cards showing.
    public var boardShown: Int { [0, 3, 5, 5][street.rawValue] }
    /// Play multiples allowed now (empty once the play bet is made or the hand is over).
    public var betOptions: [Int] {
        guard play == 0, !folded else { return [] }
        switch street {
        case .preflop: return [4, 3]
        case .flop: return [2]
        case .river: return [1]
        case .showdown: return []
        }
    }
    public var canCheck: Bool { play == 0 && !folded && (street == .preflop || street == .flop) }
    public var canFold: Bool { play == 0 && !folded && street == .river }

    public mutating func bet(_ multiple: Int) {
        precondition(betOptions.contains(multiple))
        play = ante * multiple
        street = .showdown
    }
    public mutating func check() {
        precondition(canCheck)
        street = street == .preflop ? .flop : .river
    }
    public mutating func fold() {
        precondition(canFold)
        folded = true
        street = .showdown
    }

    public var playerHand: PokerHand { PokerHand.best(player + board) }
    public var dealerHand: PokerHand { PokerHand.best(dealer + board) }
    public var dealerQualifies: Bool { dealerHand.category >= .pair }

    public func settle() -> [BetOutcome] {
        precondition(street == .showdown)
        var out: [BetOutcome] = []
        let p = playerHand
        if trips > 0 { out.append(BetOutcome("trips", stake: trips, returned: Self.tripsPays(p).map { trips * ($0 + 1) } ?? 0)) }
        if folded {
            out.append(BetOutcome("ante", stake: ante, returned: 0))
            out.append(BetOutcome("blind", stake: blind, returned: 0))
            return out
        }
        let d = dealerHand
        if p > d {
            out.append(BetOutcome("ante", stake: ante, returned: dealerQualifies ? ante * 2 : ante))
            let bp = Self.blindPays(p)
            out.append(BetOutcome("blind", stake: blind, returned: bp.map { blind + blind * $0.num / $0.den } ?? blind))
            out.append(BetOutcome("play", stake: play, returned: play * 2))
        } else if p < d {
            out.append(BetOutcome("ante", stake: ante, returned: dealerQualifies ? 0 : ante))
            out.append(BetOutcome("blind", stake: blind, returned: 0))
            out.append(BetOutcome("play", stake: play, returned: 0))
        } else {
            out += [BetOutcome("ante", stake: ante, returned: ante), BetOutcome("blind", stake: blind, returned: blind), BetOutcome("play", stake: play, returned: play)]
        }
        return out
    }
}

// MARK: - Caribbean Stud

/// Caribbean Stud Poker. Ante; five cards each, one dealer card face up. The player folds (losing the
/// ante) or calls with twice the ante. The dealer qualifies with ace-king high or better. Not
/// qualified: ante pays 1:1, call pushes. Qualified: the higher hand wins; player higher pays the
/// ante 1:1 and the call on the bonus table, dealer higher takes both, equal hands push.
public struct CaribbeanRound: Sendable {
    public static let tableMax = 2_500
    public static func callPays(_ h: PokerHand) -> Int {
        if h.isRoyal { return 100 }
        switch h.category {
        case .straightFlush: return 50
        case .fourOfAKind: return 20
        case .fullHouse: return 7
        case .flush: return 5
        case .straight: return 4
        case .threeOfAKind: return 3
        case .twoPair: return 2
        default: return 1
        }
    }

    public let ante: Int
    public let player: [Card], dealer: [Card]
    public private(set) var call = 0
    public private(set) var folded = false
    public var isDecided: Bool { call > 0 || folded }

    /// Deck order: player 5, dealer 5 (the dealer's first card is the one shown).
    public init(ante: Int, deck: [Card]) {
        precondition(deck.count >= 10 && ante > 0)
        self.ante = ante
        player = Array(deck[0..<5]); dealer = Array(deck[5..<10])
    }

    public mutating func callHand() { precondition(!isDecided); call = ante * 2 }
    public mutating func fold() { precondition(!isDecided); folded = true }

    public var playerHand: PokerHand { PokerHand(five: player) }
    public var dealerHand: PokerHand { PokerHand(five: dealer) }
    /// Ace-king or better.
    public var dealerQualifies: Bool {
        let h = dealerHand
        return h.category > .highCard || (h.kickers[0] == 14 && h.kickers[1] == 13)
    }

    public func settle() -> [BetOutcome] {
        precondition(isDecided)
        if folded { return [BetOutcome("ante", stake: ante, returned: 0)] }
        if !dealerQualifies { return [BetOutcome("ante", stake: ante, returned: ante * 2), BetOutcome("call", stake: call, returned: call)] }
        let p = playerHand, d = dealerHand
        if p > d { return [BetOutcome("ante", stake: ante, returned: ante * 2), BetOutcome("call", stake: call, returned: call * (1 + Self.callPays(p)))] }
        if p < d { return [BetOutcome("ante", stake: ante, returned: 0), BetOutcome("call", stake: call, returned: 0)] }
        return [BetOutcome("ante", stake: ante, returned: ante), BetOutcome("call", stake: call, returned: call)]
    }
}

// MARK: - Let It Ride

/// Let It Ride. Three equal bets (1, 2 and $). Three cards to the player, two community cards face
/// down. After seeing the three cards the player may take back bet 1; after the first community card,
/// bet 2. The $ bet always rides. Every bet still up is paid on the final five-card hand: tens or
/// better 1:1, two pair 2:1, trips 3:1, straight 5:1, flush 8:1, full house 11:1, quads 50:1,
/// straight flush 200:1, royal 1000:1. Anything less loses.
public struct LetItRideRound: Sendable {
    public enum Stage: Int, Sendable { case first, second, done }
    public static let tableMax = 1_000
    public static func pays(_ h: PokerHand) -> Int? {
        if h.isRoyal { return 1000 }
        switch h.category {
        case .straightFlush: return 200
        case .fourOfAKind: return 50
        case .fullHouse: return 11
        case .flush: return 8
        case .straight: return 5
        case .threeOfAKind: return 3
        case .twoPair: return 2
        case .pair: return h.kickers[0] >= 10 ? 1 : nil
        default: return nil
        }
    }

    public let unit: Int
    public let player: [Card], community: [Card]
    public private(set) var stage: Stage = .first
    public private(set) var up = [true, true, true]

    /// Deck order: player 3, community 2.
    public init(unit: Int, deck: [Card]) {
        precondition(deck.count >= 5 && unit > 0)
        self.unit = unit
        player = Array(deck[0..<3]); community = Array(deck[3..<5])
    }

    public var communityShown: Int { stage.rawValue }
    public var staked: Int { up.filter { $0 }.count * unit }

    /// Take back the bet for this stage, or let it ride.
    public mutating func decide(pull: Bool) {
        precondition(stage != .done)
        if pull { up[stage.rawValue] = false }
        stage = Stage(rawValue: stage.rawValue + 1)!
    }

    public var hand: PokerHand { PokerHand(five: player + community) }

    public func settle() -> [BetOutcome] {
        precondition(stage == .done)
        let m = Self.pays(hand)
        return ["1", "2", "$"].enumerated().compactMap { k, name in
            up[k] ? BetOutcome(name, stake: unit, returned: m.map { unit * ($0 + 1) } ?? 0) : nil
        }
    }
}
