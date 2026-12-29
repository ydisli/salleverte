import Foundation
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import simd
import Observation
import QuartzCore
import BigSixCore
import BlackjackCore

/// The Big Six money wheel: a vertical wheel against the back wall, a betting table in front of it.
/// The table uses the HalfTable frame (x across, z towards the player). The layout is one row of seven
/// boxes; tools/gen_card_felts.swift prints the same.
enum BigSixLayout {
    static let order: [BigSixSymbol] = [.one, .two, .five, .ten, .twenty, .joker, .logo]
    static let boxW: Float = 0.24, z0: Float = -0.20, z1: Float = 0.12
    static func x0(_ k: Int) -> Float { -0.84 + Float(k) * boxW }
    static func center(_ s: BigSixSymbol) -> SIMD2<Float> {
        let k = order.firstIndex(of: s)!
        return SIMD2(x0(k) + boxW / 2, (z0 + z1) / 2 + 0.03)
    }
    static func symbol(at p: SIMD2<Float>) -> BigSixSymbol? {
        guard p.y >= z0, p.y <= z1 else { return nil }
        let k = Int(floor((p.x + 0.84) / boxW))
        return order.indices.contains(k) ? order[k] : nil
    }
}

@MainActor @Observable
final class BigSixModel: LiveCardTable {
    enum Phase: Equatable { case betting, spinning, paying }

    let wallet: Wallet
    @ObservationIgnored var audio: WheelAudio?
    @ObservationIgnored var setCamera: ((String) -> Void)?
    let table: HalfTable
    let camera = "bigsix"
    let lamp: SceneSpec.BlackjackSpec.Lamp?
    /// Wheel hub (app space); the wheel faces +z.
    let hub: SIMD3<Float>
    let radius: Float
    static let segmentAngle = 2 * Float.pi / Float(BigSix.segments.count)

    private(set) var phase: Phase = .betting
    private(set) var bets: [BigSixSymbol: Int] = [:]
    private(set) var lastBets: [BigSixSymbol: Int] = [:]
    private(set) var result: Int?
    private(set) var history: [BigSixSymbol] = []
    private(set) var lastWin = 0
    private(set) var summary: String?
    private(set) var notice: String?
    var chipIndex = 1

    @ObservationIgnored private var rng = SystemRandomNumberGenerator()
    @ObservationIgnored private var changedAt: [BigSixSymbol: Double] = [:]
    @ObservationIgnored private var spinAt: Double = -100
    @ObservationIgnored private var a0: Float = 0
    @ObservationIgnored private var a1: Float = 0
    @ObservationIgnored private var settled: [TableChips.Settled] = []
    @ObservationIgnored private var settleAt: Double = -100
    @ObservationIgnored private var forced: [Int] = []
    private let t0 = CACurrentMediaTime()
    func now() -> Double { CACurrentMediaTime() - t0 }
    static let spinSeconds: Float = 7.0

    init(wallet: Wallet) {
        self.wallet = wallet
        let s = (try? Assets.spec())?.bigsix
        let o = s?.origin ?? [3.7, 0, -10.2]
        table = HalfTable(origin: SIMD3(o[0], o[1], o[2]))
        hub = s.map { SIMD3($0.hub[0], $0.hub[1], $0.hub[2]) } ?? [3.7, 0.92, -11.15]
        radius = s?.radius ?? 0.6
        lamp = s?.lamp
        a0 = -Float(17) * Self.segmentAngle
        a1 = a0
    }

    var chipValue: Int { Chips.values[chipIndex] }
    var totalBet: Int { bets.values.reduce(0, +) }
    var canLeave: Bool { phase == .betting && totalBet == 0 }
    var statusLine: String {
        if let n = notice { return n }
        switch phase {
        case .betting: return summary ?? (totalBet == 0 ? "Bet on the symbol you think the leather will stop on" : UI.touch ? "Spin when your bets are down" : "Space spins the wheel")
        case .spinning: return "No more bets"
        case .paying: return summary ?? ""
        }
    }

    func flash(_ s: String) {
        notice = s
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1.8))
            if self.notice == s { self.notice = nil }
        }
    }

    func forceForReview(_ segs: [Int]) {
        guard ProcessInfo.processInfo.environment["ROULETTE_DEMO"] != nil else { return }
        forced = segs
    }

    func place(_ s: BigSixSymbol) {
        guard phase == .betting else { return }
        summary = nil
        let v = chipValue
        guard wallet.balance >= v else { flash("Not enough credits"); return }
        guard (bets[s] ?? 0) + v <= BigSix.tableMax else { flash("Table maximum is \(BigSix.tableMax.formatted())"); return }
        wallet.balance -= v
        bets[s, default: 0] += v
        changedAt[s] = now()
        audio?.schedule([(t: 0, strength: 0.4, kind: 8)], startingIn: 0)
    }

    func takeDown(_ s: BigSixSymbol) {
        guard phase == .betting, let v = bets[s] else { return }
        wallet.balance += v
        bets[s] = nil
    }

    func clear() {
        guard phase == .betting else { return }
        wallet.balance += totalBet
        bets = [:]
    }

    func rebet() {
        guard phase == .betting, bets.isEmpty, !lastBets.isEmpty else { return }
        let need = lastBets.values.reduce(0, +)
        guard wallet.balance >= need else { flash("Not enough credits to repeat"); return }
        wallet.balance -= need
        bets = lastBets
        for b in bets.keys { changedAt[b] = now() }
    }

    func topUp() { wallet.balance += Wallet.starting }

    /// Wheel angle (radians, clockwise as seen from the front). Segment k is under the flapper when
    /// angle = -k * segmentAngle (mod 2 pi).
    func wheelAngle(at t: Double) -> Float {
        let u = Float(t - spinAt) / Self.spinSeconds
        if u <= 0 { return a0 }
        if u >= 1 {
            // the flapper nudges it back a hair after it stops
            let e = Float(t - spinAt) - Self.spinSeconds
            return a1 + 0.010 * sin(min(e, 0.6) / 0.6 * .pi) * exp(-e * 3)
        }
        // decelerating like friction plus the flapper: velocity falls off to zero
        let e = 1 - pow(1 - u, 2.6)
        return a0 + (a1 - a0) * e
    }

    func spin() {
        guard phase == .betting else { return }
        guard totalBet > 0 else { flash("Place a bet first"); return }
        summary = nil
        lastBets = bets
        let k = forced.isEmpty ? BigSix.spin(using: &rng) : forced.removeFirst()
        result = k
        let t = now()
        a0 = wheelAngle(at: t)
        // land with the segment centred under the flapper (small random offset inside the segment)
        let seg = Self.segmentAngle
        let jitter = Float.random(in: -0.32...0.32, using: &rng) * seg
        var target = -Float(k) * seg + jitter
        let turns = Float(Int.random(in: 2...3, using: &rng)) * 2 * .pi
        // the wheel turns in the negative direction (counter-clockwise on the face)
        while target > a0 - turns { target -= 2 * .pi }
        a1 = target
        spinAt = t
        phase = .spinning
        setCamera?("bigsix_wheel")
        // a click each time a peg passes the flapper
        var ev: [(t: Float, strength: Float, kind: Int)] = []
        var last = floor(a0 / seg + 0.5)
        var s: Float = 0
        while s < Self.spinSeconds {
            let a = wheelAngle(at: t + Double(s))
            let n = floor(a / seg + 0.5)
            if n != last { ev.append((s, 0.55, 7)); last = n }
            s += 1.0 / 240
        }
        audio?.schedule(ev, startingIn: 0)
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(Double(Self.spinSeconds) + 0.9))
            self.resolve(k)
        }
    }

    private func resolve(_ k: Int) {
        let sym = BigSix.segments[k]
        history.insert(sym, at: 0)
        if history.count > 20 { history.removeLast() }
        var out: [TableChips.Settled] = []
        var won = 0, staked = 0
        for (i, s) in BigSixLayout.order.enumerated() {
            guard let v = bets[s] else { continue }
            let r = BigSix.returned(s, stake: v, segment: k)
            out.append(TableChips.Settled(spot: BigSixLayout.center(s), stake: v, returned: r, seed: i * 11 + 5))
            won += r; staked += v
        }
        settled = out
        settleAt = now()
        lastWin = won
        if staked > 0 { wallet.record("bigsix", staked: staked, returned: won) }
        let stop = sym == .joker || sym == .logo ? Self.name(sym) : sym.description.replacingOccurrences(of: "$", with: "")
        summary = "Stops on \(stop)  ·  pays \(sym.pays) to 1"
            + (won == 0 ? "  ·  no win" : won > staked ? "  ·  you win \((won - staked).formatted())"
               : won == staked ? "  ·  your stake back" : "  ·  \(won.formatted()) back of \(staked.formatted())")
        bets = [:]
        phase = .paying
        setCamera?("bigsix")
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(2.6))
            self.wallet.balance += won
            if won > 0 { self.audio?.schedule((0..<min(14, 3 + won / max(1, staked))).map { (Float($0) * 0.05, 0.4, 8) }, startingIn: 0) }
            try? await Task.sleep(for: .seconds(0.5))
            self.settled = []
            self.phase = .betting
        }
    }

    static func name(_ s: BigSixSymbol) -> String {
        switch s {
        case .joker: "Joker"
        case .logo: "Salle Verte star"
        default: s.description.replacingOccurrences(of: "$", with: "") + " credit" + (s == .one ? "" : "s")
        }
    }

    // MARK: LiveCardTable

    func cards(at t: Double) -> [BlackjackModel.CardDraw] { [] }

    func chips(at t: Double) -> [GameModel.ChipDraw] {
        var out: [GameModel.ChipDraw] = []
        for (i, s) in BigSixLayout.order.enumerated() {
            guard let v = bets[s] else { continue }
            out += TableChips.stack(v, at: BigSixLayout.center(s), seed: i * 11 + 5, table: table,
                                    transform: TableChips.dropIn(v, changedAt: changedAt[s] ?? -10, t: t))
        }
        if !settled.isEmpty { out += TableChips.settle(settled, u: t - settleAt, table: table) }
        return out
    }

    func hoverSpot(_ local: SIMD2<Float>) -> (center: SIMD2<Float>, radius: Float)? {
        guard phase == .betting, let s = BigSixLayout.symbol(at: local) else { return nil }
        return (BigSixLayout.center(s), 0.09)
    }

    func click(_ local: SIMD2<Float>, remove: Bool) {
        guard let s = BigSixLayout.symbol(at: local) else { return }
        remove ? takeDown(s) : place(s)
    }

    // MARK: wheel geometry (wheel-local: hub at the origin, face towards +z, y up)

    /// Flapper deflection (radians) for a wheel angle: a peg pushes it aside as it approaches the top,
    /// then slips past and the leather snaps back.
    func flapperAngle(at t: Double) -> Float {
        let a = wheelAngle(at: t)
        var p = (a / Self.segmentAngle + 0.5).truncatingRemainder(dividingBy: 1)
        if p < 0 { p += 1 }
        let x = p >= 0.5 ? p - 1 : p               // 0 = a peg right under the flapper; the wheel turns so x falls
        let push = x > 0 ? 1 - smoothstepF(0, 0.40, x) : 1 - smoothstepF(0, 0.07, -x)
        return -0.42 * push   // the top of the wheel moves left, so the peg pushes the leather left
    }

    func faceMesh() -> MeshData {
        var m = MeshData()
        let R = radius, rings = 24, seg = 216
        m.add([0, 0, 0.0], [0, 0, 1], [0.5, 0.5])
        for j in 1...rings {
            let r = R * Float(j) / Float(rings)
            for k in 0...seg {
                let a = Float(k) / Float(seg) * 2 * .pi
                let p = SIMD3<Float>(sin(a) * r, cos(a) * r, 0)
                m.add(p, [0, 0, 1], SIMD2(0.5 + p.x / (2 * R), 0.5 - p.y / (2 * R)))
            }
        }
        let W = UInt32(seg + 1)
        for k in 0..<UInt32(seg) { m.i += [0, 1 + k + 1, 1 + k] }
        for j in 0..<UInt32(rings - 1) {
            for k in 0..<UInt32(seg) {
                let a = 1 + j * W + k, b = a + W
                m.i += [a, a + 1, b, a + 1, b + 1, b]
            }
        }
        return m
    }

    /// The rim band, the brass edge ring, the pegs and the hub boss (they turn with the face).
    func trimMeshes() -> (rim: MeshData, brass: MeshData, pegs: MeshData) {
        let R = radius
        var rim = MeshData()
        let seg = 216
        for k in 0...seg {
            let a = Float(k) / Float(seg) * 2 * .pi
            let n = SIMD3<Float>(sin(a), cos(a), 0)
            rim.add(n * R + [0, 0, 0.004], n, [Float(k) / Float(seg), 0])
            rim.add(n * R + [0, 0, -0.07], n, [Float(k) / Float(seg), 1])
        }
        for k in 0..<UInt32(seg) { let i = k * 2; rim.i += [i, i + 1, i + 2, i + 1, i + 3, i + 2] }
        var brass = MeshData()
        var ring = LiveMesh.torus(major: R + 0.004, minor: 0.010, axisX: 0)
        ring = LiveMesh.rotated(ring, toFaceZ: true)
        brass.append(ring)
        brass.append(LiveMesh.tube(from: [0, 0, -0.02], to: [0, 0, 0.035], radius: 0.06, seg: 32))
        var pegs = MeshData()
        let n = BigSix.segments.count
        for k in 0..<n {
            let a = (Float(k) + 0.5) * Self.segmentAngle
            let p = SIMD3<Float>(sin(a), cos(a), 0) * (R - 0.022)
            pegs.append(LiveMesh.tube(from: p, to: p + [0, 0, 0.042], radius: 0.0045, seg: 10))
        }
        return (rim, brass, pegs)
    }

    /// The leather flapper hanging from its bracket at the top, pivot at the origin, pointing down.
    static func flapperMesh() -> MeshData {
        MeshBuilder.orientedBox(center: [0, -0.06, 0], er: [1, 0, 0], et: [0, 1, 0], half: [0.014, 0.06, 0.003])
    }

    var flapperPivot: SIMD3<Float> { hub + SIMD3(0, radius + 0.035, 0.026) }

    /// The printed face of the wheel: 54 segments with their symbols, a lacquered centre medallion.
    static func faceImage(size S: Int = 2048) -> CGImage {
        let c = SlotArt.canvas(S, S)
        let C = CGPoint(x: S / 2, y: S / 2), R = CGFloat(S) / 2
        func col(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor { SlotArt.col(r, g, b, a) }
        // outer lacquer band (where the pegs stand)
        c.setFillColor(col(0.10, 0.015, 0.02)); c.fillEllipse(in: CGRect(x: 0, y: 0, width: S, height: S))
        let n = BigSix.segments.count
        let rOut = R * 0.925, rIn = R * 0.34
        let seg = 2 * CGFloat.pi / CGFloat(n)
        for (k, sym) in BigSix.segments.enumerated() {
            let a0 = CGFloat(k) * seg - seg / 2 - .pi / 2, a1 = a0 + seg
            let path = CGMutablePath()
            path.addArc(center: C, radius: rOut, startAngle: a0, endAngle: a1, clockwise: false)
            path.addArc(center: C, radius: rIn, startAngle: a1, endAngle: a0, clockwise: true)
            path.closeSubpath()
            let base: CGColor = switch sym {
            case .one: col(0.86, 0.80, 0.66)
            case .two: col(0.10, 0.19, 0.31)
            case .five: col(0.72, 0.48, 0.12)
            case .ten: col(0.25, 0.29, 0.13)
            case .twenty: col(0.40, 0.045, 0.05)
            case .joker: col(0.05, 0.05, 0.055)
            case .logo: col(0.045, 0.20, 0.115)
            }
            c.addPath(path); c.setFillColor(base); c.fillPath()
            // printed paper: darker towards the hub
            c.saveGState(); c.addPath(path); c.clip()
            SlotArt.radial(c, C, rOut, [col(0, 0, 0, 0.25), col(0, 0, 0, 0.0)], [0.35, 0.8])
            c.restoreGState()
            c.addPath(path); c.setStrokeColor(col(0.30, 0.20, 0.08)); c.setLineWidth(3); c.strokePath()
            // the label, reading outwards
            c.saveGState()
            c.translateBy(x: C.x, y: C.y); c.rotate(by: a0 + seg / 2 + .pi / 2)
            let ink = sym == .one || sym == .five ? col(0.09, 0.06, 0.04) : col(0.90, 0.85, 0.72)
            switch sym {
            case .joker:
                for (k, l) in "JOKER".enumerated() { SlotArt.text(c, String(l), CGPoint(x: 0, y: -R * (0.86 - CGFloat(k) * 0.058)), size: R * 0.052, font: "Didot-Bold", fill: ink) }
                SlotArt.text(c, "★", CGPoint(x: 0, y: -R * 0.52), size: R * 0.07, font: "Didot", fill: col(0.70, 0.08, 0.07))
            case .logo:
                SlotArt.text(c, "★", CGPoint(x: 0, y: -R * 0.52), size: R * 0.07, font: "Didot", fill: ink)
            default:
                let v = sym.description.replacingOccurrences(of: "$", with: "")
                SlotArt.text(c, v, CGPoint(x: 0, y: -R * 0.80), size: R * (v.count > 1 ? 0.060 : 0.075), font: "Didot-Bold", fill: ink)
                SlotArt.text(c, v, CGPoint(x: 0, y: -R * 0.50), size: R * 0.040, font: "Didot", fill: ink)
            }
            c.restoreGState()
        }
        // brass bead between print and medallion; the medallion
        c.setStrokeColor(col(0.75, 0.56, 0.24)); c.setLineWidth(R * 0.012)
        c.strokeEllipse(in: CGRect(x: C.x - rIn, y: C.y - rIn, width: 2 * rIn, height: 2 * rIn))
        c.strokeEllipse(in: CGRect(x: C.x - rOut, y: C.y - rOut, width: 2 * rOut, height: 2 * rOut))
        c.setFillColor(col(0.035, 0.13, 0.08))
        c.fillEllipse(in: CGRect(x: C.x - rIn + 6, y: C.y - rIn + 6, width: 2 * rIn - 12, height: 2 * rIn - 12))
        // the house's name round the boss, letter by letter
        func ring(_ s: String, _ r: CGFloat, size: CGFloat, step: CGFloat, bottom: Bool) {
            let ch = Array(s)
            for (k, x) in ch.enumerated() {
                let a = (CGFloat(k) - CGFloat(ch.count - 1) / 2) * step
                c.saveGState(); c.translateBy(x: C.x, y: C.y); c.rotate(by: bottom ? -a : a)
                SlotArt.text(c, String(x), CGPoint(x: 0, y: bottom ? r : -r), size: size, font: "Didot-Bold", fill: col(0.82, 0.70, 0.44))
                c.restoreGState()
            }
        }
        ring("SALLE VERTE", rIn * 0.70, size: R * 0.058, step: 0.23, bottom: false)
        ring("BIG SIX", rIn * 0.70, size: R * 0.050, step: 0.23, bottom: true)
        return SlotArt.image(c)
    }
}

extension LiveMesh {
    /// Turns a mesh built round the x axis to lie round the z axis (x -> z).
    static func rotated(_ m: MeshData, toFaceZ: Bool) -> MeshData {
        var o = m
        for k in stride(from: 0, to: o.v.count, by: 8) {
            let (px, pz, nx, nz) = (o.v[k], o.v[k + 2], o.v[k + 3], o.v[k + 5])
            o.v[k] = -pz; o.v[k + 2] = px
            o.v[k + 3] = -nz; o.v[k + 5] = nx
        }
        return o
    }
}
