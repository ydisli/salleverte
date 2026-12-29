import Foundation

/// The best play for every hand against the dealer's card, for this table's rules: six decks, dealer stands on
/// all 17s, double on any two cards and after a split, no surrender. The tests check it against the expected value
/// of every alternative.
public enum BasicStrategy {
    public static func advice(hand: Hand, dealerUp: Card, legal: Set<Action>) -> Action {
        let up = dealerUp.isAce ? 11 : dealerUp.value
        if legal.contains(.takeInsurance) || legal.contains(.declineInsurance) { return .declineInsurance }
        if legal.contains(.split), hand.cards.count == 2, splits(hand.cards[0].value, up) { return .split }
        let (total, soft) = hand.score
        let double = legal.contains(.double)
        if soft {
            switch total {
            case ...12: return .hit                       // two aces that cannot be split again
            case 13, 14: return double && (5...6).contains(up) ? .double : .hit
            case 15, 16: return double && (4...6).contains(up) ? .double : .hit
            case 17: return double && (3...6).contains(up) ? .double : .hit
            case 18:
                if double && (3...6).contains(up) { return .double }
                return up <= 8 ? .stand : .hit
            default: return .stand
            }
        }
        switch total {
        case ...8: return .hit
        case 9: return double && (3...6).contains(up) ? .double : .hit
        case 10: return double && up <= 9 ? .double : .hit
        case 11: return double && up <= 10 ? .double : .hit
        case 12: return (4...6).contains(up) ? .stand : .hit
        case 13...16: return up <= 6 ? .stand : .hit
        default: return .stand
        }
    }

    static func splits(_ v: Int, _ up: Int) -> Bool {
        switch v {
        case 1, 8: true
        case 2, 3, 7: up <= 7
        case 4: up == 5 || up == 6
        case 6: up <= 6
        case 9: up <= 9 && up != 7
        default: false
        }
    }
}
