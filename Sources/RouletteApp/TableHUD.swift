import SwiftUI
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import RouletteCore
import BlackjackCore
import BaccaratCore
import BigSixCore

/// What lies over a table: the name top left, past results top right, your chips and credits bottom left, the
/// decision bottom right. The middle of the picture, where the cards, the dice and the felt are, stays free.
struct TableHUD<Past: View, Figures: View, Actions: View>: View {
    let title: String
    var status: String = ""
    let credits: Int
    let bet: Int
    /// The chip in hand, while bets are open.
    var chip: Binding<Int>? = nil
    @ViewBuilder var past: Past
    @ViewBuilder var figures: Figures
    @ViewBuilder var actions: Actions

    var body: some View {
        ZStack {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(UI.font(17, .medium))
                    if !UI.touch { RulesHint() }
                }
                .padding(.top, UI.touch ? TouchBar.height : 0)
                Spacer()
                past.allowsHitTesting(false)
            }
            .shadow(color: .black, radius: 1.5).shadow(color: .black.opacity(0.85), radius: 6)   // readable over a lit lamp
            .frame(maxHeight: .infinity, alignment: .top)
            .padding(.top, 22)

            HStack(alignment: .bottom, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top, spacing: 26) {
                        HUDStyle.figure("Credits", credits.formatted())
                        if bet > 0 { HUDStyle.figure("Bet", bet.formatted()) }
                        figures
                    }
                    .shadow(color: .black.opacity(0.9), radius: 5)
                    .allowsHitTesting(false)
                    if let chip {
                        HStack(spacing: 5) {
                            ForEach(0..<Chips.values.count, id: \.self) { i in
                                ChipButton(index: i, selected: chip.wrappedValue == i) { chip.wrappedValue = i }
                            }
                            if UI.touch {
                                HUDStyle.button("Take off", prominent: TouchMode.shared.takingOff) { TouchMode.shared.takingOff.toggle() }
                                    .disabled(bet == 0).padding(.leading, 8)
                                    .onChange(of: bet) { if bet == 0 { TouchMode.shared.takingOff = false } }
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
                VStack(alignment: .trailing, spacing: 8) {
                    if !status.isEmpty {
                        Text(status).font(UI.font(16, .medium)).multilineTextAlignment(.trailing)
                            .fixedSize(horizontal: false, vertical: true)
                            .shadow(color: .black.opacity(0.9), radius: 5)
                            .frame(maxWidth: 460, alignment: .trailing)
                            .allowsHitTesting(false)
                    }
                    HStack(spacing: UI.touch ? 8 : 6) { actions }
                }
            }
            .frame(maxHeight: .infinity, alignment: .bottom)
            .padding(.bottom, 22)
        }
        .padding(.horizontal, 28)
        .foregroundStyle(UI.ink)
        .animation(.easeInOut(duration: 0.25), value: status)
    }
}

/// The way to the rules card, under every game's name.
struct RulesHint: View {
    var body: some View {
        HStack(spacing: 14) {
            Text("Lobby (Esc)").contentShape(Rectangle())
                .onTapGesture { NotificationCenter.default.post(name: .toLobby, object: nil) }
            Text("Rules and keys (?)").contentShape(Rectangle())
                .onTapGesture { NotificationCenter.default.post(name: .toggleRules, object: nil) }
        }
        .font(UI.font(13)).foregroundStyle(UI.ink.opacity(0.8))
    }
}

/// Top left on the iPad: the way out, and the rules.
struct TouchBar: View {
    static let height: CGFloat = 60
    let casino: CasinoModel
    var body: some View {
        HStack(spacing: 8) {
            HUDStyle.button("Lobby") { casino.leaveTable() }
            HUDStyle.button("Rules") { casino.toggleRules() }
        }
    }
}

/// The last results as a line of small type.
private struct PastLine: View {
    let title: String
    let items: [String]
    var body: some View {
        if !items.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(title).font(UI.font(12)).foregroundStyle(UI.dim)
                ForEach(Array(items.enumerated()), id: \.offset) { i, s in
                    Text(s).font(UI.font(14, i == 0 ? .semibold : .regular)).monospacedDigit().opacity(i == 0 ? 1 : 0.7)
                }
            }
        }
    }
}

private func addCredits(_ go: @escaping () -> Void) -> some View { HUDStyle.button("Add \(10_000.formatted()) credits", prominent: true, action: go) }

// MARK: roulette

struct RouletteHUD: View {
    @Bindable var model: GameModel

    var body: some View {
        let running = model.cameraName == "wheel"
        TableHUD(title: "European Roulette", status: model.statusLine, credits: model.credits, bet: running && !model.canBet ? model.lastStake : model.board.total,
                 chip: model.canBet && !running ? $model.chipIndex : nil) {
            HStack(spacing: 5) {
                ForEach(Array(model.history.prefix(14).enumerated()), id: \.offset) { i, n in
                    Text("\(n)").font(UI.font(14, i == 0 ? .semibold : .regular)).monospacedDigit()
                        .frame(width: 27, height: 27)
                        .background(Self.colour(n).opacity(i == 0 ? 1 : 0.7), in: RoundedRectangle(cornerRadius: 2))
                }
            }
        } figures: {
        } actions: {
            if model.canTopUp { addCredits { model.topUp() } }
            if model.canBet && !running {
                HUDStyle.button("Undo") { model.undo() }.disabled(model.board.isEmpty)
                HUDStyle.button("Clear") { model.clearBets() }.disabled(model.board.isEmpty)
                HUDStyle.button("Rebet") { model.rebet() }.disabled(!model.board.isEmpty || model.lastRound.isEmpty)
            }
            if UI.touch && model.canBet { HUDStyle.button(running ? "The layout" : "The wheel") { model.cameraName = running ? "betting" : "wheel" } }
            if model.canBet { HUDStyle.button("Spin", prominent: true) { model.spin() } }
        }
    }

    static func colour(_ n: Int) -> Color {
        switch EuropeanRoulette.colour(of: n) {
        case .red: Color(red: 0.50, green: 0.07, blue: 0.055)
        case .black: Color(white: 0.06)
        case .green: Color(red: 0.05, green: 0.29, blue: 0.15)
        }
    }
}

// MARK: cards

struct BlackjackHUD: View {
    @Bindable var game: BlackjackModel

    var body: some View {
        let legal = game.legal
        TableHUD(title: "Blackjack", status: game.advice.map { "\(game.statusLine)   ·   \($0)" } ?? game.statusLine,
                 credits: game.credits, bet: game.round?.totalStaked ?? game.bet, chip: game.phase == .betting ? $game.chipIndex : nil) {
        } figures: {
        } actions: {
            switch game.phase {
            case .betting:
                if game.canTopUp { addCredits { game.topUp() } } else {
                    HUDStyle.button("Undo") { game.removeChip() }.disabled(game.bet == 0)
                    HUDStyle.button("Clear") { game.clearBet() }.disabled(game.bet == 0)
                    HUDStyle.button("Rebet") { game.rebet() }.disabled(game.bet > 0 || game.lastBet == 0)
                    HUDStyle.button("Deal", prominent: true) { game.deal() }.disabled(game.bet == 0)
                }
            case .insurance:
                HUDStyle.button("Advice") { game.showAdvice() }.disabled(legal.isEmpty)
                HUDStyle.button("Insurance") { game.act(.takeInsurance) }.disabled(!legal.contains(.takeInsurance))
                HUDStyle.button("No insurance", prominent: true) { game.act(.declineInsurance) }.disabled(!legal.contains(.declineInsurance))
            case .playing:
                HUDStyle.button("Advice") { game.showAdvice() }.disabled(legal.isEmpty)
                HUDStyle.button("Split") { game.act(.split) }.disabled(!legal.contains(.split))
                HUDStyle.button("Double") { game.act(.double) }.disabled(!legal.contains(.double))
                HUDStyle.button("Stand") { game.act(.stand) }.disabled(!legal.contains(.stand))
                HUDStyle.button("Hit") { game.act(.hit) }.disabled(!legal.contains(.hit))
            default: EmptyView()
            }
        }
    }
}

struct BaccaratHUD: View {
    @Bindable var game: BaccaratModel

    var body: some View {
        TableHUD(title: "Baccarat", status: game.statusLine, credits: game.wallet.balance, bet: game.staked,
                 chip: game.phase == .betting ? $game.chipIndex : nil) {
            BeadRoad(road: game.road)
        } figures: {
        } actions: {
            if game.phase == .betting {
                if game.canTopUp { addCredits { game.topUp() } } else {
                    HUDStyle.button("Clear") { game.clear() }.disabled(game.staked == 0)
                    HUDStyle.button("Rebet") { game.rebet() }.disabled(game.staked > 0 || game.lastBets.isEmpty)
                    HUDStyle.button("Deal", prominent: true) { game.deal() }.disabled(game.staked == 0)
                }
            }
        }
    }
}

/// The bead plate: one bead per coup, six to a column, as on the casino's scoreboard.
struct BeadRoad: View {
    let road: [BaccaratWinner]
    var body: some View {
        if !road.isEmpty {
            let columns = (road.count + 5) / 6
            HStack(alignment: .top, spacing: 3) {
                ForEach(0..<columns, id: \.self) { c in
                    VStack(spacing: 3) {
                        ForEach(Array(road[(c * 6)..<min(road.count, c * 6 + 6)].enumerated()), id: \.offset) { _, w in
                            Text(w == .player ? "P" : w == .banker ? "B" : "T").font(UI.font(11, .medium))
                                .frame(width: 18, height: 18)
                                .background(w == .player ? Color(red: 0.11, green: 0.20, blue: 0.40) : w == .banker ? Color(red: 0.50, green: 0.07, blue: 0.055) : Color(red: 0.05, green: 0.29, blue: 0.15),
                                            in: RoundedRectangle(cornerRadius: 2))
                        }
                    }
                }
            }
        }
    }
}

struct ThreeCardHUD: View {
    @Bindable var game: ThreeCardModel

    var body: some View {
        TableHUD(title: "Queen High", status: game.statusLine, credits: game.wallet.balance, bet: game.staked,
                 chip: game.phase == .betting ? $game.chipIndex : nil) {
        } figures: {
        } actions: {
            switch game.phase {
            case .betting:
                if game.canTopUp { addCredits { game.topUp() } } else {
                    HUDStyle.button("Clear") { game.clear() }.disabled(game.ante + game.pairPlus == 0)
                    HUDStyle.button("Rebet") { game.rebet() }.disabled(game.ante + game.pairPlus > 0)
                    HUDStyle.button("Deal", prominent: true) { game.deal() }.disabled(game.ante + game.pairPlus == 0)
                }
            case .deciding:
                HUDStyle.button("Advice") { game.showAdvice() }.disabled(game.advised)
                HUDStyle.button("Fold") { game.fold() }
                HUDStyle.button("Play") { game.playHand() }.disabled(!game.canPlay)
            default: EmptyView()
            }
        }
    }
}

/// One overlay for the house card games: the buttons come from the model.
struct HouseCardHUD: View {
    @Bindable var game: HouseCardModel

    var body: some View {
        TableHUD(title: game.title, status: game.statusLine, credits: game.wallet.balance, bet: game.staked,
                 chip: game.phase == .betting && !game.canTopUp ? $game.chipIndex : nil) {
        } figures: {
        } actions: {
            if game.phase == .deciding { HUDStyle.button("Advice") { game.showAdvice() }.disabled(game.advice != nil) }
            // while bets are open the spots on the felt take them; only the rest needs a button
            ForEach(game.actions.filter { game.phase != .betting || ["topup", "clear", "rebet", "deal"].contains($0.id) }) { a in HUDStyle.button(a.label, prominent: a.prominent && game.phase == .betting) { a.run() }.disabled(!a.enabled) }
        }
    }
}

// MARK: dice and the money wheel

struct CrapsHUD: View {
    @Bindable var game: CrapsModel

    var body: some View {
        TableHUD(title: "Craps", status: game.statusLine, credits: game.wallet.balance, bet: game.atRisk, chip: $game.chipIndex) {
            if let r = game.lastRoll {
                HStack(spacing: 6) {
                    Text("Last roll").font(UI.font(12)).foregroundStyle(UI.dim)
                    DieFace(value: r.a, red: true); DieFace(value: r.b, red: true)
                    Text("\(r.total)").font(UI.font(17, .medium))
                }
            }
        } figures: {
            if let p = game.point { HUDStyle.figure("Point", "\(p)") }
        } actions: {
            if game.phase == .betting && game.wallet.balance < 1 && game.atRisk == 0 { addCredits { game.topUp() } } else {
                if UI.touch { HUDStyle.button("Clear") { game.clearOffBets() }.disabled(game.phase != .betting || game.atRisk == 0) }
                HUDStyle.button("Odds") { game.addOdds() }.disabled(game.phase != .betting || game.point == nil)
                HUDStyle.button("Roll", prominent: true) { game.roll() }.disabled(game.phase != .betting || game.atRisk == 0)
            }
        }
    }
}

struct SicBoHUD: View {
    @Bindable var game: SicBoModel

    var body: some View {
        let open = game.phase == .betting
        TableHUD(title: "Sic Bo", status: game.statusLine, credits: game.wallet.balance, bet: game.totalBet, chip: open ? $game.chipIndex : nil) {
            VStack(alignment: .trailing, spacing: 5) {
                ForEach(Array(game.history.prefix(6).enumerated()), id: \.offset) { i, r in
                    HStack(spacing: 4) {
                        ForEach(Array(r.enumerated()), id: \.offset) { _, v in DieFace(value: v) }
                        Text("\(r.reduce(0, +))").font(UI.font(14, .medium)).monospacedDigit().frame(width: 24, alignment: .trailing)
                    }
                    .opacity(i == 0 ? 1 : 0.65)
                }
            }
        } figures: {
        } actions: {
            if open {
                if game.totalBet == 0 && game.wallet.balance < Chips.values[0] { addCredits { game.topUp() } } else {
                    HUDStyle.button("Clear") { game.clear() }.disabled(game.totalBet == 0)
                    HUDStyle.button("Double") { game.double() }.disabled(game.totalBet == 0)
                    HUDStyle.button("Rebet") { game.rebet() }.disabled(game.totalBet > 0 || game.lastBets.isEmpty)
                    HUDStyle.button("Turn the cage", prominent: true) { game.crank() }.disabled(game.totalBet == 0)
                }
            }
        }
    }
}

struct BigSixHUD: View {
    @Bindable var game: BigSixModel

    var body: some View {
        let open = game.phase == .betting
        TableHUD(title: "Big Six Wheel", status: game.statusLine, credits: game.wallet.balance, bet: game.totalBet, chip: open ? $game.chipIndex : nil) {
            PastLine(title: "Last results", items: game.history.prefix(10).map { $0 == .joker ? "Joker" : $0 == .logo ? "Star" : $0.description.replacingOccurrences(of: "$", with: "") })
        } figures: {
        } actions: {
            if open {
                if game.totalBet == 0 && game.wallet.balance < Chips.values[0] { addCredits { game.topUp() } } else {
                    HUDStyle.button("Clear") { game.clear() }.disabled(game.totalBet == 0)
                    HUDStyle.button("Rebet") { game.rebet() }.disabled(game.totalBet > 0 || game.lastBets.isEmpty)
                    HUDStyle.button("Spin", prominent: true) { game.spin() }.disabled(game.totalBet == 0)
                }
            }
        }
    }
}

/// A small die for past rolls: ivory with dark pips, or the craps table's red.
struct DieFace: View {
    let value: Int
    var red = false
    private static let pips: [Int: [(CGFloat, CGFloat)]] = [
        1: [(0, 0)], 2: [(-1, -1), (1, 1)], 3: [(-1, -1), (0, 0), (1, 1)], 4: [(-1, -1), (1, -1), (-1, 1), (1, 1)],
        5: [(-1, -1), (1, -1), (0, 0), (-1, 1), (1, 1)], 6: [(-1, -1), (1, -1), (-1, 0), (1, 0), (-1, 1), (1, 1)],
    ]
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 3).fill(red ? Color(red: 0.50, green: 0.05, blue: 0.045) : Color(red: 0.88, green: 0.86, blue: 0.80))
            ForEach(Array((Self.pips[value] ?? []).enumerated()), id: \.offset) { _, p in
                Circle().fill(red ? Color(white: 0.92) : value == 1 || value == 4 ? Color(red: 0.60, green: 0.08, blue: 0.06) : Color(white: 0.09))
                    .frame(width: 4, height: 4).offset(x: p.0 * 5, y: p.1 * 5)
            }
        }
        .frame(width: 20, height: 20)
    }
}

// MARK: Texas Hold'em

/// Name plates by the five other seats, the pot, and the player's betting controls.
struct HoldemHUD: View {
    let game: HoldemModel

    var body: some View {
        GeometryReader { geo in
            ZStack {
                ForEach(1..<HoldemModel.seatCount, id: \.self) { s in
                    if let p = screenPoint(game.labelAnchor(s), geo.size) {
                        let x = min(max(p.x, 76), geo.size.width - 76)
                        // a plate pushed in from the edge goes up as well, off that seat's chips
                        SeatPlate(game: game, seat: s).position(x: x, y: min(max(p.y - (UI.touch && x != p.x ? 40 : 0), 96), geo.size.height - 200))
                    }
                }
                TableHUD(title: "Texas Hold'em", status: game.statusLine, credits: game.wallet.balance, bet: 0) {
                } figures: {
                    HUDStyle.figure("At the table", game.shownStack(HoldemModel.hero).formatted())
                    if game.hand?.button == HoldemModel.hero { HUDStyle.figure("Seat", "Dealer") }
                    if game.pot > 0 { HUDStyle.figure("Pot", game.pot.formatted()) }
                } actions: { controls }
            }
        }
        .foregroundStyle(UI.ink)
    }

    @ViewBuilder private var controls: some View {
        switch game.phase {
        case .standing: HUDStyle.button("Sit down", prominent: true) { game.sitDown() }
        case .busted: HUDStyle.button("Rebuy \(HoldemModel.buyIn.formatted())", prominent: true) { game.rebuy() }
        case .between: HUDStyle.button("Next hand", prominent: true) { game.dealNow() }
        case .yourTurn:
            VStack(alignment: .trailing, spacing: 6) {
                if game.raiseRange != nil {
                    HStack(spacing: 6) {
                        HUDStyle.button("−") { game.adjustRaise(-1) }
                        HUDStyle.button("+") { game.adjustRaise(1) }
                        HUDStyle.button("Half pot") { game.potRaise(0.5) }
                        HUDStyle.button("Pot") { game.potRaise(1) }
                        HUDStyle.button("All in") { game.allIn() }
                    }
                }
                HStack(spacing: 6) {
                    if game.toCall > 0 { HUDStyle.button("Fold") { game.fold() } }
                    HUDStyle.button(game.toCall > 0 ? "Call \(game.toCall.formatted())" : "Check", ) { game.checkOrCall() }
                    if game.raiseRange != nil { HUDStyle.button("\(game.isBet ? "Bet" : "Raise to") \(game.raiseTo.formatted())") { game.raise() } }
                }
            }
        default: EmptyView()
        }
    }

    private func screenPoint(_ w: SIMD3<Float>, _ size: CGSize) -> CGPoint? {
        guard let r = MetalView.renderer, let n = r.project(w) else { return nil }
        return CGPoint(x: CGFloat(n.x + 1) / 2 * size.width, y: CGFloat(1 - n.y) / 2 * size.height)
    }
}

private struct SeatPlate: View {
    let game: HoldemModel
    let seat: Int

    var body: some View {
        let h = game.hand
        let acting = h?.toAct == seat, folded = h?.seats[seat].folded == true, won = game.winners.contains(seat)
        let note = game.seatNote[seat]
        VStack(spacing: 1) {
            HStack(spacing: 5) {
                if acting { Circle().fill(UI.signal).frame(width: 6, height: 6) }
                Text(HoldemModel.names[seat]).font(UI.font(14, acting || won ? .semibold : .medium))
            }
            if game.phase != .standing {         // before you sit down nobody has bought in yet
                Text(game.shownStack(seat).formatted() + (h?.button == seat ? ", dealer" : "")).font(UI.font(12)).monospacedDigit().foregroundStyle(UI.dim)
            }
            if !note.isEmpty { Text(UI.sentence(note)).font(UI.font(12, .medium)) }
        }
        .frame(minWidth: 84)
        .padding(.horizontal, 8).padding(.vertical, 4)
        .shadow(color: .black.opacity(0.95), radius: 4)
        .opacity(folded ? 0.6 : 1)
        .animation(.easeInOut(duration: 0.25), value: acting)
    }
}
