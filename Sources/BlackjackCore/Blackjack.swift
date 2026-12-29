import Foundation

// Blackjack rules. Pure logic: no rendering, no animation. The app animates the `events` a round
// emits, in order; the round itself is the only source of truth for cards and money.
//
// House rules (printed on the felt): six decks, dealer stands on all 17s, blackjack pays 3 to 2,
// double on any first two cards (also after a split), split up to four hands, split aces get one
// card each and cannot be re-split, dealer peeks for blackjack under an ace or ten, insurance pays
// 2 to 1, no surrender. Odd 3:2 payouts are rounded down to whole credits.

public struct Card: Hashable, Sendable, CustomStringConvertible {
    public enum Suit: Int, CaseIterable, Sendable { case spades, hearts, diamonds, clubs }
    public let rank: Int          // 1 = ace ... 11 = jack, 12 = queen, 13 = king
    public let suit: Suit

    public init(_ rank: Int, _ suit: Suit) {
        precondition((1...13).contains(rank))
        self.rank = rank; self.suit = suit
    }

    /// Ace counts 1 here; hands promote one ace to 11 when that doesn't bust.
    public var value: Int { min(rank, 10) }
    public var isAce: Bool { rank == 1 }

    public var description: String {
        let r = ["A", "2", "3", "4", "5", "6", "7", "8", "9", "10", "J", "Q", "K"][rank - 1]
        return r + ["♠", "♥", "♦", "♣"][suit.rawValue]
    }
}

/// A multi-deck shoe with a cut card. Reshuffles between rounds once the cut card has come out.
public struct Shoe: Sendable {
    public static let decks = 6
    public private(set) var cards: [Card]
    public private(set) var position = 0
    public let cutCard: Int
    private let stacked: Bool

    /// A freshly shuffled six-deck shoe, cut at about three quarters.
    public init<G: RandomNumberGenerator>(using rng: inout G) {
        var c: [Card] = []
        for _ in 0..<Self.decks { for s in Card.Suit.allCases { for r in 1...13 { c.append(Card(r, s)) } } }
        c.shuffle(using: &rng)
        cards = c
        cutCard = Int(Double(c.count) * 0.75) + Int.random(in: -8...8, using: &rng)
        stacked = false
    }

    /// A shoe dealt in exactly this order (tests and replays).
    public init(stacked order: [Card]) {
        cards = order
        cutCard = order.count
        stacked = true
    }

    public var needsShuffle: Bool { !stacked && position >= cutCard }
    public var remaining: Int { cards.count - position }

    public mutating func draw() -> Card {
        precondition(position < cards.count, "shoe exhausted")
        defer { position += 1 }
        return cards[position]
    }
}

public struct Hand: Sendable, Equatable {
    public internal(set) var cards: [Card] = []
    public internal(set) var bet: Int
    public internal(set) var doubled = false
    public internal(set) var fromSplit = false
    public internal(set) var stood = false

    public init(bet: Int, cards: [Card] = []) { self.bet = bet; self.cards = cards }

    /// Best total and whether an ace is being counted as 11.
    public var score: (total: Int, soft: Bool) {
        let hard = cards.reduce(0) { $0 + $1.value }
        if cards.contains(where: \.isAce) && hard + 10 <= 21 { return (hard + 10, true) }
        return (hard, false)
    }
    public var total: Int { score.total }
    public var isSoft: Bool { score.soft }
    public var isBust: Bool { total > 21 }
    /// Two-card 21 that didn't come from a split (a split 21 is just 21).
    public var isBlackjack: Bool { cards.count == 2 && total == 21 && !fromSplit }
    public var isSplitAces: Bool { fromSplit && cards.first?.isAce == true }
    public var isFinished: Bool { stood || isBust || total == 21 || (isSplitAces && cards.count == 2) || (doubled && cards.count >= 3) }
}

public enum Action: Hashable, Sendable { case hit, stand, double, split, takeInsurance, declineInsurance }

/// What happened, in order, for the presentation layer to animate.
public enum Event: Equatable, Sendable {
    case dealToPlayer(hand: Int, card: Card)
    case dealToDealer(card: Card, faceUp: Bool)
    case split(hand: Int, newHand: Int)
    case doubled(hand: Int)
    case revealHole(Card)
    case insurance(taken: Bool)
    case dealerPeekedBlackjack
    case settled
}

public struct Outcome: Equatable, Sendable {
    public enum Result: String, Sendable { case blackjack, win, push, lose, bust }
    public let hand: Int
    public let result: Result
    public let stake: Int
    /// Credits handed back for this hand, stake included (0 when lost).
    public let returned: Int
}

public struct Round: Sendable {
    public enum Phase: Equatable, Sendable { case insurance, playing(hand: Int), dealer, settled }

    public static let maxHands = 4

    public private(set) var shoe: Shoe
    public private(set) var hands: [Hand]
    public private(set) var dealer: [Card] = []
    public private(set) var phase: Phase = .dealer
    public private(set) var events: [Event] = []
    public private(set) var insuranceBet = 0
    public private(set) var outcomes: [Outcome] = []

    /// Deals the opening cards: player, dealer up, player, dealer hole.
    public init(bet: Int, shoe: Shoe) {
        precondition(bet > 0)
        self.shoe = shoe
        hands = [Hand(bet: bet)]
        dealPlayer(0); dealDealer(faceUp: true); dealPlayer(0); dealDealer(faceUp: false)

        if dealerUp.isAce && !hands[0].isBlackjack {
            phase = .insurance
        } else {
            peekOrPlay()
        }
    }

    public var dealerUp: Card { dealer[0] }
    public var dealerHand: Hand { Hand(bet: 0, cards: dealer) }
    /// Total stake on the table: hand bets (doubles included) plus insurance.
    public var totalStaked: Int { hands.reduce(0) { $0 + $1.bet } + insuranceBet }
    public var totalReturned: Int { outcomes.reduce(0) { $0 + $1.returned } + insuranceReturn }
    private var insuranceReturn = 0

    /// Extra credits the action would take from the wallet (double, split, insurance).
    public func cost(of action: Action) -> Int {
        guard case .playing(let i) = phase else { return action == .takeInsurance ? hands[0].bet / 2 : 0 }
        switch action {
        case .double, .split: return hands[i].bet
        default: return 0
        }
    }

    public var legalActions: Set<Action> {
        switch phase {
        case .insurance: return hands[0].bet >= 2 ? [.takeInsurance, .declineInsurance] : [.declineInsurance]
        case .playing(let i):
            let h = hands[i]
            var a: Set<Action> = [.hit, .stand]
            if h.cards.count == 2 && !h.isSplitAces { a.insert(.double) }
            if h.cards.count == 2, h.cards[0].value == h.cards[1].value, hands.count < Self.maxHands,
               !(h.isSplitAces) { a.insert(.split) }
            return a
        case .dealer, .settled: return []
        }
    }

    public mutating func apply(_ action: Action) {
        precondition(legalActions.contains(action), "illegal \(action) in \(phase)")
        switch action {
        case .takeInsurance, .declineInsurance:
            if action == .takeInsurance { insuranceBet = hands[0].bet / 2 }
            events.append(.insurance(taken: action == .takeInsurance))
            peekOrPlay()
        case .hit:
            guard case .playing(let i) = phase else { return }
            dealPlayer(i)
            advanceIfFinished()
        case .stand:
            guard case .playing(let i) = phase else { return }
            hands[i].stood = true
            advanceIfFinished()
        case .double:
            guard case .playing(let i) = phase else { return }
            hands[i].bet *= 2
            hands[i].doubled = true
            events.append(.doubled(hand: i))
            dealPlayer(i)
            hands[i].stood = true
            advanceIfFinished()
        case .split:
            guard case .playing(let i) = phase else { return }
            let second = hands[i].cards.removeLast()
            hands[i].fromSplit = true
            var other = Hand(bet: hands[i].bet, cards: [second])
            other.fromSplit = true
            hands.insert(other, at: i + 1)
            events.append(.split(hand: i, newHand: i + 1))
            dealPlayer(i)
            dealPlayer(i + 1)
            advanceIfFinished()
        }
    }

    // MARK: internals

    private mutating func dealPlayer(_ i: Int) {
        let c = shoe.draw()
        hands[i].cards.append(c)
        events.append(.dealToPlayer(hand: i, card: c))
    }

    private mutating func dealDealer(faceUp: Bool) {
        let c = shoe.draw()
        dealer.append(c)
        events.append(.dealToDealer(card: c, faceUp: faceUp))
    }

    /// The dealer checks for blackjack under an ace or ten before anyone plays.
    private mutating func peekOrPlay() {
        let dealerBJ = dealerHand.isBlackjack
        if dealerBJ && (dealerUp.isAce || dealerUp.value == 10) {
            events.append(.dealerPeekedBlackjack)
            events.append(.revealHole(dealer[1]))
            settle()
        } else if hands[0].isBlackjack {
            events.append(.revealHole(dealer[1]))
            settle()
        } else {
            phase = .playing(hand: 0)
            advanceIfFinished()
        }
    }

    /// Moves to the next unfinished hand, or to the dealer when every hand is done.
    private mutating func advanceIfFinished() {
        guard case .playing(var i) = phase else { return }
        while i < hands.count && hands[i].isFinished { i += 1 }
        if i < hands.count {
            phase = .playing(hand: i)
        } else {
            phase = .dealer
            playDealer()
        }
    }

    private mutating func playDealer() {
        events.append(.revealHole(dealer[1]))
        // the dealer only draws if some hand is still alive
        if hands.contains(where: { !$0.isBust }) {
            while dealerHand.total < 17 { dealDealer(faceUp: true) }   // stands on all 17s
        }
        settle()
    }

    private mutating func settle() {
        let d = dealerHand
        let dealerBJ = d.isBlackjack
        insuranceReturn = (insuranceBet > 0 && dealerBJ) ? insuranceBet * 3 : 0
        outcomes = hands.enumerated().map { i, h in
            let r: Outcome.Result
            var back = 0
            if h.isBust { r = .bust }
            else if h.isBlackjack && !dealerBJ { r = .blackjack; back = h.bet + h.bet * 3 / 2 }
            else if dealerBJ { r = h.isBlackjack ? .push : .lose; back = h.isBlackjack ? h.bet : 0 }
            else if d.isBust || h.total > d.total { r = .win; back = h.bet * 2 }
            else if h.total == d.total { r = .push; back = h.bet }
            else { r = .lose }
            return Outcome(hand: i, result: r, stake: h.bet, returned: back)
        }
        phase = .settled
        events.append(.settled)
    }
}
