import SwiftUI
#if os(iOS)
import GameController
#endif
import VideoSlotCore

extension Notification.Name { static let toggleRules = Notification.Name("toggleRules"); static let toLobby = Notification.Name("toLobby") }

/// How a game is played, what it pays, and its keys: one card, opened with "?" at every table and machine.
struct Rules {
    var how: [String]
    var pays: [(String, String)] = []
    var keys: [(String, String)]

    private static let betting = [("Click", "bet the chosen chip"), ("Right-click", "take it off"), ("1 to 6", "choose the chip"), ("R", "same bets again"), ("X", "clear the table")]

    static func of(_ id: String) -> Rules {
        switch id {
        case "roulette":
            Rules(how: ["One zero. Chips go on numbers, on the lines between them, and on the boxes outside.",
                        "La Partage: when zero comes up, even-money bets lose only half.",
                        "The racetrack below the layout takes the French call bets. \(UI.touch ? "Tap" : "Click") a number for it and two neighbours on each side of the wheel, or a sector: Voisins du zéro (nine chips), Orphelins (five), Tiers (six), Zéro (four)."],
                  pays: [("Number", "35 to 1"), ("Two numbers", "17 to 1"), ("Three", "11 to 1"), ("Four", "8 to 1"), ("Six", "5 to 1"), ("Dozen, column", "2 to 1"), ("Red, even, 1 to 18", "1 to 1")],
                  keys: [("Space", "spin")] + betting + [("Backspace", "undo"), ("C", "change the view")])
        case "blackjack":
            Rules(how: ["Come closer to 21 than the dealer without going over. Six decks; the dealer stands on every 17.",
                        "Double on any first two cards, also after a split. Split pairs up to four hands; split aces get one card each.",
                        "Insurance costs half the bet and pays 2 to 1 if the dealer has blackjack.",
                        "Advice shows the best play for your hand, worked out for these rules."],
                  pays: [("Blackjack", "3 to 2"), ("Win", "1 to 1"), ("Insurance", "2 to 1")],
                  keys: [("Space", "deal"), ("H", "hit"), ("S", "stand"), ("D", "double"), ("P", "split"), ("I, N", "insurance, none"), ("T", "advice"), ("1 to 6", "choose the chip"), ("R", "same bet again"), ("X", "clear")])
        case "craps":
            Rules(how: ["The first roll: 7 or 11 wins the pass line, 2, 3 or 12 loses, anything else becomes the point.",
                        "Then the point must come again before a 7. Come bets work the same way from any roll.",
                        "Odds behind the pass line are paid at true odds, up to three, four or five times the bet."],
                  pays: [("Pass, come, field", "1 to 1"), ("Field on 2, 12", "2, 3 to 1"), ("Place 4, 10", "9 to 5"), ("Place 5, 9", "7 to 5"), ("Place 6, 8", "7 to 6"), ("Hard 4, 10", "7 to 1"), ("Hard 6, 8", "9 to 1"), ("Any seven", "4 to 1"), ("Any craps", "7 to 1")],
                  keys: [("Space", "roll"), ("O", "odds on the pass line"), ("Shift-click", "odds on a come number"), ("Click", "bet the chosen chip"), ("Right-click", "take it down"), ("1 to 6", "choose the chip"), ("X", "clear")])
        case "sicbo":
            Rules(how: ["Three dice are turned in the cage. Bet on their total, on single numbers, pairs or triples.",
                        "Small is 4 to 10, big is 11 to 17. Small, big, odd and even lose to any triple."],
                  pays: [("Small, big, odd, even", "1 to 1"), ("Total 4 or 17", "60 to 1"), ("Total 10 or 11", "6 to 1"), ("Two given numbers", "5 to 1"), ("Given double", "10 to 1"), ("Any triple", "30 to 1"), ("Given triple", "180 to 1")],
                  keys: [("Space", "turn the cage"), ("S, B", "small, big"), ("D", "double every bet")] + betting)
        case "bigsix":
            Rules(how: ["Bet on the symbol you think the leather will stop on. Fifty-four segments; the number is also what it pays."],
                  pays: [("1, 2, 5, 10, 20", "that many to 1"), ("Joker, star", "45 to 1")], keys: [("Space", "spin")] + betting)
        case "baccarat":
            Rules(how: ["Two hands are dealt, player and banker. Bet on the one that ends closer to nine, or on a tie.",
                        "Tens and pictures count nothing, and only the last digit of a total counts. The third card follows fixed rules.",
                        "A tie returns bets on player and banker."],
                  pays: [("Player", "1 to 1"), ("Banker", "19 to 20"), ("Tie", "8 to 1"), ("Pair", "11 to 1")], keys: [("Space", "deal"), ("P, B, T", "player, banker, tie")] + betting)
        case "threecard":
            Rules(how: ["Three cards each. After seeing yours, play for a second bet equal to the ante, or fold.",
                        "The dealer needs queen high. Without it the ante wins and the play bet comes back.",
                        "Pair Plus is a separate bet on your own three cards."],
                  pays: [("Ante and play", "1 to 1"), ("Ante bonus: straight", "1 to 1"), ("Ante bonus: three of a kind", "4 to 1"), ("Ante bonus: straight flush", "5 to 1"), ("Pair Plus: pair", "1 to 1"), ("Pair Plus: flush", "4 to 1"), ("Pair Plus: straight", "6 to 1"), ("Pair Plus: three of a kind", "30 to 1"), ("Pair Plus: straight flush", "40 to 1")],
                  keys: [("Space", "deal, then play"), ("F", "fold"), ("A, P", "ante, Pair Plus"), ("T", "advice")] + betting)
        case "uth":
            Rules(how: ["Two cards each and five on the table, as in hold'em, but only against the dealer. Ante and Blind are equal.",
                        "Raise once: three or four times the ante before the flop, twice after it, once at the end, or fold there.",
                        "The dealer needs a pair, or the ante comes back. The Blind pays on a straight or better."],
                  pays: [("Blind: royal flush", "500 to 1"), ("Straight flush", "50 to 1"), ("Four of a kind", "10 to 1"), ("Full house", "3 to 1"), ("Flush", "3 to 2"), ("Straight", "1 to 1")],
                  keys: [("Space", "deal"), ("4, 3, 2, 1", "raise that many times"), ("C", "check"), ("F", "fold"), ("T", "advice")] + betting)
        case "caribbean":
            Rules(how: ["Five cards each, one of the dealer's face up. Call with twice the ante, or fold.",
                        "The dealer needs ace-king. Without it the ante wins and the call comes back."],
                  pays: [("Royal flush", "100 to 1"), ("Straight flush", "50 to 1"), ("Four of a kind", "20 to 1"), ("Full house", "7 to 1"), ("Flush", "5 to 1"), ("Straight", "4 to 1"), ("Three of a kind", "3 to 1"), ("Two pair", "2 to 1")],
                  keys: [("Space", "deal"), ("C", "call"), ("F", "fold"), ("T", "advice")] + betting)
        case "letitride":
            Rules(how: ["Three equal bets on your three cards and two shared ones. Take the first bet back, or let it stand; then a card is turned and the second can come back too.",
                        "There is no dealer's hand to beat: tens or better pay."],
                  pays: [("Royal flush", "\(1_000.formatted()) to 1"), ("Straight flush", "200 to 1"), ("Four of a kind", "50 to 1"), ("Full house", "11 to 1"), ("Flush", "8 to 1"), ("Straight", "5 to 1"), ("Three of a kind", "3 to 1"), ("Two pair", "2 to 1"), ("Tens or better", "1 to 1")],
                  keys: [("Space", "deal"), ("L", "let it stand"), ("B", "take the bet back"), ("T", "advice")] + betting)
        case "dragontiger":
            Rules(how: ["One card to the dragon, one to the tiger. The higher wins; aces are low.", "On a tie, dragon and tiger bets lose half."],
                  pays: [("Dragon, tiger", "1 to 1"), ("Tie", "8 to 1"), ("Tie in the same suit", "50 to 1")], keys: [("Space", "deal")] + betting)
        case "war":
            Rules(how: ["One card each, aces high. The higher card wins.", "On a tie, give up half the bet or go to war: match it, and an equal or higher second card wins."],
                  pays: [("Higher card", "1 to 1"), ("Tie bet", "10 to 1")], keys: [("Space", "deal"), ("W", "go to war"), ("S", "surrender"), ("T", "advice")] + betting)
        case "mississippi":
            Rules(how: ["Two cards and three to come. Before each one, bet one, two or three times the ante, or fold.", "Every bet is paid by the final hand. A pair of sixes to tens returns the bets."],
                  pays: [("Royal flush", "500 to 1"), ("Straight flush", "100 to 1"), ("Four of a kind", "40 to 1"), ("Full house", "10 to 1"), ("Flush", "6 to 1"), ("Straight", "4 to 1"), ("Three of a kind", "3 to 1"), ("Two pair", "2 to 1"), ("Jacks or better", "1 to 1")],
                  keys: [("Space", "deal"), ("1, 2, 3", "bet that many times"), ("F", "fold"), ("T", "advice")] + betting)
        case "holdem":
            Rules(how: ["No limit, blinds of 5 and 10, five opponents. Sitting down takes \(1_000.formatted()) of your credits; standing up between hands gives back what is in front of you.",
                        "The best five of your two cards and the five on the table win."],
                  keys: [("F", "fold"), ("C, Space", "check or call"), ("R", "raise"), ("[ ]", "less, more"), ("H, P", "half pot, pot"), ("A", "all in"), ("Space", "next hand")])
        case "keno":
            Rules(how: ["Mark up to ten of the eighty numbers. Twenty balls are drawn; the screen shows what each catch pays."],
                  keys: [("Space", "play"), ("Click", "mark a number"), ("Q", "quick pick"), ("X", "erase"), ("+ −", "bet")])
        case "drumpoker":
            Rules(how: ["Pull once, hold the cards you want, pull again. The second pull costs nothing. The pay table is on the front of the machine."],
                  keys: [("Space", "pull the lever"), ("1 to 5", "hold a drum"), ("T", "best hold"), ("B", "add a coin")])
        default:
            if let g = VideoSlotGame.all.first(where: { $0.id == id }) {
                Rules(how: ["Five reels and \(g.lines) lines, all of them in play. " + g.feature, UI.touch ? "The machine's own key shows what every symbol pays." : "The machine's own key, or P, shows what every symbol pays."],
                      keys: [("Space", "spin"), ("+ −", "bet"), ("M", "highest bet"), ("A", "25 spins by themselves, or stop"), ("P", "pays")])
            } else if Machines.exists(id), Machines.cabinet(id).kind == "reels" {
                Rules(how: ["Put in your coins and pull the lever. The pay table is on the front of the machine."],
                      keys: [("Space", "pull the lever"), ("1 to 5", "choose the coin"), ("B", "add a coin"), ("M", "all the coins")])
            } else {
                Rules(how: ["Five cards are dealt. Hold the ones you want and draw the rest once. The screen shows what each hand pays.", "Best hold works out every possible draw and holds the cards of the strongest."],
                      keys: [("Space", "deal, draw"), ("1 to 5", "hold a card"), ("T", "best hold"), ("B", "add a coin"), ("M", "five coins"), ("C", "change the coin")])
            }
        }
    }
}

extension Rules {
    /// The same card for fingers: what to touch, instead of the keys.
    static func touch(_ id: String) -> [(String, String)] {
        let betting = [("Tap", "bet the chosen chip; slide to aim, lift to place it"), ("Take off", "then tap a bet to lift it")]
        switch id {
        case "holdem": return [("Buttons", "bottom right, when it is your turn"), ("Lobby", "stands you up, between hands")]
        case "keno": return [("Tap a number", "marks it"), ("The keys", "quick pick, erase, bet, play")]
        case "blackjack": return [("Tap the circle", "bets the chosen chip"), ("Take off", "then tap the bet to lift it")]
        case "craps": return betting + [("Odds", "adds a chip behind every line and come bet")]
        case "drumpoker": return [("Lever or drums", "pull"), ("The round keys", "hold a drum")]
        case let id where Machines.exists(id) && Machines.cabinet(id).kind == "reels": return [("Lever or reels", "pull"), ("The coins", "listed beside the machine")]
        case let id where VideoSlotGame.all.contains { $0.id == id }: return [("The keys", "pays, bet, highest bet, spin"), ("The screen", "spins too")]
        case let id where Machines.exists(id): return [("Tap a card", "holds it"), ("The keys", "hold, deal and draw"), ("The pay table", "a column plays that many coins")]
        default: return betting
        }
    }
}

struct RulesCard: View {
    let title: String
    let rules: Rules
    var touch: [(String, String)] = []
    /// Whether an iPad has a keyboard joined to it.
    private static var keyboard: Bool {
        #if os(iOS)
        GCKeyboard.coalesced != nil
        #else
        !UI.touch
        #endif
    }
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(UI.font(20, .medium))
                Spacer()
                HUDStyle.button("Close", action: close)
            }
            // a long card scrolls where the window is too low for it
            ViewThatFits(in: .vertical) { text; ScrollView { text } }
        }
        .font(UI.font(14)).lineSpacing(2)
        .foregroundStyle(UI.ink)
        .padding(24)
        .frame(width: 400, alignment: .leading)
        .background(UI.solid, in: RoundedRectangle(cornerRadius: UI.radius))
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(rules.how, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            }
            if !rules.pays.isEmpty { list("Pays", rules.pays, keyFirst: false) }
            if UI.touch { list("Playing", touch, keyFirst: true) }
            if !UI.touch || Self.keyboard { list("Keys", rules.keys + [("Esc", "back to the lobby")], keyFirst: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func list(_ heading: String, _ rows: [(String, String)], keyFirst: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(heading).font(UI.font(14, .semibold)).padding(.bottom, 2)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, r in
                HStack(alignment: .firstTextBaseline) {
                    if keyFirst { Text(r.0).frame(width: 104, alignment: .leading); Text(r.1).foregroundStyle(UI.dim).fixedSize(horizontal: false, vertical: true) }
                    else { Text(r.0).foregroundStyle(UI.dim); Spacer(); Text(r.1).monospacedDigit() }
                }
            }
        }
    }
}
