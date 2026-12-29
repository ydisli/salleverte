import Foundation
import QuartzCore
import os
import Darwin

/// ROULETTE_PERF (reviews only): one line a second with the longest gap between frames, the processor's and the
/// graphics chip's time per frame, and any view picture read from disk inside a frame.
@MainActor final class PerfLog {
    static let shared: PerfLog? = ProcessInfo.processInfo.environment["ROULETTE_PERF"] != nil ? PerfLog() : nil

    private var lastFrame = 0.0, windowStart = 0.0
    private var gaps: [Double] = [], cpu: [Double] = []
    private var readsInFrame = 0, readMS = 0.0
    private let gpu = OSAllocatedUnfairLock<[Double]>(initialState: [])
    /// The whole run, for the summary printed at the end.
    private var allGaps: [Double] = [], allCPU: [Double] = [], allGPU: [Double] = [], allReads = 0

    func frame(start: Double, end: Double, label: String) {
        if lastFrame > 0 { gaps.append((start - lastFrame) * 1000) }
        lastFrame = start
        cpu.append((end - start) * 1000)
        if windowStart == 0 { windowStart = start }
        guard end - windowStart >= 1 else { return }
        let g = gpu.withLock { v in defer { v.removeAll() }; return v }
        func pct(_ a: [Double], _ p: Double) -> Double { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Double(a.count) * p))] }
        print(String(format: "PERF %@ frames %d  gap max %.1f ms  cpu median %.2f max %.2f ms  gpu median %.2f max %.2f ms  disk reads in frame %d (%.1f ms)",
                     label, cpu.count, gaps.max() ?? 0, pct(cpu, 0.5), cpu.max() ?? 0, pct(g, 0.5), g.max() ?? 0, readsInFrame, readMS)); fflush(stdout)
        allGaps += gaps; allCPU += cpu; allGPU += g; allReads += readsInFrame
        gaps.removeAll(); cpu.removeAll(); readsInFrame = 0; readMS = 0; windowStart = end
    }
    nonisolated func gpuFrame(_ ms: Double) { gpu.withLock { $0.append(ms) } }
    func readInFrame(_ ms: Double) { readsInFrame += 1; readMS += ms }

    func summary() {
        func pct(_ a: [Double], _ p: Double) -> Double { a.isEmpty ? 0 : a.sorted()[min(a.count - 1, Int(Double(a.count) * p))] }
        print(String(format: "PERF SUMMARY frames %d  gap median %.1f  p99 %.1f  max %.1f ms  over 50 ms: %d  cpu median %.2f p99 %.2f ms  gpu median %.2f p99 %.2f ms  disk reads in frame %d",
                     allCPU.count, pct(allGaps, 0.5), pct(allGaps, 0.99), allGaps.max() ?? 0, allGaps.filter { $0 > 50 }.count,
                     pct(allCPU, 0.5), pct(allCPU, 0.99), pct(allGPU, 0.5), pct(allGPU, 0.99), allReads)); fflush(stdout)
    }
}
