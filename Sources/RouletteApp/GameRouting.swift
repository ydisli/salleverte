import SwiftUI
import BlackjackCore

/// Which overlay, keys and live table belong to the screen the player is on.
extension CasinoModel {
    @ViewBuilder func overlayView() -> some View {
        switch screen {
        case .lobby: LobbyView(casino: self)
        case .roulette: RouletteHUD(model: roulette)
        case .blackjack: BlackjackHUD(game: blackjack)
        case .craps: CrapsHUD(game: craps)
        case .baccarat: BaccaratHUD(game: baccarat)
        case .threecard: ThreeCardHUD(game: threecard)
        case .machine(let id):
            if let g = reelSlot(id) { SlotHUD(game: g) }
            else if let g = screenGame(id) as? VideoSlotModel { g.hud }
            else if let g = screenGame(id) as? VideoPokerModel { g.hud }
            else if let g = screenGame(id) as? KenoModel { g.hud }
        case .sicbo: SicBoHUD(game: sicbo)
        case .bigsix: BigSixHUD(game: bigsix)
        case .house(let k): HouseCardHUD(game: house(k))
        case .holdem: HoldemHUD(game: holdem)
        }
    }

    func overlay() -> AnyView {
        AnyView(ZStack {
            overlayView()
            if UI.touch, screen != .lobby {
                TouchBar(casino: self).padding(.leading, 28).padding(.top, 20)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
            if let card {
                Group {
                    switch card {
                    case .rules: RulesCard(title: info?.title ?? "", rules: Rules.of(gameID), touch: UI.touch ? Rules.touch(gameID) : []) { self.card = nil }
                    case .ledger: LedgerCard(wallet: wallet) { self.card = nil }
                    case .sound: SoundCard { self.card = nil }
                    }
                }
                .padding(28)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                .padding(.top, screen == .lobby ? 56 : 34)
            }
        })
    }

    /// The game being played, by its id in the directory.
    var gameID: String {
        switch screen {
        case .lobby: lobbySelection
        case .roulette: "roulette"
        case .blackjack: "blackjack"
        case .craps: "craps"
        case .baccarat: "baccarat"
        case .threecard: "threecard"
        case .sicbo: "sicbo"
        case .bigsix: "bigsix"
        case .holdem: "holdem"
        case .house(let k): k.rawValue
        case .machine(let id): id
        }
    }
    private var info: GameInfo? { GameInfo.all.first { $0.id == gameID } }
    func toggleRules() { card = card == .rules ? nil : .rules }

    /// The card table the pointer bets on, if the player sits at one of the generic card tables.
    var liveCardTable: (any LiveCardTable)? {
        switch screen {
        case .baccarat: baccarat
        case .threecard: threecard
        case .sicbo: sicbo
        case .bigsix: bigsix
        case .house(let k): house(k)
        case .holdem: holdem
        default: nil
        }
    }

    private var machineID: String? { if case .machine(let id) = screen { id } else if screen == .lobby { preview } else { nil } }
    /// The mechanical reel machine the player stands at, if any.
    var liveReelSlot: SlotModel? { machineID.flatMap(reelSlot) }
    /// The machine with a screen the player sits at, if any.
    var liveScreenGame: (any ScreenGame)? { machineID.flatMap(screenGame) }
    var liveMachine: (any CabinetGame)? { liveReelSlot ?? liveScreenGame }

    /// Machines are made the first time the player walks up to one, and keep their state afterwards.
    func reelSlot(_ id: String) -> SlotModel? {
        if let g = machines[id] { return g as? SlotModel }
        guard Machines.exists(id), Machines.cabinet(id).kind == "reels" else { return nil }
        let g = SlotModel(wallet: wallet, id: id)
        g.audio = roulette.audio
        machines[id] = g
        return g
    }
    func screenGame(_ id: String) -> (any ScreenGame)? {
        if let g = machines[id] { return g as? any ScreenGame }
        guard Machines.exists(id), Machines.cabinet(id).kind == "screen" else { return nil }
        let g: any ScreenGame
        if id == "keno" { let k = KenoModel(wallet: wallet); k.audio = roulette.audio; g = k }
        else if VideoPokerModel.games[id] != nil { let k = VideoPokerModel(wallet: wallet, id: id); k.audio = roulette.audio; g = k }
        else { let k = VideoSlotModel(wallet: wallet, id: id); k.audio = roulette.audio; g = k }
        machines[id] = g
        return g
    }

    /// Keys for the newer games; true when handled.
    func handleKey(_ ch: String) -> Bool {
        switch screen {
        case .house(let k):
            return house(k).key(ch)
        case .holdem:
            let g = holdem
            switch g.phase {
            case .yourTurn:
                switch ch {
                case "f": g.fold()
                case "c", " ": g.checkOrCall()
                case "r": g.raise()
                case "[", "-": g.adjustRaise(-1)
                case "]", "=", "+": g.adjustRaise(1)
                case "h": g.potRaise(0.5)
                case "p": g.potRaise(1)
                case "a": g.allIn()
                default: return false
                }
            case .between: if ch == " " { g.dealNow() } else { return false }
            case .busted: if ch == " " || ch == "b" { g.rebuy() } else { return false }
            case .standing: if ch == " " { g.sitDown() } else { return false }
            default: return false
            }
            return true
        case .baccarat:
            let g = baccarat
            if let d = Int(ch), (1...Chips.values.count).contains(d) { g.chipIndex = d - 1; return true }
            switch ch {
            case " ": g.deal()
            case "p": g.place(.player)
            case "b": g.place(.banker)
            case "t": g.place(.tie)
            case "x": g.clear()
            case "r": g.rebet()
            default: return false
            }
            return true
        case .threecard:
            let g = threecard
            if g.phase == .deciding {
                switch ch {
                case "p", " ": g.playHand(); return true
                case "f": g.fold(); return true
                case "t": g.showAdvice(); return true
                default: return false
                }
            }
            if let d = Int(ch), (1...Chips.values.count).contains(d) { g.chipIndex = d - 1; return true }
            switch ch {
            case " ": g.deal()
            case "a": g.place(.ante)
            case "p": g.place(.pairPlus)
            case "x": g.clear()
            case "r": g.rebet()
            default: return false
            }
            return true
        case .sicbo:
            let g = sicbo
            if let d = Int(ch), (1...Chips.values.count).contains(d) { g.chipIndex = d - 1; return true }
            switch ch {
            case " ", "c": g.crank()
            case "s": g.place(.small)
            case "b": g.place(.big)
            case "x": g.clear()
            case "r": g.rebet()
            case "d": g.double()
            default: return false
            }
            return true
        case .bigsix:
            let g = bigsix
            if let d = Int(ch), (1...Chips.values.count).contains(d) { g.chipIndex = d - 1; return true }
            switch ch {
            case " ": g.spin()
            case "x": g.clear()
            case "r": g.rebet()
            default: return false
            }
            return true
        case .machine:
            if let g = liveReelSlot { return g.key(ch) }
            if let g = liveScreenGame as? VideoSlotModel { return g.key(ch) }
            if let g = liveScreenGame as? VideoPokerModel { return g.key(ch) }
            if let g = liveScreenGame as? KenoModel { return g.key(ch) }
            return false
        default:
            return false
        }
    }
}

extension SlotModel {
    func key(_ ch: String) -> Bool {
        if let d = Int(ch) {
            if rules.twoPulls && phase == .holding { toggleHold(d - 1) } else { selectDenomination(d - 1) }
            return true
        }
        switch ch {
        case " ": pull()
        case "b": betOne()
        case "m": maxBet()
        case "t": showHint()
        default: return false
        }
        return true
    }
}

extension VideoSlotModel {
    func key(_ ch: String) -> Bool {
        switch ch {
        case " ", "s": autoSpins > 0 ? stopAuto() : spin()
        case "a": toggleAuto()
        case "=", "+", "]": betUp()
        case "-", "[": betDown()
        case "m": betMax()
        case "p": togglePays()
        default: return false
        }
        return true
    }
}

extension VideoPokerModel {
    func key(_ ch: String) -> Bool {
        if let d = Int(ch) { toggleHold(d - 1); return true }
        switch ch {
        case " ", "d": dealOrDraw()
        case "b": betOne()
        case "m": maxBet()
        case "c": coinUp()
        case "t": showHint()
        default: return false
        }
        return true
    }
}

extension KenoModel {
    func key(_ ch: String) -> Bool {
        switch ch {
        case " ", "p": play()
        case "q": quickPick()
        case "x", "e": erase()
        case "]", "+", "=": betUp()
        case "[", "-": betDown()
        default: return false
        }
        return true
    }
}
