import Foundation
import AVFoundation
import os

/// The sound of the salon you are in, made procedurally: a low room tone, machines chiming somewhere
/// across the floor, chips clicking at other tables. No voices: the casino has no people in it.
/// Everything goes through a large-hall reverb so it sounds distant; the mix follows the camera.
final class RoomAmbience: @unchecked Sendable {
    struct Mix: Equatable {
        var tone: Float, chimes: Float, chips: Float
        static let grand = Mix(tone: 1.0, chimes: 0.35, chips: 0.6)
        static let cards = Mix(tone: 0.9, chimes: 0.22, chips: 0.85)
        static let prive = Mix(tone: 0.8, chimes: 0.15, chips: 1.0)
        static let machines = Mix(tone: 1.1, chimes: 1.0, chips: 0.12)
        /// At a table or a machine nothing else in the room is heard: no other machine's chimes, no other table's chips.
        static let seated = Mix(tone: 0, chimes: 0, chips: 0)
    }

    /// Which salon a camera stands in.
    static func mix(forCamera c: String) -> Mix {
        switch c {
        case "lobby_machines", "lobby_video": return .machines
        case "lobby_cards": return .cards
        case "lobby_poker": return .prive
        case let id where id.hasPrefix("lobby"): return .grand
        default: return .seated
        }
    }

    private let engine = AVAudioEngine()
    private let reverb = AVAudioUnitReverb()
    private var source: AVAudioSourceNode!
    private let lock = OSAllocatedUnfairLock()
    private var target = Mix.grand                  // guarded by lock

    // render-thread state
    private struct Voice { var t: Double; var freq: Float; var amp: Float; var decay: Float; var pan: Float; var bell: Bool; var phase: Float = 0 }
    private var voices: [Voice] = []
    private var mix = Mix.grand
    private var clock: Double = 0
    private var brown: Float = 0, lp: Float = 0
    private var rng: UInt32 = 0x9E37_79B9
    // a major pentatonic over two octaves: what cabinet jingles are mostly made of
    private let scale: [Float] = [523.25, 587.33, 659.25, 783.99, 880.0, 1046.5, 1174.7, 1318.5, 1568.0, 1760.0]

    init() {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        source = AVAudioSourceNode(format: fmt) { [unowned self] _, _, frameCount, abl in
            self.render(Int(frameCount), UnsafeMutableAudioBufferListPointer(abl))
            return noErr
        }
        reverb.loadFactoryPreset(.largeHall2)
        reverb.wetDryMix = 42
        engine.attach(source)
        engine.attach(reverb)
        engine.connect(source, to: reverb, format: fmt)
        engine.connect(reverb, to: engine.mainMixerNode, format: fmt)
        engine.mainMixerNode.outputVolume = 0.55
        wake()
    }
    func wake() {
        if !engine.isRunning, !Review.silent { try? engine.start() }
    }

    var volume: Float = 1 { didSet { engine.mainMixerNode.outputVolume = 0.55 * volume } }

    func set(camera: String) {
        let m = Self.mix(forCamera: camera)
        lock.withLockUnchecked { target = m }
    }

    @inline(__always) private func rand() -> Float {
        rng ^= rng << 13; rng ^= rng >> 17; rng ^= rng << 5
        return Float(rng) / Float(UInt32.max)
    }

    private func render(_ n: Int, _ buffers: UnsafeMutableAudioBufferListPointer) {
        let sr: Double = 48000
        let tgt = lock.withLockUnchecked { target }
        let dt = Float(n) / Float(sr)
        // glide between salons over about two seconds
        let k = min(1, dt / 2)
        mix.tone += (tgt.tone - mix.tone) * k
        mix.chimes += (tgt.chimes - mix.chimes) * k
        mix.chips += (tgt.chips - mix.chips) * k
        spawn(dt: dt)

        guard buffers.count >= 2, let L = buffers[0].mData?.assumingMemoryBound(to: Float.self),
              let R = buffers[1].mData?.assumingMemoryBound(to: Float.self) else { return }
        let t0 = clock
        for i in 0..<n {
            let t = t0 + Double(i) / sr
            // room tone: brown noise, darkened, very low
            brown = (brown + (rand() * 2 - 1) * 0.02) * 0.998
            lp += (brown - lp) * 0.03
            var l = lp * 0.1 * mix.tone, r = l
            var j = 0
            while j < voices.count {
                var v = voices[j]
                let age = Float(t - v.t)
                if age < 0 { j += 1; continue }
                let env = v.amp * exp(-age * v.decay)
                if env < 0.00005 { voices.remove(at: j); continue }
                v.phase += v.freq / Float(sr) * 2 * .pi
                let s: Float
                if v.bell {
                    // a bell-ish tone: the fundamental plus an inharmonic partial that dies sooner
                    s = env * (sin(v.phase) + 0.35 * sin(v.phase * 2.76) * exp(-age * 4))
                } else {
                    // a chip click: a short ring with a burst of noise on the attack
                    s = env * (sin(v.phase) * 0.5 + (rand() * 2 - 1) * exp(-age * 300))
                }
                l += s * (1 - v.pan)
                r += s * v.pan
                voices[j] = v
                j += 1
            }
            L[i] = tanh(l)
            R[i] = tanh(r)
        }
        clock = t0 + Double(n) / sr
    }

    /// Start new sounds at random, at rates set by the salon's mix.
    private func spawn(dt: Float) {
        let now = clock
        // a machine somewhere plays a short jingle
        if rand() < mix.chimes * 0.9 * dt {
            let pan = 0.15 + rand() * 0.7
            let amp = 0.010 + rand() * 0.018
            let notes = 2 + Int(rand() * 4)
            var idx = Int(rand() * Float(scale.count - 3))
            let step = 0.07 + Double(rand()) * 0.06
            for q in 0..<notes {
                voices.append(Voice(t: now + Double(q) * step, freq: scale[min(idx, scale.count - 1)], amp: amp, decay: 2.5 + rand() * 2, pan: pan, bell: true))
                idx += rand() < 0.75 ? 1 : 2
            }
        }
        // chips set down at another table: one to three clicks
        if rand() < mix.chips * 0.45 * dt {
            let pan = 0.1 + rand() * 0.8
            let clicks = 1 + Int(rand() * 3)
            for q in 0..<clicks {
                voices.append(Voice(t: now + Double(q) * (0.06 + Double(rand()) * 0.05), freq: 3200 + rand() * 1400, amp: 0.02 + rand() * 0.025, decay: 110, pan: pan, bell: false))
            }
        }
        // a dealer's hand riffling a stack: a quick run of soft clicks
        if rand() < mix.chips * 0.06 * dt {
            let pan = 0.2 + rand() * 0.6
            let n = 8 + Int(rand() * 8)
            for q in 0..<n {
                voices.append(Voice(t: now + Double(q) * 0.028, freq: 3600 + rand() * 900, amp: 0.008 + rand() * 0.006, decay: 160, pan: pan, bell: false))
            }
        }
    }

    /// For reviews (ROULETTE_AMBIENCE_WAV=path): `seconds` in each salon in turn, dry, written to a WAV.
    func writeReview(to path: String, seconds: Double = 12) throws -> (peak: Float, rms: [Float]) {
        let fmt = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
        let file = try AVAudioFile(forWriting: URL(fileURLWithPath: path), settings: fmt.settings)
        var peak: Float = 0, rms: [Float] = []
        for m in [Mix.grand, .cards, .prive, .machines] {
            lock.withLockUnchecked { target = m }
            mix = m
            var sum: Double = 0, count = 0
            for _ in 0..<Int(seconds * 48000 / 512) {
                let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: 512)!
                buf.frameLength = 512
                render(512, UnsafeMutableAudioBufferListPointer(buf.mutableAudioBufferList))
                let p = buf.floatChannelData![0]
                for i in 0..<512 { peak = max(peak, abs(p[i])); sum += Double(p[i] * p[i]) }
                count += 512
                try file.write(from: buf)
            }
            rms.append(Float(sqrt(sum / Double(count))))
        }
        return (peak, rms)
    }
}
