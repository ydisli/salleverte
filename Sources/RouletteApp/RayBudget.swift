import Foundation

/// The wheel's traced reflections are paid for in rays, and what a frame can afford depends on the chip and on the
/// size of the window. The wheel starts on one ray a pixel. A level that runs too slow is set aside for that size and
/// every larger one, for good (it is remembered between launches); a level that runs well inside the budget moves up
/// one step. Where not even one ray fits, the wheel shows the room's reflection, as on chips that cannot trace at all.
/// So the picture never swings between smooth and stuck, and at worst a frame or two is slow, once.
@MainActor final class RayBudget {
    /// Rays per pixel for brass and for lacquer, richest first. The last traces nothing.
    static let levels: [(metal: Float, coat: Float)] = [(14, 6), (5, 2), (2, 1), (1, 1), (0, 0)]
    /// A frame's time on the graphics chip that still allows 60 frames a second, with room for the rest of the Mac.
    static let budgetMS = 11.0
    private static let firstLevel = 3
    private static let key = "traceSlowAt"

    private let fixedFull: Bool
    private var level = RayBudget.firstLevel
    private var pixels = 0.0
    /// The time of a frame with nothing traced.
    private var plainMS = 8.0
    /// For each level, the smallest picture (in pixels) at which it ran too slow.
    private var slowAt: [Double]
    private var slowFrames = 0, easyFrames = 0

    /// `fixedFull`: stills for review and the store, which are drawn once and can take their time.
    init(fixedFull: Bool) {
        self.fixedFull = fixedFull
        let saved = UserDefaults.standard.array(forKey: Self.key) as? [Double] ?? []
        slowAt = Self.levels.indices.map { i in i < saved.count && i < Self.levels.count - 1 ? saved[i] : .infinity }
    }

    /// The rays for this frame's wheel, at this many pixels.
    func rays(pixels p: Double) -> (metal: Float, coat: Float) {
        if fixedFull { return Self.levels[0] }
        if p != pixels { pixels = p; slowFrames = 0; easyFrames = 0; set(allowed(from: Self.firstLevel), "new size") }
        return Self.levels[level]
    }

    /// Called with each finished frame's time on the graphics chip and the rays it was drawn with.
    func frame(ms: Double, rays: (metal: Float, coat: Float), pixels p: Double) {
        guard !fixedFull, p == pixels, ms > 0, ms < 5000 else { return }
        if rays.metal == 0 { plainMS += (ms - plainMS) * 0.1 }
        let now = Self.levels[level]
        guard rays.metal == now.metal, rays.coat == now.coat, rays.metal > 0 else { return }

        if ms > Self.budgetMS * 1.3 {
            easyFrames = 0
            slowFrames += ms > Self.budgetMS * 2 ? 2 : 1
            guard slowFrames >= 3 else { return }
            // too slow at this size: this level and every richer one are set aside here and at any larger size
            for i in 0...level { slowAt[i] = min(slowAt[i], pixels) }
            UserDefaults.standard.set(Array(slowAt.dropLast()), forKey: Self.key)
            set(allowed(from: level + 1), String(format: "%.1f ms", ms))
            slowFrames = 0
            return
        }
        slowFrames = 0
        // well inside the budget, and the next level's added rays predicted to fit: one step richer
        guard level > 0, pixels < slowAt[level - 1] else { return }
        let up = Self.levels[level - 1]
        let predicted = plainMS + max(0, ms - plainMS) * Double(up.metal + up.coat) / Double(now.metal + now.coat)
        easyFrames = predicted < Self.budgetMS * 0.8 ? easyFrames + 1 : 0
        if easyFrames >= 30 { set(level - 1, String(format: "%.1f ms", ms)); easyFrames = 0 }
    }

    private func set(_ l: Int, _ why: String) {
        if PerfLog.shared != nil { print(String(format: "RAYS %.0f %.0f at %.2f Mpx (%@)", Self.levels[l].metal, Self.levels[l].coat, pixels / 1e6, why)) }
        level = l
    }

    /// The richest level at `i` or below that has not run too slow at this size.
    private func allowed(from i: Int) -> Int {
        (i..<Self.levels.count).first { pixels < slowAt[$0] } ?? Self.levels.count - 1
    }
}
