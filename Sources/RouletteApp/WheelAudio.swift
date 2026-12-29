import Foundation
import AVFoundation
import QuartzCore
import os

/// Procedural wheel sound driven by the actual simulation: a rolling rumble that follows the ball's
/// speed and contact, and a click for every recorded impact (diamond, fret, rotor).
final class WheelAudio: @unchecked Sendable {
    private let engine = AVAudioEngine()
    private var source: AVAudioSourceNode!
    private let lock = OSAllocatedUnfairLock()

    // shared state (guarded by lock)
    private var rollSpeed: Float = 0        // m/s relative to the surface it rolls on
    private var rollOnTrack: Float = 0      // 1 on the wooden track, 0 on the rotor
    private var pending: [(at: Double, strength: Float, kind: Int)] = []
    private var clock: Double = 0           // audio time in seconds

    // render-thread state
    private var voices: [(t: Double, amp: Float, freq: Float, decay: Float, phase: Float, noise: Float)] = []
    private var lp1: Float = 0, lp2: Float = 0, bp: Float = 0, smoothSpeed: Float = 0
    private var rngState: UInt32 = 0x1234_5678

    init() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        source = AVAudioSourceNode(format: fmt) { [unowned self] _, _, frameCount, abl in
            self.render(Int(frameCount), UnsafeMutableAudioBufferListPointer(abl))
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 0.8
        #if os(iOS)
        // the silent switch is respected, and the player's own music goes on
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: .mixWithOthers)
        #endif
        wake()
    }
    /// Starts the sound, or starts it again after a call or another app has stopped it.
    func wake() {
        if !engine.isRunning, !Review.silent { try? engine.start() }
    }

    var volume: Float = 1 { didSet { engine.mainMixerNode.outputVolume = 0.8 * volume } }
    var now: Double { lock.withLockUnchecked { clock } }

    /// When the picture last gave the ball's speed: a rumble only lasts while frames keep coming.
    private var updatedAt: Double = 0

    func update(speed: Float, onTrack: Bool) {
        let at = CACurrentMediaTime()
        lock.withLockUnchecked { rollSpeed = speed; rollOnTrack = onTrack ? 1 : 0; updatedAt = at }
    }

    /// The speed the rumble follows: nothing once the picture has stopped telling it for a quarter of a second.
    func rollingSpeed(at now: Double = CACurrentMediaTime()) -> Float {
        lock.withLockUnchecked { now - updatedAt > 0.25 ? 0 : rollSpeed }
    }

    /// Schedule impacts relative to now (seconds from now).
    func schedule(_ impacts: [(t: Float, strength: Float, kind: Int)], startingIn delay: Double) {
        lock.withLockUnchecked {
            let base = clock + delay
            pending += impacts.map { (base + Double($0.t), $0.strength, $0.kind) }
            pending.sort { $0.at < $1.at }
        }
    }

    func cancelPending() { lock.withLockUnchecked { pending.removeAll() } }

    @inline(__always) private func rand() -> Float {
        rngState ^= rngState << 13; rngState ^= rngState >> 17; rngState ^= rngState << 5
        return Float(rngState) / Float(UInt32.max) * 2 - 1
    }

    private func render(_ n: Int, _ buffers: UnsafeMutableAudioBufferListPointer) {
        let sr: Double = 48000
        let wall = CACurrentMediaTime()
        let (speed, track, t0, starts): (Float, Float, Double, [(Double, Float, Int)]) = lock.withLockUnchecked {
            var st: [(Double, Float, Int)] = []
            let begin = clock
            let end = clock + Double(n) / sr
            while let f = pending.first, f.at < end { st.append((f.at, f.strength, f.kind)); pending.removeFirst() }
            clock = end
            return (wall - updatedAt > 0.25 ? 0 : rollSpeed, rollOnTrack, begin, st)
        }
        for s in starts {
            let st = min(1, s.1)
            switch s.2 {
            case 1: voices.append((s.0, 0.55 * st, 3100, 55, 0, 0.5))    // diamond: bright clack
            case 2: voices.append((s.0, 0.45 * st, 2400 + Float.random(in: -300...300), 70, 0, 0.35)) // fret: metallic tick
            case 3: voices.append((s.0, 0.40 * st, 950, 45, 0, 0.6))     // rotor wood: thock
            case 4: voices.append((s.0, 0.55 * st, 3600 + Float.random(in: -500...500), 120, 0, 0.75)) // clay chip on chip/felt
            case 5: voices.append((s.0, 0.30 * st, 1500 + Float.random(in: -200...200), 28, 0, 0.97)) // card landing on felt: a soft papery slap
            case 6: voices.append((s.0, 0.60 * st, 160, 30, 0, 0.45))                                  // reel brake: a heavy clunk
                    voices.append((s.0, 0.25 * st, 2100, 90, 0, 0.6))
            case 7: voices.append((s.0, 0.22 * st, 1900 + Float.random(in: -250...250), 180, 0, 0.55)) // ratchet / reel whirr tick
            case 8: voices.append((s.0, 0.40 * st, 4300 + Float.random(in: -700...700), 45, 0, 0.25))  // coin into the steel tray
            case 9: voices.append((s.0, 0.35 * st, 1100 + Float.random(in: -200...200), 60, 0, 0.55))   // die on the felt: a muffled knock
            case 10: voices.append((s.0, 0.50 * st, 520 + Float.random(in: -90...90), 50, 0, 0.6))      // die into the rubber pyramids
            default: voices.append((s.0, 0.25 * st, 700, 40, 0, 0.7))    // track bump
            }
        }
        guard buffers.count >= 2, let L = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let R = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        for i in 0..<n {
            let t = t0 + Double(i) / sr
            // rolling rumble: band-limited noise whose loudness and colour follow speed
            smoothSpeed += (speed - smoothSpeed) * 0.0005
            let sp = smoothSpeed
            let x = rand()
            lp1 += (x - lp1) * (0.02 + 0.03 * min(sp, 5) / 5)
            lp2 += (lp1 - lp2) * 0.05
            let flutter = 0.75 + 0.25 * sin(Float(t) * (8 + sp * 9) * 2 * .pi)
            let rollAmp = min(1, sp / 4.5) * (0.30 + 0.25 * track) * flutter
            var out = (lp1 - lp2) * 6 * rollAmp
            // impact voices: decaying resonators with a noise transient
            var k = 0
            while k < voices.count {
                var v = voices[k]
                let dt = Float(t - v.t)
                if dt < 0 { k += 1; continue }
                let env = v.amp * exp(-dt * v.decay)
                if env < 0.0005 { voices.remove(at: k); continue }
                v.phase += v.freq / Float(sr) * 2 * .pi
                out += env * (sin(v.phase) * (1 - v.noise) + rand() * v.noise * exp(-dt * 400))
                voices[k] = v
                k += 1
            }
            out = tanh(out * 0.9)
            L[i] = out
            R[i] = out
        }
    }
}
