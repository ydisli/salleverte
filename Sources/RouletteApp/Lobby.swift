import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// Where the player is in the casino. The renderer only ever sees the roulette model's camera:
/// the lobby is the same room seen from the entrance, with the live wheel still turning in it.
@MainActor @Observable
final class CasinoModel {
    enum Screen: Hashable { case lobby, roulette, blackjack, craps, baccarat, threecard, sicbo, bigsix, holdem, house(HouseCardModel.Kind), machine(String) }
    private(set) var screen: Screen = .lobby
    let wallet: Wallet
    let roulette: GameModel
    let blackjack: BlackjackModel
    let craps: CrapsModel
    let baccarat: BaccaratModel
    let threecard: ThreeCardModel
    let sicbo: SicBoModel
    let bigsix: BigSixModel
    let holdem: HoldemModel
    /// Slot, poker and keno machines by id, made on first use (GameRouting.swift).
    @ObservationIgnored var machines: [String: any CabinetGame] = [:]
    /// Ultimate Texas Hold'em, Caribbean Stud, Let It Ride, Dragon Tiger.
    let houseGames: [HouseCardModel.Kind: HouseCardModel]
    func house(_ k: HouseCardModel.Kind) -> HouseCardModel { houseGames[k]! }

    init() {
        wallet = Wallet()
        roulette = GameModel(wallet: wallet)
        blackjack = BlackjackModel(wallet: wallet)
        blackjack.audio = roulette.audio
        craps = CrapsModel(wallet: wallet)
        craps.audio = roulette.audio
        craps.setCamera = { [unowned roulette] name in roulette.cameraName = name }
        baccarat = BaccaratModel(wallet: wallet)
        baccarat.audio = roulette.audio
        threecard = ThreeCardModel(wallet: wallet)
        threecard.audio = roulette.audio
        sicbo = SicBoModel(wallet: wallet)
        sicbo.audio = roulette.audio
        bigsix = BigSixModel(wallet: wallet)
        bigsix.audio = roulette.audio
        bigsix.setCamera = { [unowned roulette] name in roulette.cameraName = name }
        holdem = HoldemModel(wallet: wallet)
        holdem.audio = roulette.audio
        var hg: [HouseCardModel.Kind: HouseCardModel] = [:]
        for k in HouseCardModel.Kind.allCases {
            let g = HouseCardModel(kind: k, wallet: wallet)
            g.audio = roulette.audio
            hg[k] = g
        }
        houseGames = hg
        roulette.cameraName = "lobby"
        let (audio, ambience) = (roulette.audio, roulette.ambience)
        SoundSettings.shared.apply = { audio.volume = Float(SoundSettings.shared.tables); ambience.volume = Float(SoundSettings.shared.room) }
        SoundSettings.shared.apply?()
    }

    func enter(_ game: GameInfo) {
        guard game.available, screen == .lobby else { return }
        card = nil
        switch game.id {
        case "roulette": screen = .roulette; roulette.cameraName = "betting"
        case "blackjack": screen = .blackjack; roulette.cameraName = "blackjack"
        case "craps": screen = .craps; roulette.cameraName = "craps"
        case "baccarat": screen = .baccarat; roulette.cameraName = "baccarat"
        case "threecard": screen = .threecard; roulette.cameraName = "threecard"
        case "sicbo": screen = .sicbo; roulette.cameraName = "sicbo"
        case "bigsix": screen = .bigsix; roulette.cameraName = "bigsix"
        case "holdem": screen = .holdem; roulette.cameraName = "holdem"; holdem.sitDown()
        case let id where Machines.exists(id): screen = .machine(id); roulette.cameraName = id
        default:
            guard let k = HouseCardModel.Kind(rawValue: game.id) else { return }
            screen = .house(k); roulette.cameraName = k.rawValue
        }
    }

    /// When the way out was asked for while a round was still open: the player goes as soon as it ends.
    @ObservationIgnored private var leaveAskedAt: Date?
    /// Whether the table or machine is in the middle of something that has to end first.
    private var roundOpen: Bool {
        switch screen {
        case .lobby: false
        case .roulette: !roulette.canBet
        case .blackjack: !blackjack.canLeave
        case .craps: !craps.canLeave
        case .baccarat: !baccarat.canLeave
        case .threecard: !threecard.canLeave
        case .sicbo: !sicbo.canLeave
        case .bigsix: !bigsix.canLeave
        case .holdem: !holdem.canLeave
        case .machine: !(liveMachine?.canLeave ?? true)
        case .house(let k): !house(k).canLeave
        }
    }

    /// Back to the entrance, only between rounds (a spin or a hand always finishes at the table). Asked for during
    /// one, it is remembered for a few seconds, so a tap while the wheel or the reels still turn is not lost.
    func leaveTable() {
        if leaveAskedAt == nil { leaveAskedAt = Date() }
        switch screen {
        case .lobby: return
        case .roulette: guard roulette.canBet else { return }
        case .blackjack: guard blackjack.canLeave else { return }
        case .craps: guard craps.canLeave else { craps.flash(UI.touch ? "Clear your bets or finish the roll first" : "Take your bets down (X) or finish the roll first"); return }
        case .baccarat: guard baccarat.canLeave else { return }
        case .threecard: guard threecard.canLeave else { return }
        case .sicbo: guard sicbo.canLeave else { sicbo.flash(UI.touch ? "Clear your bets or roll first" : "Take your bets down (X) or roll first"); return }
        case .bigsix: guard bigsix.canLeave else { bigsix.flash(UI.touch ? "Clear your bets or spin first" : "Take your bets down (X) or spin first"); return }
        case .holdem: guard holdem.canLeave else { holdem.flash("Finish the hand first (fold, or play it out)"); return }; holdem.standUp()
        case .machine:
            (liveMachine as? VideoSlotModel)?.stopAuto()
            guard liveMachine?.canLeave ?? true else { liveMachine?.flash("Finish this game first"); return }
        case .house(let k): guard house(k).canLeave else { house(k).flash("Finish the hand first"); return }
        }
        leaveAskedAt = nil
        preview = nil
        card = nil
        screen = .lobby
        roulette.cameraName = lobbyCamera
    }

    /// What the player owns, chips on the tables included, as it stood when nothing was being decided.
    @ObservationIgnored private var worth: Int?
    /// Called for every picture.
    func tally() {
        if let t = leaveAskedAt {
            if screen == .lobby || Date().timeIntervalSince(t) > 15 { leaveAskedAt = nil } else if !roundOpen { leaveTable() }
        }
        guard roulette.canBet, blackjack.canLeave, craps.canBet, baccarat.canLeave, threecard.canLeave, sicbo.phase == .betting, bigsix.phase == .betting,
              holdem.canLeave, houseGames.values.allSatisfy(\.canLeave), machines.values.allSatisfy(\.canLeave) else { return }
        worth = wallet.balance + roulette.board.total + blackjack.bet + craps.atRisk + baccarat.staked + threecard.ante + threecard.pairPlus
            + sicbo.totalBet + bigsix.totalBet + houseGames.values.reduce(0) { $0 + $1.staked } + (holdem.phase == .standing ? 0 : holdem.stacks[HoldemModel.hero])
    }
    /// The app is about to close or may be closed without a word: the bets of an open round go back to the player.
    func goingAway() { if let w = worth { wallet.keep(w) } }
    func isBack() { wallet.keep(wallet.balance) }


    /// Where the player stands in the lobby's list, and the machine looked at from there.
    var lobbyCategory = GameCategory(rawValue: ProcessInfo.processInfo.environment["ROULETTE_LOBBY_TAB"] ?? "") ?? .tables
    var lobbySelection = ProcessInfo.processInfo.environment["ROULETTE_LOBBY_PICK"] ?? ""
    var preview: String?
    /// The card open over the picture, if any.
    enum OpenCard { case rules, ledger, sound }
    var card: OpenCard? = ["rules": .rules, "ledger": .ledger, "sound": .sound][ProcessInfo.processInfo.environment["ROULETTE_CARD"] ?? ""]

    /// The lobby view last shown (each part of the directory has its own).
    var lobbyCamera = "lobby"

    /// Snapshot runs may start straight at a table camera.
    func startAtTable(camera: String) {
        switch camera {
        case "lobby", "lobby_cards", "lobby_poker", "lobby_machines", "lobby_video": screen = .lobby
        case "blackjack": screen = .blackjack
        case "craps", "dice": screen = .craps
        case "baccarat": screen = .baccarat
        case "threecard": screen = .threecard
        case "sicbo": screen = .sicbo
        case "bigsix", "bigsix_wheel": screen = .bigsix
        case "holdem": screen = .holdem
        case let id where Machines.exists(id): screen = .machine(id)
        default: screen = HouseCardModel.Kind(rawValue: camera).map { .house($0) } ?? .roulette
        }
        roulette.cameraName = camera
    }
}

/// The lobby's four rooms of games.
/// The parts of the floor, as the directory lists them.
enum GameCategory: String, CaseIterable, Identifiable {
    case tables, cards, poker, slots, video
    var id: String { rawValue }
    /// The view of the floor the lobby shows behind this part of the directory.
    var camera: String {
        switch self {
        case .tables: "lobby"
        case .cards: "lobby_cards"
        case .poker: "lobby_poker"
        case .slots: "lobby_machines"
        case .video: "lobby_video"
        }
    }
    var title: String {
        switch self {
        case .tables: "Wheels and dice"
        case .cards: "Card tables"
        case .poker: "Poker room"
        case .slots: "Slots"
        case .video: "Video poker"
        }
    }
    var short: String {
        switch self {
        case .tables: "Wheels"
        case .cards: "Cards"
        case .poker: "Poker"
        case .slots: "Slots"
        case .video: "Video poker"
        }
    }
}

/// One entry in the game picker. Only games that are fully playable can be entered; the others are
/// shown as being built, never as playable. Every figure on a teaser comes from the game's rules
/// module (and its tests), never from marketing.
struct GameInfo: Identifiable {
    let id: String
    let title: String
    let category: GameCategory
    let tagline: String
    let limits: String
    let statLabel: String
    let statValue: String
    var available = true
    var detail: String { tagline }

    static let all: [GameInfo] = [
        GameInfo(id: "roulette", title: "European Roulette", category: .tables, tagline: "Single zero and La Partage on a burl-walnut wheel, the ball thrown for real",
                 limits: "1 – \(10_000.formatted())", statLabel: "EVEN-MONEY EDGE", statValue: "1.35 %"),
        GameInfo(id: "craps", title: "Craps", category: .tables, tagline: "Two dice off the pyramids. Pass, come, free odds at true odds",
                 limits: "1 – \(10_000.formatted())", statLabel: "PASS LINE EDGE", statValue: "1.41 %"),
        GameInfo(id: "sicbo", title: "Sic Bo", category: .tables, tagline: "Three dice tumble in a brass cage. Fifty-two ways to bet",
                 limits: "1 – \(10_000.formatted())", statLabel: "BIG / SMALL EDGE", statValue: "2.78 %"),
        GameInfo(id: "bigsix", title: "Big Six Wheel", category: .tables, tagline: "The money wheel. Pegs, a leather flapper, Joker pays 45 to 1",
                 limits: "1 – \(5_000.formatted())", statLabel: "TOP PAY", statValue: "45 to 1"),
        GameInfo(id: "blackjack", title: "Blackjack", category: .cards, tagline: "Six decks from the shoe. Split, double, insurance",
                 limits: "1 – \(10_000.formatted())", statLabel: "BLACKJACK PAYS", statValue: "3 to 2"),
        GameInfo(id: "baccarat", title: "Baccarat", category: .cards, tagline: "Punto banco from eight decks, the bead road on the side",
                 limits: "1 – \(10_000.formatted())", statLabel: "BANKER PAYS", statValue: "19 to 20"),
        GameInfo(id: "threecard", title: "Queen High", category: .poker, tagline: "Beat the dealer's queen high. Ante bonus and Pair Plus",
                 limits: "1 – \(10_000.formatted())", statLabel: "ANTE EDGE", statValue: "3.37 %"),
        GameInfo(id: "holdem", title: "Texas Hold'em", category: .poker, tagline: "No limit, six seats, five sharp opponents. Buy in, stand up with what you won",
                 limits: "Blinds 5 / 10", statLabel: "BUY-IN", statValue: "\(1_000.formatted())"),
        GameInfo(id: "uth", title: "Dealer's Hold'em", category: .poker, tagline: "Hold'em against the dealer. Raise four times before the flop",
                 limits: "1 – \(5_000.formatted())", statLabel: "HOUSE EDGE", statValue: "2.19 %"),
        GameInfo(id: "caribbean", title: "Five Card Stud", category: .poker, tagline: "Five-card stud. The call pays up to 100 to 1",
                 limits: "1 – \(2_500.formatted())", statLabel: "ROYAL PAYS", statValue: "100 to 1"),
        GameInfo(id: "letitride", title: "Three Bets", category: .poker, tagline: "Three bets, two of them you can take back",
                 limits: "1 – \(1_000.formatted())", statLabel: "HOUSE EDGE", statValue: "3.51 %"),
        GameInfo(id: "dragontiger", title: "Dragon Tiger", category: .cards, tagline: "One card each, the high card wins. Baccarat at full speed",
                 limits: "1 – \(5_000.formatted())", statLabel: "HOUSE EDGE", statValue: "3.73 %"),
        GameInfo(id: "war", title: "Casino War", category: .cards, tagline: "One card each, aces high. On a tie, go to war",
                 limits: "1 – \(5_000.formatted())", statLabel: "HOUSE EDGE", statValue: "2.88 %"),
        GameInfo(id: "mississippi", title: "Riverboat Stud", category: .poker, tagline: "Two cards, three to come. Raise up to three times on each street",
                 limits: "1 – \(1_000.formatted())", statLabel: "HOUSE EDGE", statValue: "5.02 %"),
        GameInfo(id: "classic", title: "Three Reel Classic", category: .slots, tagline: "Bars, bells and cherries on three mechanical reels. Pull the lever",
                 limits: "1 – \(1_500.formatted())", statLabel: "RETURNS", statValue: "94.4 %"),
        GameInfo(id: "vintage", title: "Silver Crown", category: .slots, tagline: "A red and chrome reel machine of the 1950s. Two coins light the crown jackpot",
                 limits: "1 – \(1_000.formatted())", statLabel: "RETURNS", statValue: "96.2 %"),
        GameInfo(id: "doublegold", title: "Gilt Edge", category: .slots, tagline: "Every gilt lozenge doubles the win it completes",
                 limits: "1 – \(1_500.formatted())", statLabel: "RETURNS", statValue: "94.9 %"),
        GameInfo(id: "sevens", title: "Tricolore", category: .slots, tagline: "Sevens and bars in three colours, best in that order",
                 limits: "1 – \(1_500.formatted())", statLabel: "RETURNS", statValue: "94.7 %"),
        GameInfo(id: "liberty", title: "The 1899", category: .slots, tagline: "The first three-reel machine: horseshoes, suits and bells in cast iron",
                 limits: "1 – 500", statLabel: "RETURNS", statValue: "89.8 %"),
        GameInfo(id: "midnight", title: "Midnight Sevens", category: .slots, tagline: "Five reels, twenty lines, free spins that pay triple",
                 limits: "20 – \(1_000.formatted())", statLabel: "RETURNS", statValue: "95.1 %"),
        GameInfo(id: "emperor", title: "Coupe Rouge", category: .slots, tagline: "A road rally of the fifties. Picture symbols in tall stacks that can fill whole reels",
                 limits: "25 – \(1_250.formatted())", statLabel: "RETURNS", statValue: "94.9 %"),
        GameInfo(id: "pharaoh", title: "Valley of Kings", category: .slots, tagline: "In free spins one eye of Horus spreads over its whole reel",
                 limits: "20 – \(1_000.formatted())", statLabel: "RETURNS", statValue: "95.2 %"),
        GameInfo(id: "klondike", title: "Klondike", category: .slots, tagline: "Long waits and big finds: every nugget doubles its win",
                 limits: "20 – \(1_000.formatted())", statLabel: "RETURNS", statValue: "94.6 %"),
        GameInfo(id: "jewels", title: "Crown Jewels", category: .slots, tagline: "Cut stones that pay from the left and from the right",
                 limits: "10 – 500", statLabel: "RETURNS", statValue: "95.0 %"),
        GameInfo(id: "deepwater", title: "Deep Water", category: .slots, tagline: "Small wins often. In free spins two wheels are enough for two more",
                 limits: "25 – \(1_250.formatted())", statLabel: "RETURNS", statValue: "95.2 %"),
        GameInfo(id: "orchard", title: "Old Orchard", category: .slots, tagline: "A plain fruit machine, ten lines, and bells that pay anywhere",
                 limits: "10 – 500", statLabel: "RETURNS", statValue: "95.2 %"),
        GameInfo(id: "keno", title: "Keno", category: .slots, tagline: "Mark up to ten of eighty. Twenty balls, one at a time",
                 limits: "1 – 100", statLabel: "CATCH TEN PAYS", statValue: "\(10_000.formatted())×"),
        GameInfo(id: "jacks", title: "Jacks or Better", category: .video, tagline: "The original video poker, on the full-pay table",
                 limits: "1 – 500", statLabel: "RETURNS", statValue: "99.5 %"),
        GameInfo(id: "bonus", title: "Bonus Poker", category: .video, tagline: "Four of a kind pays more, four aces most",
                 limits: "1 – 500", statLabel: "RETURNS", statValue: "99.2 %"),
        GameInfo(id: "ddbonus", title: "Double Double Bonus", category: .video, tagline: "Four aces with a small kicker pays \(2_000.formatted()) for five coins",
                 limits: "1 – 500", statLabel: "RETURNS", statValue: "99.0 %"),
        GameInfo(id: "deuces", title: "Deuces Wild", category: .video, tagline: "Every two is wild, and four of them pay \(1_000.formatted())",
                 limits: "1 – 500", statLabel: "RETURNS", statValue: "99.7 %"),
        GameInfo(id: "joker", title: "Joker Poker", category: .video, tagline: "One joker in the deck, wild. Kings or better to win",
                 limits: "1 – 500", statLabel: "RETURNS", statValue: "98.9 %"),
        GameInfo(id: "triple", title: "Three Hands", category: .video, tagline: "One deal, three draws, three hands paid",
                 limits: "3 – \(1_500.formatted())", statLabel: "RETURNS", statValue: "99.5 %"),
        GameInfo(id: "drumpoker", title: "Five Card Drum", category: .video, tagline: "Poker as it was played in 1890: five drums of cards and a lever",
                 limits: "1 – \(2_500.formatted())", statLabel: "RETURNS", statValue: "96.5 %"),
    ]
}

/// The entrance. The floor is the menu: a directory docked on the left lists the floor's parts and
/// their games, set on the picture of the chosen part of the room.
struct LobbyView: View {
    let casino: CasinoModel
    @State private var appeared = false
    /// The part of the floor and the game are kept by the casino, so coming back finds them as they were.
    private var category: GameCategory { get { casino.lobbyCategory } nonmutating set { casino.lobbyCategory = newValue } }
    private var selectedID: String { get { casino.lobbySelection } nonmutating set { pick(newValue) } }

    private var games: [GameInfo] { GameInfo.all.filter { $0.category == category } }
    private var selected: GameInfo { games.first { $0.id == selectedID } ?? games[0] }

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                masthead.padding(.horizontal, UI.touch ? 32 : 56).padding(.top, UI.touch ? 24 : 40)
                menu.padding(.leading, UI.touch ? 46 : 56).padding(.bottom, UI.touch ? 30 : 48)
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .bottomLeading)
            }
        }
        .foregroundStyle(UI.ink)
        .shadow(color: .black.opacity(0.75), radius: 10)
        .opacity(appeared ? 1 : 0)
        .onAppear {
            if !games.contains(where: { $0.id == casino.lobbySelection }) { casino.lobbySelection = games.first?.id ?? "" }
            look(category)
            if let id = ProcessInfo.processInfo.environment["ROULETTE_LOBBY_PICK"] { pick(id) }
            withAnimation(.easeOut(duration: 0.6).delay(0.15)) { appeared = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: .lobbyKey)) { n in
            let all = GameCategory.allCases
            let ci = all.firstIndex(of: category)!
            let gi = games.firstIndex { $0.id == selected.id } ?? 0
            switch n.object as? String {
            case "left": choose(all[(ci + all.count - 1) % all.count])
            case "right": choose(all[(ci + 1) % all.count])
            case "up": selectedID = games[(gi + games.count - 1) % games.count].id
            case "down": selectedID = games[(gi + 1) % games.count].id
            case "return": casino.enter(selected)
            default: break
            }
        }
    }

    /// The house name and the player's credits, set straight on the picture.
    private var masthead: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("Salle Verte").font(UI.font(24, .medium))
            Spacer()
            HStack(alignment: .firstTextBaseline, spacing: 22) {
                Text("\(casino.wallet.balance.formatted()) virtual credits").font(UI.font(15, .medium)).monospacedDigit()
                Text("Ledger").padding(.vertical, UI.touch ? 10 : 0).contentShape(Rectangle()).onTapGesture { casino.card = casino.card == .ledger ? nil : .ledger }.accessibilityAddTraits(.isButton)
                Text("Sound").padding(.vertical, UI.touch ? 10 : 0).contentShape(Rectangle()).onTapGesture { casino.card = casino.card == .sound ? nil : .sound }.accessibilityAddTraits(.isButton)
            }
            .font(UI.font(15))
        }
    }

    /// Type only: the parts of the floor, the games in this part, and a line about the one picked.
    private var menu: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 22) {
                ForEach(GameCategory.allCases) { c in
                    Text(c.short).font(UI.font(15, c == category ? .semibold : .medium))
                        .foregroundStyle(c == category ? UI.ink : UI.ink.opacity(0.66))
                        .padding(.vertical, UI.touch ? 12 : 0)
                        .contentShape(Rectangle())
                        .onTapGesture { choose(c) }
                        .accessibilityAddTraits(c == category ? [.isButton, .isSelected] : .isButton)
                }
            }
            .padding(.bottom, UI.touch ? 4 : 18)

            // one column, however long the part of the floor: it sits on the dark wall at the left of every room
            VStack(alignment: .leading, spacing: UI.touch ? 0 : 4) {
                ForEach(games) { g in
                    MenuRow(game: g, selected: g.id == selected.id)
                        .onTapGesture { if g.id == selected.id { casino.enter(g) } else { selectedID = g.id } }
                        .accessibilityAddTraits(g.id == selected.id ? [.isButton, .isSelected] : .isButton)
                }
            }
            figures(selected).padding(.top, 14)

            Text(selected.tagline).font(UI.font(14)).foregroundStyle(UI.dim)
                .frame(maxWidth: 440, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 6)
            if UI.touch {
                HUDStyle.button(selected.category == .slots || selected.category == .video ? "Play" : "Sit down", prominent: true) { casino.enter(selected) }.padding(.top, 14)
            } else { HStack(spacing: 10) {
                Text(selected.category == .slots || selected.category == .video ? "Play" : "Sit down")
                    .font(UI.font(15, .semibold))
                    .contentShape(Rectangle())
                    .onTapGesture { casino.enter(selected) }
                Text("Return  ·  ← → rooms  ·  ↑ ↓ games  ·  Esc comes back here")
                    .font(UI.font(12)).foregroundStyle(UI.ink.opacity(0.62))
            }
            .padding(.top, 14) }
        }
        // no box behind it: type set on the room, held apart from the picture by the shadow the whole lobby carries
        .animation(.easeOut(duration: 0.15), value: selectedID)
    }

    private func figures(_ g: GameInfo) -> some View {
        Text("\(g.limits.replacingOccurrences(of: ",", with: Locale.current.groupingSeparator ?? ","))   ·   \(g.statLabel.lowercased()) \(g.statValue)").font(UI.font(13)).foregroundStyle(UI.dim).monospacedDigit()
    }

    private func choose(_ c: GameCategory) {
        withAnimation(.easeInOut(duration: 0.2)) {
            category = c
            casino.lobbySelection = GameInfo.all.first { $0.category == c }?.id ?? ""
        }
        look(c)
    }

    /// Picking a machine walks up to it: the hall gives way to the machine itself.
    private func pick(_ id: String) {
        casino.lobbySelection = id
        guard Machines.exists(id) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(180))       // running down the list does not flick through every picture
            if casino.lobbySelection == id, casino.screen == .lobby { casino.preview = id; casino.roulette.cameraName = id }
        }
    }

    private func look(_ c: GameCategory) {
        casino.preview = nil
        casino.lobbyCamera = c.camera
        if casino.screen == .lobby { casino.roulette.cameraName = c.camera }
    }
}

extension Notification.Name { static let lobbyKey = Notification.Name("lobbyKey") }

/// One game in the lobby menu: its name large, the limits beside the one picked.
private struct MenuRow: View {
    let game: GameInfo
    let selected: Bool
    @State private var hovering = false

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 14) {
            Text(game.title).font(UI.font(19, selected ? .medium : .regular))
                .foregroundStyle(selected ? UI.ink : UI.ink.opacity(hovering ? 0.8 : 0.55))
        }
        .frame(minHeight: UI.touch ? 42 : 0)
        .contentShape(Rectangle())
        .onHover { hovering = $0 }
    }
}
