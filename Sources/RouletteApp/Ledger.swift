import SwiftUI
import Observation

/// What has been played at each table and machine: rounds, stakes, returns, the best single round.
struct LedgerLine: Codable, Equatable {
    var rounds = 0, staked = 0, returned = 0, best = 0
    var net: Int { returned - staked }
}

/// The ledger and the sound settings, opened from the lobby.
struct LedgerCard: View {
    let wallet: Wallet
    let close: () -> Void
    @State private var asking = false

    private var rows: [(String, LedgerLine)] {
        GameInfo.all.compactMap { g in wallet.ledger[g.id].map { (g.title, $0) } }.sorted { $0.1.rounds > $1.1.rounds }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Ledger").font(UI.font(20, .medium))
                Spacer()
                if !rows.isEmpty { HUDStyle.button(asking ? "Yes, start again" : "Start again") { if asking { wallet.clearLedger() }; asking.toggle() } }
                HUDStyle.button("Close", action: close)
            }
            if rows.isEmpty {
                Text("Nothing played yet. Every round you play is added up here.").foregroundStyle(UI.dim)
            } else {
                let sum = rows.reduce(into: LedgerLine()) { $0.rounds += $1.1.rounds; $0.staked += $1.1.staked; $0.returned += $1.1.returned; $0.best = max($0.best, $1.1.best) }
                ScrollView {
                    Grid(alignment: .trailing, horizontalSpacing: 26, verticalSpacing: 7) {
                        GridRow {
                            Text("Game").gridColumnAlignment(.leading); Text("Rounds"); Text("Staked"); Text("Returned"); Text("Best round"); Text("Balance")
                        }
                        .font(UI.font(12)).foregroundStyle(UI.dim)
                        ForEach(rows, id: \.0) { r in line(r.0, r.1) }
                        Rectangle().fill(UI.ink.opacity(0.2)).frame(height: 1).gridCellUnsizedAxes(.horizontal)
                        line("All games", sum).fontWeight(.medium)
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(maxHeight: 460)
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(UI.font(14)).monospacedDigit()
        .foregroundStyle(UI.ink)
        .padding(24)
        .frame(width: 660, alignment: .leading)
        .background(UI.solid, in: RoundedRectangle(cornerRadius: UI.radius))
    }

    private func line(_ name: String, _ l: LedgerLine) -> some View {
        GridRow {
            Text(name).lineLimit(1); Text(l.rounds.formatted()); Text(l.staked.formatted()); Text(l.returned.formatted()); Text(l.best.formatted())
            Text((l.net > 0 ? "+" : l.net < 0 ? "−" : "") + abs(l.net).formatted())
        }
    }
}

/// How loud the tables and the room are. Kept between sessions.
@MainActor @Observable final class SoundSettings {
    static let shared = SoundSettings()
    var tables: Double { didSet { save("soundTables", tables) } }
    var room: Double { didSet { save("soundRoom", room) } }
    @ObservationIgnored var apply: (() -> Void)?

    private init() {
        let d = UserDefaults.standard
        tables = d.object(forKey: "soundTables") as? Double ?? 1
        room = d.object(forKey: "soundRoom") as? Double ?? 1
    }
    private func save(_ k: String, _ v: Double) { if !Review.on { UserDefaults.standard.set(v, forKey: k) }; apply?() }
}

struct SoundCard: View {
    @Bindable var sound = SoundSettings.shared
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                Text("Sound").font(UI.font(20, .medium))
                Spacer()
                HUDStyle.button("Close", action: close)
            }
            row("Tables and machines", $sound.tables)
            row("The room", $sound.room)
        }
        .font(UI.font(14)).foregroundStyle(UI.ink)
        .padding(24).frame(width: 400, alignment: .leading)
        .background(UI.solid, in: RoundedRectangle(cornerRadius: UI.radius))
    }

    private func row(_ name: String, _ v: Binding<Double>) -> some View {
        HStack { Text(name).frame(width: 160, alignment: .leading); Level(value: v) }
    }
}

/// A plain level: a line and a knob.
private struct Level: View {
    @Binding var value: Double
    var body: some View {
        GeometryReader { g in
            let w = g.size.width - 14
            ZStack(alignment: .leading) {
                Rectangle().fill(UI.ink.opacity(0.25)).frame(height: 2)
                Rectangle().fill(UI.ink).frame(width: 7 + w * value, height: 2)
                Circle().fill(UI.ink).frame(width: 14, height: 14).offset(x: w * value)
            }
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { value = min(1, max(0, ($0.location.x - 7) / w)) })
        }
        .frame(height: 22)
        .accessibilityRepresentation { Slider(value: $value, in: 0...1) }
    }
}
