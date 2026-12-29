import Foundation
import BlackjackCore

/// Punto banco baccarat, the standard casino game. Pure logic: no rendering.
///
/// - Eight decks, dealt from a shoe with a cut card about 14 cards from the end. The coup in progress
///   always finishes; the shoe is replaced before the next coup once the cut card has come out.
/// - Card values: ace 1, two to nine face value, ten and picture cards 0. A hand's total is the sum
///   of its card values modulo 10.
/// - The tableau is fixed (no player decisions): see `Baccarat.deal(from:)`.
/// - Payouts: player 1:1; banker 1:1 less 5 % commission on the win (winnings = stake × 95 / 100,
///   rounded down to whole credits); tie 8:1; player and banker bets push on a tie. Player pair /
///   banker pair 11:1 when that side's first two cards are the same rank (e.g. 10 and 10, not 10 and K).
public enum BaccaratBet: Hashable, CaseIterable, Sendable, CustomStringConvertible {
    case player, banker, tie, playerPair, bankerPair

    /// Winnings per credit staked when the bet wins, as printed on the felt ("1:1", "0.95:1", ...).
    public var odds: String {
        switch self {
        case .player: return "1:1"
        case .banker: return "0.95:1"
        case .tie: return "8:1"
        case .playerPair, .bankerPair: return "11:1"
        }
    }

    public var description: String {
        switch self {
        case .player: return "Player"
        case .banker: return "Banker"
        case .tie: return "Tie"
        case .playerPair: return "Player pair"
        case .bankerPair: return "Banker pair"
        }
    }
}

/// An eight-deck baccarat shoe with a cut card.
public struct BaccaratShoe: Sendable {
    public static let decks = 8
    public private(set) var cards: [Card]
    public private(set) var position = 0
    /// Index of the cut card: once `position` reaches it the shoe should be replaced between coups.
    public let cutCard: Int
    private let stacked: Bool

    /// A freshly shuffled eight-deck shoe (416 cards), the cut card 12 to 16 cards from the end.
    public init<G: RandomNumberGenerator>(using rng: inout G) {
        var c: [Card] = []
        c.reserveCapacity(52 * Self.decks)
        for _ in 0..<Self.decks { for s in Card.Suit.allCases { for r in 1...13 { c.append(Card(r, s)) } } }
        c.shuffle(using: &rng)
        cards = c
        cutCard = c.count - Int.random(in: 12...16, using: &rng)
        stacked = false
    }

    /// A shoe dealt in exactly this order (tests and replays). It never asks to be shuffled.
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

public enum BaccaratWinner: Sendable, Equatable { case player, banker, tie }

/// One complete coup: both hands as dealt.
public struct Coup: Sendable, Equatable {
    /// In dealing order: P1, P2, (P3).
    public let player: [Card]
    /// In dealing order: B1, B2, (B3).
    public let banker: [Card]
    /// Dealing order for animation: P1, B1, P2, B2, then the player's third card, then the banker's third card.
    public let order: [(isPlayer: Bool, card: Card)]

    public init(player: [Card], banker: [Card]) {
        precondition((2...3).contains(player.count) && (2...3).contains(banker.count))
        self.player = player
        self.banker = banker
        var o: [(isPlayer: Bool, card: Card)] = [(true, player[0]), (false, banker[0]), (true, player[1]), (false, banker[1])]
        if player.count == 3 { o.append((true, player[2])) }
        if banker.count == 3 { o.append((false, banker[2])) }
        order = o
    }

    public var playerTotal: Int { Baccarat.total(player) }
    public var bankerTotal: Int { Baccarat.total(banker) }

    public var winner: BaccaratWinner {
        let p = playerTotal, b = bankerTotal
        return p > b ? .player : b > p ? .banker : .tie
    }

    /// Either side has 8 or 9 on its first two cards (then nobody draws).
    public var isNatural: Bool {
        Baccarat.total(Array(player.prefix(2))) >= 8 || Baccarat.total(Array(banker.prefix(2))) >= 8
    }

    public var isPlayerPair: Bool { player[0].rank == player[1].rank }
    public var isBankerPair: Bool { banker[0].rank == banker[1].rank }

    public static func == (a: Coup, b: Coup) -> Bool { a.player == b.player && a.banker == b.banker }
}

public enum Baccarat {
    public static let tableMax = 10_000

    /// Ace 1, two to nine face value, ten / jack / queen / king 0.
    public static func value(_ c: Card) -> Int { c.rank >= 10 ? 0 : c.rank }

    /// Sum of the card values modulo 10.
    public static func total(_ cards: [Card]) -> Int { cards.reduce(0) { $0 + value($1) } % 10 }

    /// Does the banker draw, given the banker's two-card total and the player's third card
    /// (nil when the player stood)? The standard tableau:
    ///
    /// - Player stood: banker draws on 0-5, stands on 6-7.
    /// - Player drew a third card worth `p`:
    ///   banker 0-2 draws; 3 draws unless `p` is 8; 4 draws on `p` 2-7; 5 draws on `p` 4-7;
    ///   6 draws on `p` 6-7; 7 stands.
    /// (Naturals are handled before this is consulted.)
    public static func bankerDraws(bankerTotal b: Int, playerThird: Card?) -> Bool {
        guard let third = playerThird else { return b <= 5 }
        let p = value(third)
        switch b {
        case 0...2: return true
        case 3: return p != 8
        case 4: return (2...7).contains(p)
        case 5: return (4...7).contains(p)
        case 6: return (6...7).contains(p)
        default: return false
        }
    }

    /// Deals one coup: P1, B1, P2, B2. If either side has a natural (8 or 9) both stand. Otherwise
    /// the player draws a third card on 0-5 and stands on 6-7, then the banker acts by
    /// `bankerDraws(bankerTotal:playerThird:)`.
    public static func deal(from shoe: inout BaccaratShoe) -> Coup {
        var p = [shoe.draw()]
        var b = [shoe.draw()]
        p.append(shoe.draw())
        b.append(shoe.draw())
        let pt = total(p), bt = total(b)
        if pt >= 8 || bt >= 8 { return Coup(player: p, banker: b) }
        var third: Card? = nil
        if pt <= 5 {
            let c = shoe.draw()
            p.append(c)
            third = c
        }
        if bankerDraws(bankerTotal: bt, playerThird: third) { b.append(shoe.draw()) }
        return Coup(player: p, banker: b)
    }

    public struct Settlement: Sendable, Equatable {
        public let bet: BaccaratBet
        public let stake: Int
        /// Credits handed back to the player, stake included: 0 = lost, `stake` = push.
        public let returned: Int

        public init(bet: BaccaratBet, stake: Int, returned: Int) {
            self.bet = bet; self.stake = stake; self.returned = returned
        }
    }

    /// Credits returned for one bet on this coup (stake included; 0 = lost).
    public static func returned(_ bet: BaccaratBet, stake: Int, _ coup: Coup) -> Int {
        let w = coup.winner
        switch bet {
        case .player:
            return w == .player ? 2 * stake : w == .tie ? stake : 0
        case .banker:
            return w == .banker ? stake + stake * 95 / 100 : w == .tie ? stake : 0
        case .tie:
            return w == .tie ? 9 * stake : 0
        case .playerPair:
            return coup.isPlayerPair ? 12 * stake : 0
        case .bankerPair:
            return coup.isBankerPair ? 12 * stake : 0
        }
    }

    /// Settles every bet with a positive stake, in `BaccaratBet.allCases` order.
    public static func settle(_ bets: [BaccaratBet: Int], _ coup: Coup) -> [Settlement] {
        BaccaratBet.allCases.compactMap { bet in
            guard let stake = bets[bet], stake > 0 else { return nil }
            return Settlement(bet: bet, stake: stake, returned: returned(bet, stake: stake, coup))
        }
    }
}
