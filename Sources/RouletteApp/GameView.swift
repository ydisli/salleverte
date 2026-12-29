import SwiftUI
import MetalKit
#if os(macOS)
import AppKit
#else
import UIKit
#endif
import RouletteCore
import BlackjackCore
import CrapsCore
import VideoPokerCore

#if os(macOS)
final class TrackingMTKView: MTKView {
    private var reviewTimer: Timer?
    override func viewWillMove(toWindow w: NSWindow?) {
        super.viewWillMove(toWindow: w)
        if Review.on { w?.alphaValue = 0; w?.ignoresMouseEvents = true }
    }
    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard Review.on, reviewTimer == nil, window != nil else { return }
        window?.orderOut(nil)
        isPaused = true; enableSetNeedsDisplay = false; autoResizeDrawable = false
        drawableSize = CGSize(width: Review.size.width * (Review.scale ?? 1.6), height: Review.size.height * (Review.scale ?? 1.6))
        reviewTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.window?.orderOut(nil); self?.draw() }
        }
        let limit = ProcessInfo.processInfo.environment["ROULETTE_SPINS"] != nil ? 900.0 : 60   // a run of spins takes minutes
        DispatchQueue.main.asyncAfter(deadline: .now() + limit) { print("REVIEW gave up"); exit(3) }
    }
    var onMouse: ((SIMD2<Float>) -> Void)?
    var onClick: ((SIMD2<Float>, Bool) -> Void)?
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: bounds, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
    }
    private func ndc(_ event: NSEvent) -> SIMD2<Float> {
        let p = convert(event.locationInWindow, from: nil)
        return SIMD2(Float(p.x / bounds.width) * 2 - 1, Float(p.y / bounds.height) * 2 - 1)
    }
    override func mouseMoved(with event: NSEvent) { onMouse?(ndc(event)) }
    override func mouseDragged(with event: NSEvent) { onMouse?(ndc(event)) }
    override func mouseDown(with event: NSEvent) { onClick?(ndc(event), event.modifierFlags.contains(.control)) }
    override func rightMouseDown(with event: NSEvent) { onClick?(ndc(event), true) }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

extension MetalView: NSViewRepresentable {
    func makeNSView(context: Context) -> TrackingMTKView { make() }
    func updateNSView(_ nsView: TrackingMTKView, context: Context) {}
}
#else
extension MetalView: UIViewRepresentable {
    func makeUIView(context: Context) -> TouchMTKView { make() }
    func updateUIView(_ v: TouchMTKView, context: Context) {}
}
#endif

/// The 3D view and what the pointer, or a finger, does on it.
struct MetalView {
    let casino: CasinoModel
    var model: GameModel { casino.roulette }
    @MainActor static var renderer: Renderer?

    #if os(macOS)
    typealias HostView = TrackingMTKView
    #else
    typealias HostView = TouchMTKView
    #endif

    @MainActor private func make() -> HostView {
        let v = HostView()
        do {
            let r = try Renderer(view: v, model: model)
            MetalView.renderer = r
            r.blackjack = casino.blackjack
            r.casino = casino
            r.craps = casino.craps
            r.cardTables = [casino.baccarat, casino.threecard, casino.sicbo, casino.bigsix] + HouseCardModel.Kind.allCases.map { casino.house($0) } + [casino.holdem]
            r.sicbo = casino.sicbo
            r.bigsix = casino.bigsix
            v.delegate = r
            let env = ProcessInfo.processInfo.environment
            if let snap = env["ROULETTE_SNAP"], let at = snap.split(separator: "@").last {
                let path = String(snap.split(separator: "@").first!)
                if at.hasPrefix("p"), let rel = Double(at.dropFirst()) {
                    r.snapshot = (path, 1e9); r.snapshotAfterPayout = rel
                } else if let t = Double(at) { r.snapshot = (path, t) }
            }
            if let cam = env["ROULETTE_CAMERA"] { casino.startAtTable(camera: cam) }
            if let e = env["ROULETTE_EXPOSURE"].flatMap(Float.init) { r.exposure = e }
            if env["ROULETTE_DEMO"] != nil {
                // a believable set of bets, for screenshots and reviews
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                    if let c = env["ROULETTE_CALL"]?.split(separator: ",").compactMap({ Double($0) }), c.count == 2 {
                        model.place(at: BettingLayout.Point(c[0], c[1])); return
                    }
                    let bets: [(EuropeanRoulette.Bet, Int, Int)] = [
                        (.straight(17), 2, 2), (.split(17, 20), 1, 3), (.corner(25, 26, 28, 29), 3, 1), (.straight(0), 1, 4),
                        (.red, 4, 1), (.red, 3, 2), (.dozen(2), 3, 3), (.street(row: 11), 2, 2), (.column(3), 0, 7), (.odd, 5, 1),
                    ]
                    for (b, chip, n) in bets { model.chipIndex = chip; for _ in 0..<n { model.place(b) } }
                    model.chipIndex = 2
                }
            }
            if let p = env["ROULETTE_POINTER"]?.split(separator: ",").compactMap({ Float($0) }), p.count == 2 { r.mouse = SIMD2(p[0], p[1]) }
            if env["ROULETTE_BJ_DEMO"] != nil {
                // a bet in the circle and a deal, for reviews
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let bj = casino.blackjack
                    bj.chipIndex = 3; bj.addChip(); bj.chipIndex = 2; bj.addChip(); bj.addChip()
                    if env["ROULETTE_BJ_DEMO"] == "deal" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { bj.deal() } }
                    if let ranks = env["ROULETTE_BJ_SHOE"]?.split(separator: ",").compactMap({ Int($0) }) { bj.stackForReview(ranks) }
                    if env["ROULETTE_BJ_DEMO"] == "split" {
                        // 8 8 against a 6: split, then double the first hand
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { bj.deal() }
                        var step = 0
                        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                            MainActor.assumeIsolated {
                                guard bj.phase == .playing, !bj.busy else { return }
                                switch step {
                                case 0: bj.act(.split)
                                case 1: bj.act(.double)
                                default: bj.act(.stand)
                                }
                                step += 1
                            }
                        }
                    }
                    if env["ROULETTE_BJ_DEMO"] == "stand" {
                        // deal, decline insurance, stand: a whole hand to the payout
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { bj.deal() }
                        Timer.scheduledTimer(withTimeInterval: 0.25, repeats: true) { _ in
                            MainActor.assumeIsolated {
                                if bj.legal.contains(.declineInsurance) { bj.act(.declineInsurance) }
                                else if bj.legal.contains(.stand) { bj.act(.stand) }
                            }
                        }
                    }
                }
            }
            if let mode = env["ROULETTE_SLOT_DEMO"] {
                // pull the lever for reviews; ROULETTE_SLOT_STOPS=a,b,c (with ROULETTE_DEMO) fixes where the reels land
                let sl = casino.reelSlot(env["ROULETTE_CAMERA"] ?? "") ?? casino.reelSlot("classic")!
                if let s = env["ROULETTE_SLOT_STOPS"]?.split(separator: ",").compactMap({ Int($0) }) { sl.forceForReview(s) }
                sl.selectDenomination(2)
                if mode == "max" { sl.betOne(); sl.betOne() }
                if mode != "idle" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { sl.pull() } }
            }
            if env["ROULETTE_DICE_STATS"] != nil {
                // where simulated throws come to rest, for tuning
                var g = SystemRandomNumberGenerator()
                var xs: [Float] = [], ts: [Float] = []
                for _ in 0..<200 {
                    let d = DiceThrow.make(roll: Roll(3, 4), from: CrapsTable.diceHome, using: &g)
                    for i in 0..<2 { xs.append(d.keys[i].last!.p.x) }
                    ts.append(d.duration)
                }
                xs.sort(); ts.sort()
                print("REST x p10 \(xs[40]) p50 \(xs[200]) p90 \(xs[360]) max \(xs.last!)  duration p50 \(ts[100]) p90 \(ts[180])")
                exit(0)
            }
            if let mode = env["ROULETTE_CRAPS_DEMO"] {
                // bets and rolls for reviews; ROULETTE_CRAPS_ROLLS=a-b,a-b (with ROULETTE_DEMO) fixes the dice
                let cr = casino.craps
                let rolls = (env["ROULETTE_CRAPS_ROLLS"] ?? "").split(separator: ",").compactMap { s -> Roll? in
                    let p = s.split(separator: "-").compactMap { Int($0) }
                    return p.count == 2 ? Roll(p[0], p[1]) : nil
                }
                cr.forceForReview(rolls)
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    cr.chipIndex = 2; cr.place(.pass); cr.place(.field)
                    cr.chipIndex = 1; cr.place(.hard(8)); cr.place(.seven)
                    cr.chipIndex = 2
                    if mode == "point" || mode == "roll" || mode == "two" { cr.roll() }
                }
                if mode == "two" || mode == "point" {
                    // once the point is on: odds, a come bet, place 6 and 8; then roll again for "two"
                    DispatchQueue.main.asyncAfter(deadline: .now() + 7.0) {
                        cr.addOdds(); cr.addOdds(); cr.place(.come); cr.chipIndex = 3; cr.place(.number(6)); cr.place(.number(8)); cr.chipIndex = 2
                        if mode == "two" { cr.roll() }
                    }
                }
            }
            if let dir = env["ROULETTE_EXPORT_ART"] { CabinetArt.exportAll(to: dir); exit(0) }
            if let path = env["ROULETTE_AMBIENCE_WAV"] {
                let r = try? RoomAmbience().writeReview(to: path)
                print("AMBIENCE peak", r?.peak ?? -1, "rms grand/cards/prive/machines", r?.rms ?? [])
                exit(0)
            }
            if let mode = env["ROULETTE_SCREEN_DEMO"] {
                // machines with a screen, for reviews: "spin" / "pays" on a slot (ROULETTE_SLOT_STOPS fixes the reels),
                // "deal" / "draw" on a poker machine, "mark" / "play" on keno
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    let g = casino.liveScreenGame
                    if let vs = g as? VideoSlotModel {
                        if let s = env["ROULETTE_SLOT_STOPS"]?.split(separator: ",").compactMap({ Int($0) }) { vs.forceForReview(s) }
                        mode == "pays" ? vs.togglePays() : vs.spin()
                    }
                    if let vp = g as? VideoPokerModel {
                        vp.stackForReview([Card(1, .spades), Card(13, .spades), Card(4, .hearts), Card(12, .spades), Card(11, .spades),
                                           Card(10, .spades), Card(7, .clubs)])
                        vp.deal()
                        if mode == "draw" {
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { for i in [0, 1, 3, 4] { vp.toggleHold(i) } }
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) { vp.draw() }
                        }
                    }
                    if let k = g as? KenoModel {
                        // eight spots; the forced draw catches six of them
                        k.forceForReview(marked: [7, 12, 23, 34, 41, 55, 62, 78], draw: [12, 3, 55, 19, 7, 66, 41, 28, 80, 34, 9, 50, 23, 71, 15, 44, 2, 60, 37, 69])
                        if mode == "play" { k.play() }
                    }
                }
            }
            if let mode = env["ROULETTE_TABLE_DEMO"] {
                // sic bo and big six reviews: bets, then "roll" turns the cage / spins the wheel
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let sb = casino.sicbo, bs = casino.bigsix
                    sb.chipIndex = 2; sb.place(.big); sb.place(.total(11)); sb.chipIndex = 1; sb.place(.single(4)); sb.place(.combination(2, 5)); sb.place(.triple(6))
                    bs.chipIndex = 2; bs.place(.one); bs.place(.five); bs.chipIndex = 1; bs.place(.joker)
                    if mode == "roll" {
                        sb.forceForReview([[4, 4, 3]]); bs.forceForReview([30])
                        let cam = env["ROULETTE_CAMERA"] ?? ""
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { cam.hasPrefix("bigsix") ? bs.spin() : sb.crank() }
                    }
                }
            }
            if let mode = env["ROULETTE_CARD_DEMO"] {
                // baccarat / three card poker reviews: bets, then a deal ("deal"), and for three card a play ("play")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let b = casino.baccarat, tc = casino.threecard
                    b.chipIndex = 3; b.place(.banker); b.chipIndex = 2; b.place(.banker); b.place(.tie); b.place(.playerPair)
                    tc.chipIndex = 3; tc.place(.ante); tc.chipIndex = 2; tc.place(.pairPlus)
                    if mode != "idle" { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { b.deal(); tc.deal() } }
                    if mode == "play" { DispatchQueue.main.asyncAfter(deadline: .now() + 3.6) { tc.playHand() } }
                }
            }
            if let mode = env["ROULETTE_HOUSE_DEMO"], let k = HouseCardModel.Kind(rawValue: env["ROULETTE_CAMERA"] ?? "") {
                // house card game reviews: bets ("bet"), a deal ("deal"), and the main decision ("play")
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
                    let g = casino.house(k)
                    g.stackForReview(HouseCardModel.demoDeck(k))
                    switch k {
                    case .uth: g.chipIndex = 3; g.place("ante"); g.chipIndex = 2; g.place("trips")
                    case .caribbean: g.chipIndex = 3; g.place("ante"); g.chipIndex = 2; g.place("ante")
                    case .letitride: g.chipIndex = 3; g.place("1")
                    case .dragontiger: g.chipIndex = 3; g.place("dragon"); g.chipIndex = 2; g.place("tie"); g.chipIndex = 1; g.place("suitedTie")
                    case .war: g.chipIndex = 3; g.place("bet"); g.chipIndex = 1; g.place("tie")
                    case .mississippi: g.chipIndex = 3; g.place("ante")
                    }
                    guard mode != "bet" else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { g.deal() }
                    guard mode == "play" else { return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { g.actions.first { $0.prominent && $0.enabled }?.run() }
                    if k == .letitride { DispatchQueue.main.asyncAfter(deadline: .now() + 5.0) { g.actions.first { $0.prominent && $0.enabled }?.run() } }
                }
            }
            if let mode = env["ROULETTE_HOLDEM_DEMO"], env["ROULETTE_CAMERA"] == "holdem" {
                // Hold'em reviews: a set hand; "showdown" calls everything down
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { casino.holdem.startDemo(showdown: mode == "showdown") }
            }
            if let enterAt = env["ROULETTE_ENTER_AT"].flatMap(Double.init) {        // scripted "sit down" for reviews
                DispatchQueue.main.asyncAfter(deadline: .now() + enterAt) { casino.enter(GameInfo.all[0]) }
            }
            if let spinAt = env["ROULETTE_AUTOSPIN"].flatMap(Double.init) {
                DispatchQueue.main.asyncAfter(deadline: .now() + spinAt) { model.spin() }
            }
            Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                MainActor.assumeIsolated {
                    guard env["ROULETTE_PERF"] != nil else { return }
                    print(String(format: "GPU %.2f ms, %@, wheel sound %.2f", r.frameTimeMS, "\(model.phase)", model.audio.rollingSpeed())); fflush(stdout)
                }
            }
            v.onMouse = { [weak r] m in
                r?.mouse = m
                // the cabinet's own keys and lever answer to a click
                guard let r, let g = casino.liveMachine else { return }
                let lever = casino.liveReelSlot.flatMap { r.project($0.machine.knobRest) }.map { simd_distance($0, m) < 0.07 } ?? false
                #if os(macOS)
                (r.machineKey(g.machineID, at: m) != nil || lever ? NSCursor.pointingHand : .arrow).set()
                #else
                _ = lever
                #endif
            }
            v.onClick = { [weak r, weak v] ndc, remove in
                _ = v
                guard let r else { return }
                if casino.screen == .lobby {                      // a machine looked at from the list: step up to it
                    if let g = GameInfo.all.first(where: { $0.id == casino.preview }) { casino.enter(g) }
                    return
                }
                if let m = casino.liveMachine {
                    if let k = r.machineKey(m.machineID, at: ndc) { m.pressKey(k); return }
                    if let sl = casino.liveReelSlot {
                        // the lever, anywhere along its arm, or the reels themselves
                        if r.onLever(sl.machine, at: ndc) { sl.pull(); return }
                        if r.covers(sl.machine.window, sl.machine.halfSize, ndc) { sl.pull() }
                    } else if let g = casino.liveScreenGame {
                        let (eye, dir) = r.ray(ndc: ndc)
                        if let uv = g.frame.uv(eye: eye, dir: dir) { g.click(uv: uv) }
                    }
                    return
                }
                if let t = casino.liveCardTable {
                    guard let w = r.feltWorld(ndc: ndc) else { return }
                    t.click(t.table.local(w), remove: remove)
                    return
                }
                if casino.screen == .craps {
                    #if os(macOS)
                    let shift = NSEvent.modifierFlags.contains(.shift)
                    #else
                    let shift = v?.shiftDown ?? false
                    #endif
                    guard let w = r.feltWorld(ndc: ndc), let s = CrapsTable.spot(at: CrapsTable.local(w)) else { return }
                    if remove { casino.craps.takeDown(s) } else { casino.craps.place(s, odds: shift) }
                    return
                }
                if casino.screen == .blackjack {
                    guard let w = r.feltWorld(ndc: ndc), casino.blackjack.isOnCircle(BlackjackTable.local(w)) else { return }
                    if remove { casino.blackjack.removeChip() } else { casino.blackjack.addChip() }
                    return
                }
                guard casino.screen == .roulette, model.cameraName == "betting", let p = r.feltPoint(ndc: ndc) else { return }
                if remove { model.remove(at: p) } else { model.place(at: p) }
            }
        } catch {
            fatalError("Renderer failed: \(error)")
        }
        #if os(iOS)
        v.onKey = { casino.pressed($0) }
        v.onPull = { from in
            guard let r = MetalView.renderer, casino.liveMachine != nil, let sl = casino.liveReelSlot, r.onLever(sl.machine, at: from) else { return false }
            sl.pull()
            return true
        }
        #endif
        return v
    }
}
