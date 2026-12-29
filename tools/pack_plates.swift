// Packs the rendered plates (build_assets/plate_*.rplt, half-float RGBA) into BC6H, which the GPU reads directly:
// an eighth of the size and no visible loss under the film grain.
//   swiftc -O tools/pack_plates.swift -o build_assets/pack_plates && build_assets/pack_plates <in dir> <out dir> <camera>...
// One-region modes only (11 to 14): each 4 x 4 block is a line in colour with 16 steps along it.
import Foundation
import Metal

let weights: [Float] = [0, 4, 9, 13, 17, 21, 26, 30, 34, 38, 43, 47, 51, 55, 60, 64].map { $0 / 64 }
struct Mode { let id: UInt64, bits: Int, delta: Int }
let modes = [Mode(id: 0x0F, bits: 16, delta: 4), Mode(id: 0x0B, bits: 12, delta: 8), Mode(id: 0x07, bits: 11, delta: 9), Mode(id: 0x03, bits: 10, delta: 10)]

func unquantize(_ q: Int, _ bits: Int) -> Float {
    if bits >= 15 { return Float(q) }
    if q == 0 { return 0 }
    if q == (1 << bits) - 1 { return 65535 }
    return Float(((q << 16) + 0x8000) >> bits)
}
func quantize(_ v: Float, _ bits: Int) -> Int { min(max(Int(v) >> (16 - bits), 0), (1 << bits) - 1) }

struct Bits {
    var lo: UInt64 = 0, hi: UInt64 = 0, n = 0
    mutating func put(_ v: UInt64, _ count: Int) {
        for i in 0..<count { let b = (v >> UInt64(i)) & 1; if n < 64 { lo |= b << UInt64(n) } else { hi |= b << UInt64(n - 64) }; n += 1 }
    }
}

func encode(_ px: [SIMD3<Float>]) -> (UInt64, UInt64) {
    // px in the decoder's 16-bit space, where equal steps are equal ratios of light
    var mean = SIMD3<Float>.zero
    for p in px { mean += p }
    mean /= 16
    var axis = SIMD3<Float>(1, 1, 1)
    var c = [Float](repeating: 0, count: 6)
    for p in px { let d = (p - mean) / 256; c[0] += d.x * d.x; c[1] += d.x * d.y; c[2] += d.x * d.z; c[3] += d.y * d.y; c[4] += d.y * d.z; c[5] += d.z * d.z }
    for _ in 0..<6 {
        let a = SIMD3(c[0] * axis.x + c[1] * axis.y + c[2] * axis.z, c[1] * axis.x + c[3] * axis.y + c[4] * axis.z, c[2] * axis.x + c[4] * axis.y + c[5] * axis.z)
        let l = (a * a).sum().squareRoot(); if l < 1e-6 { break }; axis = a / l
    }
    axis /= max((axis * axis).sum().squareRoot(), 1e-6)
    var lo = Float.infinity, hi = -Float.infinity
    for p in px { let t = ((p - mean) * axis).sum(); lo = min(lo, t); hi = max(hi, t) }
    var e0 = mean + axis * lo, e1 = mean + axis * hi
    var best: (err: Float, a: SIMD3<Int>, b: SIMD3<Int>, idx: [Int], m: Mode)? = nil
    for pass in 0..<3 {
        e0 = e0.clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 65535)); e1 = e1.clamped(lowerBound: .zero, upperBound: SIMD3(repeating: 65535))
        var fit = [Int](repeating: 0, count: 16)
        for m in modes {
            var a = SIMD3<Int>.zero, b = SIMD3<Int>.zero
            for k in 0..<3 { a[k] = quantize(e0[k], m.bits); b[k] = quantize(e1[k], m.bits) }
            if m.delta < m.bits {
                let r = 1 << (m.delta - 1), d = b &- a
                if (0..<3).contains(where: { abs(d[$0]) >= r }) { continue }
            }
            let A = SIMD3(unquantize(a.x, m.bits), unquantize(a.y, m.bits), unquantize(a.z, m.bits)), B = SIMD3(unquantize(b.x, m.bits), unquantize(b.y, m.bits), unquantize(b.z, m.bits))
            let d = B - A, dd = max((d * d).sum(), 1e-6)
            var err: Float = 0, idx = [Int](repeating: 0, count: 16)
            for i in 0..<16 {
                let t = ((px[i] - A) * d).sum() / dd
                var g = 0, gd = Float.infinity
                for (j, w) in weights.enumerated() where abs(w - t) < gd { gd = abs(w - t); g = j }
                idx[i] = g; let q = A + d * weights[g] - px[i]; err += (q * q).sum()
            }
            fit = idx
            if best == nil || err < best!.err { best = (err, a, b, idx, m) }
        }
        if pass == 2 { break }
        // least squares: the ends that best explain the indices just chosen
        var s00: Float = 0, s01: Float = 0, s11: Float = 0, p0 = SIMD3<Float>.zero, p1 = SIMD3<Float>.zero
        for i in 0..<16 { let w = weights[fit[i]], v = 1 - w; s00 += v * v; s01 += v * w; s11 += w * w; p0 += px[i] * v; p1 += px[i] * w }
        let det = s00 * s11 - s01 * s01; if abs(det) < 1e-4 { break }
        e0 = (p0 * s11 - p1 * s01) / det; e1 = (p1 * s00 - p0 * s01) / det
    }
    var (_, a, b, idx, m) = best!
    if idx[0] >= 8 { swap(&a, &b); idx = idx.map { 15 - $0 } }        // the first index is stored without its top bit
    var o = Bits(); o.put(m.id, 5)
    for k in 0..<3 { o.put(UInt64(a[k] & 1023), 10) }
    for k in 0..<3 {
        if m.delta == m.bits { o.put(UInt64(b[k]), 10); continue }
        o.put(UInt64(bitPattern: Int64(b[k] - a[k])) & ((1 << UInt64(m.delta)) - 1), m.delta)
        for h in stride(from: m.bits - 1, through: 10, by: -1) { o.put(UInt64((a[k] >> h) & 1), 1) }
    }
    o.put(UInt64(idx[0]), 3)
    for i in 1..<16 { o.put(UInt64(idx[i]), 4) }
    return (o.lo, o.hi)
}

let args = CommandLine.arguments
let (input, output) = (args[1], args[2])
try FileManager.default.createDirectory(atPath: output, withIntermediateDirectories: true)
for name in args.dropFirst(3) {
    let raw = try Data(contentsOf: URL(fileURLWithPath: "\(input)/plate_\(name).rplt"))
    let w = Int(raw.withUnsafeBytes { $0.load(fromByteOffset: 4, as: UInt32.self) }), h = Int(raw.withUnsafeBytes { $0.load(fromByteOffset: 8, as: UInt32.self) })
    let half = raw.withUnsafeBytes { Array(UnsafeRawBufferPointer(rebasing: $0[16...]).bindMemory(to: UInt16.self)) }
    let bw = w / 4, bh = h / 4
    var out = [UInt64](repeating: 0, count: bw * bh * 2)
    out.withUnsafeMutableBufferPointer { o in
        nonisolated(unsafe) let o = o
        DispatchQueue.concurrentPerform(iterations: bh) { by in
            var px = [SIMD3<Float>](repeating: .zero, count: 16)
            for bx in 0..<bw {
                for y in 0..<4 { for x in 0..<4 {
                    let i = ((by * 4 + y) * w + bx * 4 + x) * 4
                    for k in 0..<3 { let v = half[i + k]; px[y * 4 + x][k] = v & 0x8000 != 0 ? 0 : Float(min(v, 0x7BFF)) * 64 / 31 + 1 }
                } }
                let e = encode(px); o[(by * bw + bx) * 2] = e.0; o[(by * bw + bx) * 2 + 1] = e.1
            }
        }
    }
    var d = Data("RPB6".utf8)
    for v in [UInt32(w), UInt32(h), 0] { withUnsafeBytes(of: v) { d.append(contentsOf: $0) } }
    out.withUnsafeBytes { d.append(contentsOf: $0) }
    try d.write(to: URL(fileURLWithPath: "\(output)/\(name).rpb"))

    // read it back through the GPU's own decoder and say how far it is from the render
    let dev = MTLCreateSystemDefaultDevice()!
    let td = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bc6H_rgbuFloat, width: w, height: h, mipmapped: false); td.usage = .shaderRead
    let t = dev.makeTexture(descriptor: td)!
    out.withUnsafeBytes { t.replace(region: MTLRegionMake2D(0, 0, w, h), mipmapLevel: 0, withBytes: $0.baseAddress!, bytesPerRow: bw * 16) }
    let lib = try dev.makeLibrary(source: "#include <metal_stdlib>\nusing namespace metal; kernel void k(texture2d<float> t [[texture(0)]], device float4* o [[buffer(0)]], uint2 g [[thread_position_in_grid]]) { o[g.y * t.get_width() + g.x] = t.read(g); }", options: nil)
    let pso = try dev.makeComputePipelineState(function: lib.makeFunction(name: "k")!), buf = dev.makeBuffer(length: w * h * 16, options: .storageModeShared)!
    let cb = dev.makeCommandQueue()!.makeCommandBuffer()!, ce = cb.makeComputeCommandEncoder()!
    ce.setComputePipelineState(pso); ce.setTexture(t, index: 0); ce.setBuffer(buf, offset: 0, index: 0)
    ce.dispatchThreads(MTLSize(width: w, height: h, depth: 1), threadsPerThreadgroup: MTLSize(width: 16, height: 16, depth: 1)); ce.endEncoding(); cb.commit(); cb.waitUntilCompleted()
    let r = buf.contents().bindMemory(to: SIMD4<Float>.self, capacity: w * h)
    var sum = 0.0, worst: Float = 0
    for i in 0..<(w * h) {
        for k in 0..<3 {
            let want = Float(Float16(bitPattern: half[i * 4 + k])), e = abs(max(r[i][k], 0).squareRoot() - max(want, 0).squareRoot()); sum += Double(e * e); worst = max(worst, e)
        }
    }
    print("PACKED \(name) \(d.count / 1024) KB, mean error \(String(format: "%.4f", (sum / Double(w * h * 3)).squareRoot())), worst \(String(format: "%.2f", worst))")
}
