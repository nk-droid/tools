import Foundation

/// Bits a second.
struct Speed: Equatable { var down: Double, up: Double }

/// Works out the speed from the byte counters that macOS keeps for each connection.
struct SpeedMeter {
    struct Count: Equatable { var down: UInt64, up: UInt64 }
    private var last: [String: Count] = [:], lastAt = Date.distantPast
    private(set) var speed: Speed?

    mutating func add(_ now: [String: Count], at: Date) {
        let took = at.timeIntervalSince(lastAt)
        if took >= 0, took < 1 { return }                                  // too short to say anything
        defer { last = now; lastAt = at }
        guard took > 0, took < 10 else { speed = nil; return }             // the Mac was asleep
        var down = 0.0, up = 0.0
        // macOS gives apps only the lower 32 bits, so the counters go back to 0 every 4 GB.
        func since(_ a: UInt64, _ b: UInt64) -> Double {
            let n = Double(UInt32(truncatingIfNeeded: b) &- UInt32(truncatingIfNeeded: a))
            return n * 8 / took > 10e9 ? 0 : n                             // it started over for another reason
        }
        for (name, n) in now { if let l = last[name] { down += since(l.down, n.down); up += since(l.up, n.up) } }   // a new connection counts from the next look
        speed = Speed(down: down * 8 / took, up: up * 8 / took)
    }

    /// Wi-Fi, Ethernet and phones on a cable. What goes through a VPN is counted there already.
    static func counts() -> [String: Count] {
        var mib = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0], size = 0
        guard sysctl(&mib, 6, nil, &size, nil, 0) == 0, size > 0 else { return [:] }
        size += 4096                                                       // it may have grown since
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 6, &buf, &size, nil, 0) == 0 else { return [:] }
        var out: [String: Count] = [:]
        buf.withUnsafeBytes { b in
            var i = 0
            while i + MemoryLayout<if_msghdr>.size <= size {
                let h = b.loadUnaligned(fromByteOffset: i, as: if_msghdr.self)
                guard h.ifm_msglen > 0 else { return }
                if Int32(h.ifm_type) == RTM_IFINFO2, i + MemoryLayout<if_msghdr2>.size <= size {
                    let m = b.loadUnaligned(fromByteOffset: i, as: if_msghdr2.self)
                    // The name comes after it, in a sockaddr_dl: its length is byte 5 and the text starts at byte 8.
                    let at = i + MemoryLayout<if_msghdr2>.size
                    if at + 8 <= size, at + 8 + Int(b[at + 5]) <= size {
                        let n = String(decoding: b[(at + 8)..<(at + 8 + Int(b[at + 5]))], as: UTF8.self)
                        if n.hasPrefix("en") { out[n] = Count(down: m.ifm_data.ifi_ibytes, up: m.ifm_data.ifi_obytes) }
                    }
                }
                i += Int(h.ifm_msglen)
            }
        }
        return out
    }
}

/// ("93", "Mbps")
func speedText(_ bits: Double) -> (String, String) {
    if bits < 999.5e3 { return ("\(Int((bits / 1e3).rounded()))", "Kbps") }
    if bits < 999.5e6 { return (megabits(bits), "Mbps") }
    return (String(format: "%.1f", bits / 1e9), "Gbps")
}
/// "9.3", "93"
func megabits(_ bits: Double) -> String { bits < 9.95e6 ? String(format: "%.1f", bits / 1e6) : "\(Int((bits / 1e6).rounded()))" }

/// The most the connection can do, from the speed test that comes with macOS.
struct SpeedTest: Codable, Equatable {
    var down: Double, up: Double, at: Date

    init(down: Double, up: Double, at: Date) { self.down = down; self.up = up; self.at = at }
    init?(_ json: String, at: Date) {
        guard let d = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any],
              let down = d["dl_throughput"] as? Double, let up = d["ul_throughput"] as? Double, down > 0, up > 0 else { return nil }
        self.init(down: down, up: up, at: at)
    }
    /// Takes about 15 seconds and sends real data to Apple's servers, so it only runs on a click.
    static func run() -> SpeedTest? { MacReader.run("/usr/bin/networkQuality", ["-c"], timeout: 45).flatMap { SpeedTest($0, at: Date()) } }
}
