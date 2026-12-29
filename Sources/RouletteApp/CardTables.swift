import Foundation
import simd
import BlackjackCore

/// A half-moon card table like the blackjack table (tools/blender_scene.py `half_table`): table-local
/// x across, z towards the players, the dealer's straight edge at z = -0.40, felt arc radius 1.0 round
/// (0, -0.40). Baccarat and Three Card Poker use the same furniture as blackjack with their own prints.
struct HalfTable: Sendable {
    let origin: SIMD3<Float>
    static let feltY: Float = 0.0008
    var shoeMouth = SIMD3<Float>(0.60, 0.07, -0.17)
    var tray = SIMD3<Float>(0, 0.03, -0.335)
    var discard = SIMD3<Float>(-0.66, 0.05, -0.29)

    func world(_ x: Float, _ z: Float, _ h: Float = 0) -> SIMD3<Float> { origin + SIMD3(x, Self.feltY + h, z) }
    func world(_ p: SIMD3<Float>) -> SIMD3<Float> { world(p.x, p.z, p.y) }
    func local(_ w: SIMD3<Float>) -> SIMD2<Float> { SIMD2(w.x - origin.x, w.z - origin.z) }

    /// A point on an arc round the dealer (angle 0 = straight towards the player).
    static func arc(_ r: Float, _ a: Float) -> SIMD2<Float> { SIMD2(sin(a) * r, -0.40 + cos(a) * r) }

    static func spec(_ key: String, fallback: SIMD3<Float>) -> (origin: SIMD3<Float>, lamp: SceneSpec.BlackjackSpec.Lamp?) {
        guard let s = try? Assets.spec(), let t = s.cardTables?[key] else { return (fallback, nil) }
        return (SIMD3(t.origin[0], t.origin[1], t.origin[2]), t.lamp)
    }
}

/// A card on a card table: dealt from the shoe on a low arc, lying in place, flipped, swept away.
struct TableCard {
    var card: Card
    var target: SIMD3<Float>          // local x, height, z
    var yaw: Float                    // resting yaw (pi/2 = turned sideways, as baccarat's third cards)
    var at: Double
    var faceUp: Bool
    var flipAt: Double?
    var jitter: Float
    /// Swept to the discard on its own (a folded hand); otherwise with the rest at `sweepAt`.
    var sweepAt: Double? = nil

    static func draw(_ cards: [TableCard], table: HalfTable, at t: Double, sweepAt: Double?) -> [BlackjackModel.CardDraw] {
        var out: [BlackjackModel.CardDraw] = []
        for (idx, d) in cards.enumerated() where t >= d.at {
            var yaw = d.yaw + d.jitter * 0.05
            let k = Float(min(1, (t - d.at) / 0.34))
            let e = 1 - (1 - k) * (1 - k)
            var p = simd_mix(table.shoeMouth, d.target, SIMD3(repeating: e))
            p.y += sin(k * .pi) * 0.035
            yaw += (1 - e) * 0.9
            var flip: Float = d.faceUp ? min(1, k * 1.3) : 0
            if let fa = d.flipAt {
                let f = Float(max(0, min(1, (t - fa) / 0.32)))
                flip = max(flip, f)
                p.y += sin(f * .pi) * 0.02
            }
            if let s = d.sweepAt ?? sweepAt {
                let q = Float(max(0, min(1, (t - s - (d.sweepAt == nil ? Double(idx) * 0.03 : 0)) / 0.45)))
                let qe = q * q * (3 - 2 * q)
                p = simd_mix(p, table.discard + SIMD3(0, Float(idx) * 0.0003, 0), SIMD3(repeating: qe))
                flip *= 1 - qe
                if q >= 1 { continue }
            }
            let roll = float4x4.rotation(angle: .pi * (1 - flip), axis: SIMD3(0, 0, 1))
            out.append(BlackjackModel.CardDraw(transform: float4x4.translation(table.world(p)) * float4x4.rotation(angle: yaw, axis: SIMD3(0, 1, 0)) * roll,
                                               tile: Cards.tile(d.card)))
        }
        return out
    }
}

/// Chips on a card table: stacks on the betting spots, and the end of the round (losers raked to the
/// tray, winners paid from the tray beside the bet, then both pushed back to the player).
enum TableChips {
    static func stack(_ amount: Int, at c: SIMD2<Float>, seed: Int, table: HalfTable,
                      transform: (Int, SIMD3<Float>) -> SIMD3<Float>? = { $1 }) -> [GameModel.ChipDraw] {
        var out: [GameModel.ChipDraw] = []
        for (i, d) in Chips.stack(amount).enumerated() {
            let h = (seed &* 31 &+ i &* 7919) & 0xFFFF
            let j = SIMD2<Float>(Float(h % 13 - 6), Float((h / 13) % 13 - 6)) * 0.00022
            let local = SIMD3<Float>(c.x + j.x, Float(i) * Chips.height, c.y + j.y)
            guard let q = transform(i, local) else { continue }
            out.append(GameModel.ChipDraw(position: table.world(q), angle: Float(h % 628) / 100, denomination: d))
        }
        return out
    }

    struct Settled { var spot: SIMD2<Float>; var stake: Int; var returned: Int; var seed: Int }

    /// u = seconds since the settlement started.
    static func settle(_ bets: [Settled], u: Double, table: HalfTable) -> [GameModel.ChipDraw] {
        var out: [GameModel.ChipDraw] = []
        let toTray: (Int, SIMD3<Float>) -> SIMD3<Float>? = { _, p in
            let k = Float((u - 0.2) / 0.6); if k >= 1 { return nil }
            let e = max(0, k); let sm = e * e * (3 - 2 * e)
            var q = simd_mix(p, table.tray, SIMD3(repeating: sm)); q.y += sin(sm * .pi) * 0.05; return q
        }
        let toPlayer: (Int, SIMD3<Float>) -> SIMD3<Float>? = { _, p in
            let k = Float((u - 1.6) / 0.7); if k >= 1 { return nil }
            let e = max(0, k); let sm = e * e * (3 - 2 * e)
            var q = simd_mix(p, SIMD3(p.x, p.y, 0.95), SIMD3(repeating: sm)); q.y += sin(sm * .pi) * 0.06; return q
        }
        for b in bets where b.stake > 0 {
            if b.returned == 0 {
                out += stack(b.stake, at: b.spot, seed: b.seed, table: table, transform: toTray)
            } else {
                out += stack(b.stake, at: b.spot, seed: b.seed, table: table, transform: toPlayer)
                let win = b.returned - b.stake
                if win > 0 {
                    out += stack(win, at: b.spot + SIMD2(0.046, 0.0), seed: b.seed + 50, table: table) { _, p in
                        let k = Float(max(0, min(1, (u - 0.3) / 0.6)))
                        let sm = k * k * (3 - 2 * k)
                        var q = simd_mix(table.tray + SIMD3(0, p.y, 0), p, SIMD3(repeating: sm))
                        q.y += sin(sm * .pi) * 0.05
                        return toPlayer(0, q)
                    }
                }
            }
        }
        return out
    }

    /// The top chip of a stack drops in when the bet changes.
    static func dropIn(_ amount: Int, changedAt: Double, t: Double) -> (Int, SIMD3<Float>) -> SIMD3<Float>? {
        let top = Chips.stack(amount).count - 1
        return { i, p in
            var q = p
            if i == top { let k = Float(min(1, max(0, (t - changedAt) / 0.14))); q.y += (1 - k * k) * 0.03 }
            return q
        }
    }
}

/// What every live card table gives the renderer and the pointer.
@MainActor protocol LiveCardTable: AnyObject {
    var table: HalfTable { get }
    var camera: String { get }
    var lamp: SceneSpec.BlackjackSpec.Lamp? { get }
    func cards(at t: Double) -> [BlackjackModel.CardDraw]
    func chips(at t: Double) -> [GameModel.ChipDraw]
    /// The betting spot under a table-local point, if any: centre and half extent for the hover glow.
    func hoverSpot(_ local: SIMD2<Float>) -> (center: SIMD2<Float>, radius: Float)?
    func click(_ local: SIMD2<Float>, remove: Bool)
}
