import SwiftUI

/// Standing at a machine: the machine itself is the interface. The overlay names it at the top left and, for
/// the mechanical ones, which have no screen, keeps the figures in the free space beside the cabinet.
struct MachineHUD<Extra: View>: View {
    let title: String
    let detail: String
    /// The free space beside the cabinet.
    var width: CGFloat = UI.touch ? 220 : 236
    @ViewBuilder let extra: Extra

    var body: some View {
        ZStack(alignment: .topLeading) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(UI.font(17, .medium))
                Text(detail).font(UI.font(12, .medium)).foregroundStyle(UI.ink.opacity(0.82)).fixedSize(horizontal: false, vertical: true)
                if !UI.touch { RulesHint() }
            }
            .shadow(color: .black, radius: 1.5).shadow(color: .black.opacity(0.85), radius: 6)   // readable over a lit lamp
            .frame(width: width, alignment: .leading)
            .padding(.leading, 28).padding(.top, UI.touch ? 22 + TouchBar.height : 22)

            VStack(alignment: .leading, spacing: 14) {
                Spacer().allowsHitTesting(false)
                extra
            }
            .frame(width: width, alignment: .leading)
            .padding(.leading, 28).padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(UI.ink)
    }
}

/// A reel machine: credits, the coin, the coins played, the last win.
struct SlotHUD: View {
    let game: SlotModel

    var body: some View {
        MachineHUD(title: game.rules.title, detail: game.rules.detail) {
            Text(game.statusLine).font(UI.font(16, .medium)).fixedSize(horizontal: false, vertical: true).shadow(color: .black, radius: 4)
            VStack(alignment: .leading, spacing: 9) {
                row("Credits", game.wallet.balance.formatted())
                HStack(spacing: 0) {
                    Text("Coin").font(UI.font(13)).foregroundStyle(UI.dim).frame(width: UI.touch ? 66 : 84, alignment: .leading)
                    HStack(spacing: UI.touch ? 2 : 12) {
                        ForEach(Array(game.denominations.enumerated()), id: \.offset) { i, d in
                            Text(d.formatted()).font(UI.font(14, i == game.denominationIndex ? .semibold : .regular)).monospacedDigit().fixedSize()
                                .foregroundStyle(i == game.denominationIndex ? UI.ink : UI.ink.opacity(0.62))
                                .padding(.vertical, UI.touch ? 11 : 0).padding(.horizontal, UI.touch ? 5 : 0).frame(minWidth: UI.touch ? 24 : 0)
                                .contentShape(Rectangle()).onTapGesture { game.selectDenomination(i) }
                                .accessibilityAddTraits(i == game.denominationIndex ? [.isButton, .isSelected] : .isButton)
                        }
                    }
                }
                row("Played", "\(game.coins) of \(game.maxCoins), \(game.bet.formatted()) credits")
                row("Won", game.lastWin.formatted())
            }
            .shadow(color: .black.opacity(0.9), radius: 4)
            HStack(spacing: 8) {
                if game.phase == .idle && game.wallet.balance < game.bet { HUDStyle.button("Add \(10_000.formatted()) credits", prominent: true) { game.topUp() } }
                else if game.phase == .holding { HUDStyle.button("Best hold") { game.showHint() }; HUDStyle.button("Pull again", prominent: true) { game.pull() } }
                else if game.rules.twoPulls || UI.touch && Machines.keys(game.machineID).isEmpty { HUDStyle.button("Add a coin") { game.betOne() }.disabled(game.phase != .idle); HUDStyle.button("Pull", prominent: true) { game.pull() }.disabled(game.phase != .idle) }
            }
        }
        .overlay { if game.rules.twoPulls { heldMarks } }
    }

    /// The word under each drum that is being held.
    private var heldMarks: some View {
        GeometryReader { geo in
            ForEach(0..<game.machine.reels, id: \.self) { i in
                if game.held[i], let p = MetalView.renderer?.project(game.machine.world(game.machine.reelU(i), game.machine.halfSize.y + 0.040, 0.012)) {
                    Text("Held").font(UI.font(14, .semibold)).shadow(color: .black, radius: 3)
                        .position(x: CGFloat(p.x + 1) / 2 * geo.size.width, y: CGFloat(1 - p.y) / 2 * geo.size.height)
                }
            }
        }
        .foregroundStyle(UI.ink)
        .allowsHitTesting(false)
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(spacing: 0) {
            Text(label).font(UI.font(13)).foregroundStyle(UI.dim).frame(width: UI.touch ? 66 : 84, alignment: .leading)
            Text(value).font(UI.font(14, .medium)).monospacedDigit()
        }
    }
}

/// Machines with a screen: the screen shows everything; this only offers credits when they run out.
struct ScreenHUD: View {
    let title: String
    let detail: String
    let broke: Bool
    let topUp: () -> Void
    /// What only a key does on the Mac, as buttons on the iPad. Never what a cabinet key already does: those are tapped on the cabinet.
    var extras: [(String, Bool, () -> Void)] = []

    var body: some View {
        MachineHUD(title: title, detail: detail, width: UI.touch ? 176 : 236) {
            if broke { HUDStyle.button("Add \(10_000.formatted()) credits", prominent: true, action: topUp) }
            if UI.touch {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(extras.enumerated()), id: \.offset) { _, e in HUDStyle.button(e.0, action: e.2).disabled(!e.1) }
                }
            }
        }
    }
}

extension VideoSlotModel {
    /// Long-run return with free spins, from the strips (VideoSlotCore's tests work each one out).
    static let returns: [String: Double] = ["midnight": 95.1, "emperor": 94.9, "pharaoh": 95.2, "klondike": 94.6, "jewels": 95.0, "deepwater": 95.2, "orchard": 95.2]
    var hud: ScreenHUD {
        ScreenHUD(title: self.game.title, detail: "\(self.game.lines) lines, returns \(String(format: "%.1f", Self.returns[self.game.id] ?? 95)) %. \(self.game.feature)",
                            broke: self.phase == .idle && self.freeSpinsLeft == 0 && self.wallet.balance < self.totalBet, topUp: { self.topUp() },
                            extras: [(self.autoSpins > 0 ? "Stop, \(self.autoSpins) left" : "25 spins", self.autoSpins > 0 || self.phase == .idle, { self.toggleAuto() })])
    }
}

extension VideoPokerModel {
    var hud: ScreenHUD {
        ScreenHUD(title: self.triple ? "Three Hands" : self.game.title,
                            detail: (self.triple ? "One deal, three draws. " : "") + "Returns \(self.game.returnPercent.formatted()) % with best play at five coins",
                            broke: self.phase != .dealt && self.wallet.balance < self.bet, topUp: { self.topUp() },
                            extras: self.phase == .dealt ? [("Best hold", true, { self.showHint() })]
                                : [("Coin of \(Self.denominations[self.denominationIndex].formatted())", true, { self.coinUp() }), ("Coins: \(self.coins)", true, { self.betOne() }), ("Deal with five coins", true, { self.maxBet() })])
    }
}
