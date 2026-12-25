import Foundation
// PERF instrumentation (temporary): body evaluation counts.
@MainActor enum Perf {
    static var c: [String: Int] = [:]
    static func hit(_ k: String) { c[k, default: 0] += 1 }
    static func dump(_ tag: String) { NSLog("Lumen perf %@: %@", tag, c.sorted { $0.value > $1.value }.prefix(25).map { "\($0.key)=\($0.value)" }.joined(separator: " ")); c = [:] }
}

import UIKit
import Darwin
// PERF: frame hitches and CPU per second, written to Caches/perf.log (copied off the TV with devicectl).
@MainActor final class PerfMonitor: NSObject {
    static let shared = PerfMonitor()
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var frames = 0, dropped = 0, worst = 0.0, bucketStart: CFTimeInterval = 0
    private var lastCPU: Double = 0, lastWall = Date()
    let url = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("perf.log")
    func start() {
        try? "start \(Date())\n".write(to: url, atomically: true, encoding: .utf8)
        link = CADisplayLink(target: self, selector: #selector(tick(_:)))
        link?.add(to: .main, forMode: .common)
    }
    @objc func tick(_ l: CADisplayLink) {
        let t = l.timestamp
        if last > 0 { let dt = t - last; frames += 1; if dt > 0.025 { dropped += Int(dt / 0.0167) - 1 }; worst = max(worst, dt) }
        last = t
        if bucketStart == 0 { bucketStart = t }
        if t - bucketStart >= 1 {
            let cpu = Self.cpuSeconds(), now = Date()
            let pct = (cpu - lastCPU) / now.timeIntervalSince(lastWall) * 100
            lastCPU = cpu; lastWall = now
            let bodies = Perf.c.sorted { $0.value > $1.value }.prefix(6).map { "\($0.key)=\($0.value)" }.joined(separator: ",")
            Perf.c = [:]
            let line = String(format: "%@ fps=%d dropped=%d worst=%.0fms cpu=%.0f%% mem=%.0fMB %@\n", ISO8601DateFormatter().string(from: now), frames, dropped, worst * 1000, pct, Self.memMB(), bodies)
            if let h = try? FileHandle(forWritingTo: url) { h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close() }
            frames = 0; dropped = 0; worst = 0; bucketStart = t
        }
    }
    static func cpuSeconds() -> Double {
        var u = rusage(); getrusage(RUSAGE_SELF, &u)
        return Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6 + Double(u.ru_stime.tv_sec) + Double(u.ru_stime.tv_usec) / 1e6
    }
    static func memMB() -> Double {
        var info = task_vm_info_data_t(); var n = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let r = withUnsafeMutablePointer(to: &info) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &n) } }
        return r == KERN_SUCCESS ? Double(info.phys_footprint) / 1_048_576 : 0
    }
}

// PERF: time a main-thread section; anything over 15 ms goes to perf.log.
@MainActor @discardableResult func perfTime<T>(_ name: String, _ f: () throws -> T) rethrows -> T {
    let t0 = CACurrentMediaTime(); let r = try f(); let ms = (CACurrentMediaTime() - t0) * 1000
    if ms > 15, let h = try? FileHandle(forWritingTo: PerfMonitor.shared.url) { h.seekToEndOfFile(); h.write(Data(String(format: "  [%@] %.0f ms\n", name, ms).utf8)); try? h.close() }
    return r
}
