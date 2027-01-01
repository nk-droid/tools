import Foundation
import IOKit

// What the Mac is busy with: processor, graphics and memory, and which apps use them. Nothing here needs admin rights.

enum LoadKind: String, CaseIterable {
    case cpu = "CPU", gpu = "GPU", memory = "Memory"
    var id: String { "load:" + rawValue }
}

struct Load: Equatable {
    struct Memory: Equatable {
        var used: Double, total: Double, compressed = 0.0, swapped = 0.0       // bytes
        var level = 0                        // what macOS says: 0 is fine, 1 is tight, 2 is nearly full
    }
    var cpu: [Double] = [], gpu: [Double] = []           // percent of the whole Mac, the newest last
    var memory: Memory?
    var heat: Double?                        // the hottest part of the chip, in Celsius
    var throttled = false                    // the Mac slows down because it is hot

    /// Busy for the last half minute, not just for a moment.
    static func level(_ l: [Double]) -> Int { l.count >= 15 && l.suffix(15).reduce(0, +) / 15 >= 90 ? 1 : 0 }
    static let kept = 60                     // two minutes
}

/// One program's way to the graphics processor, with the time it has used there so far.
struct GPUClient: Equatable { var id: UInt64, pid: Int32, time: UInt64 }      // nanoseconds

/// Turns the counters macOS keeps into percent.
struct LoadMeter {
    private var ticks: [UInt32] = [], clients: [UInt64: UInt64] = [:], at = Date.distantPast
    private(set) var load = Load()

    /// `ticks`: user, system, idle, nice. `busy` is what the graphics processor says itself, for Macs that don't count by program.
    mutating func add(ticks now: [UInt32], clients new: [GPUClient], busy: Double?, memory: Load.Memory?, at t: Date) {
        let took = t.timeIntervalSince(at)
        if took >= 0, took < 1 { return }
        defer { ticks = now; clients = Dictionary(new.map { ($0.id, $0.time) }, uniquingKeysWith: max); at = t }
        load.memory = memory
        guard took > 0, took < 10 else { load.cpu = []; load.gpu = []; return }      // the Mac was asleep
        if let b = Self.busy(now, ticks) { Self.keep(b, &load.cpu) }
        if !new.isEmpty { Self.keep(Self.share(new, clients, took).values.reduce(0, +), &load.gpu) } else if let busy { Self.keep(busy, &load.gpu) }
    }
    /// Percent of the time the cores were not idle. The counters start over at 4 billion.
    static func busy(_ now: [UInt32], _ old: [UInt32]) -> Double? {
        guard now.count == 4, old.count == 4 else { return nil }
        let d = zip(now, old).map { Double($0 &- $1) }, all = d.reduce(0, +)
        return all > 0 ? 100 * (all - d[2]) / all : nil
    }
    private static func keep(_ v: Double, _ l: inout [Double]) { l.append(min(100, max(0, v))); if l.count > Load.kept { l.removeFirst() } }

    /// Percent of the time each program used the graphics processor.
    static func share(_ new: [GPUClient], _ old: [UInt64: UInt64], _ took: Double) -> [Int32: Double] {
        new.reduce(into: [:]) { out, c in
            let before = old[c.id] ?? 0
            guard c.time > before else { return }
            out[c.pid, default: 0] += min(100, Double(c.time - before) / 1e9 / took * 100)       // one that is new can bring time from before
        }
    }

    // MARK: Reading

    static func ticks() -> [UInt32] {
        var c = host_cpu_load_info(), n = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &c) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics(host, HOST_CPU_LOAD_INFO, $0, &n) } }
        return ok == KERN_SUCCESS ? [c.cpu_ticks.0, c.cpu_ticks.1, c.cpu_ticks.2, c.cpu_ticks.3] : []
    }

    private static func property(_ e: io_registry_entry_t, _ name: String) -> Any? { IORegistryEntryCreateCFProperty(e, name as CFString, nil, 0)?.takeRetainedValue() }
    private static func first(_ name: String) -> io_service_t { IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching(name)) }

    static func graphics() -> (clients: [GPUClient], busy: Double?, memory: Double?, cores: Int?) {
        let g = first("IOAccelerator"); guard g != 0 else { return ([], nil, nil, nil) }
        defer { IOObjectRelease(g) }
        var it: io_iterator_t = 0, out: [GPUClient] = []
        if IORegistryEntryGetChildIterator(g, kIOServicePlane, &it) == KERN_SUCCESS {
            defer { IOObjectRelease(it) }
            while case let e = IOIteratorNext(it), e != 0 {
                defer { IOObjectRelease(e) }
                // "pid 613, WindowServer"
                guard let who = property(e, "IOUserClientCreator") as? String, let pid = Int32(who.dropFirst(4).prefix { $0.isNumber }), let use = property(e, "AppUsage") as? [[String: Any]], !use.isEmpty else { continue }
                var id: UInt64 = 0; IORegistryEntryGetRegistryEntryID(e, &id)
                out.append(GPUClient(id: id, pid: pid, time: use.reduce(0) { $0 + (($1["accumulatedGPUTime"] as? NSNumber)?.uint64Value ?? 0) }))
            }
        }
        let p = property(g, "PerformanceStatistics") as? [String: Any]
        return (out, (p?["Device Utilization %"] as? NSNumber)?.doubleValue, (p?["In use system memory"] as? NSNumber)?.doubleValue, (property(g, "gpu-core-count") as? NSNumber)?.intValue)
    }

    static func number(_ name: String) -> Int {
        var v: Int64 = 0, n = MemoryLayout<Int64>.size
        return sysctlbyname(name, &v, &n, nil, 0) == 0 ? Int(v) : 0
    }
    static func text(_ name: String) -> String {
        var n = 0; guard sysctlbyname(name, nil, &n, nil, 0) == 0, n > 0 else { return "" }
        var b = [CChar](repeating: 0, count: n); return sysctlbyname(name, &b, &n, nil, 0) == 0 ? String(cString: b) : ""
    }

    /// Counted like Activity Monitor does: what apps hold, what the system holds, and what is packed together.
    static func memory() -> Load.Memory? {
        var v = vm_statistics64(), n = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.size / MemoryLayout<integer_t>.size)
        let host = mach_host_self(); defer { mach_port_deallocate(mach_task_self_, host) }
        let ok = withUnsafeMutablePointer(to: &v) { $0.withMemoryRebound(to: integer_t.self, capacity: Int(n)) { host_statistics64(host, HOST_VM_INFO64, $0, &n) } }
        guard ok == KERN_SUCCESS else { return nil }
        let page = Double(vm_kernel_page_size), packed = Double(v.compressor_page_count) * page
        var s = xsw_usage(), size = MemoryLayout<xsw_usage>.size
        let swapped = sysctlbyname("vm.swapusage", &s, &size, nil, 0) == 0 ? Double(s.xsu_used) : 0
        let p = number("kern.memorystatus_vm_pressure_level")
        return Load.Memory(used: (max(0, Double(v.internal_page_count) - Double(v.purgeable_count)) + Double(v.wire_count)) * page + packed, total: Double(ProcessInfo.processInfo.physicalMemory),
                           compressed: packed, swapped: swapped, level: p >= 4 ? 2 : p >= 2 ? 1 : 0)
    }

    // The sensors have no public way in. If this one goes away, no temperature shows.
    private typealias Create = @convention(c) (CFAllocator?) -> Unmanaged<AnyObject>?
    private typealias Match = @convention(c) (AnyObject, CFDictionary) -> Int32
    private typealias Services = @convention(c) (AnyObject) -> Unmanaged<CFArray>?
    private typealias Event = @convention(c) (AnyObject, Int64, Int32, Int64) -> Unmanaged<AnyObject>?
    private typealias Value = @convention(c) (AnyObject, Int32) -> Double
    private typealias Property = @convention(c) (AnyObject, CFString) -> Unmanaged<AnyObject>?
    private static func call<T>(_ name: String, _ type: T.Type) -> T? { dlsym(UnsafeMutableRawPointer(bitPattern: -2), name).map { unsafeBitCast($0, to: type) } }
    private static let sensors: (client: AnyObject, chip: [AnyObject])? = {
        guard let create = call("IOHIDEventSystemClientCreate", Create.self), let match = call("IOHIDEventSystemClientSetMatching", Match.self), let list = call("IOHIDEventSystemClientCopyServices", Services.self),
              let name = call("IOHIDServiceClientCopyProperty", Property.self), let c = create(nil)?.takeRetainedValue() else { return nil }
        _ = match(c, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
        let all = list(c)?.takeRetainedValue() as? [AnyObject] ?? []
        return (c, all.filter { isChip(name($0, "Product" as CFString)?.takeRetainedValue() as? String ?? "") })
    }()
    /// "PMU tdie4", and older chips say "pACC MTR Temp Sensor2"
    static func isChip(_ name: String) -> Bool { name.contains("tdie") || name.contains("ACC MTR Temp") }
    /// Takes a twentieth of a second, so only in the background.
    static func heat() -> Double? {
        guard let s = sensors, let event = call("IOHIDServiceClientCopyEvent", Event.self), let value = call("IOHIDEventGetFloatValue", Value.self) else { return nil }
        return s.chip.compactMap { event($0, 15, 0, 0)?.takeRetainedValue() }.map { value($0, 15 << 16) }.filter { $0 > 5 && $0 < 130 }.max()
    }
}

// MARK: Apps

/// A program and everything it started under its name.
struct AppUse: Identifiable, Equatable {
    var name: String, detail = "", amount: Double        // percent, or bytes
    var id: String { name }
}

struct Proc: Equatable { var pid: Int32, parent: Int32, time: Double, memory: Double, path: String }      // seconds, bytes

/// Lines of `ps -Axo pid=,ppid=,time=,rss=,comm=`. It may look at every process, which an app itself may not.
func processes(_ text: String) -> [Proc] {
    text.split(separator: "\n").compactMap { l in
        let f = l.split(separator: " ", maxSplits: 4, omittingEmptySubsequences: true)
        guard f.count == 5, let pid = Int32(f[0]), let parent = Int32(f[1]), let kb = Double(f[3]) else { return nil }
        // "0:17.40", "512:03.11", "1-02:03:04"
        let parts = f[2].split(separator: "-"), clock = parts.last!.split(separator: ":").reduce(0.0) { $0 * 60 + (Double($1) ?? 0) }
        return Proc(pid: pid, parent: parent, time: clock + (parts.count > 1 ? (Double(parts[0]) ?? 0) * 86400 : 0), memory: kb * 1024, path: f[4].trimmingCharacters(in: .whitespaces))
    }
}

/// What people call a program, from where it is. `note` says what it does when the name doesn't.
func appName(_ path: String) -> (name: String, note: String) {
    let parts = path.split(separator: "/").map(String.init), last = parts.last ?? path
    if let app = parts.first(where: { $0.hasSuffix(".app") }) {
        let n = String(app.dropLast(4))
        return (path.hasPrefix("/System/") ? n.replacingOccurrences(of: "([a-z])([A-Z])", with: "$1 $2", options: .regularExpression) : n, "")      // "Control Center"
    }
    if last == "claude" || path.contains("/claude/versions/") { return ("Claude Code", "") }
    if last == "codex" { return ("Codex", "") }
    if last == "agy" { return ("Antigravity", "") }
    let known: [(String, String, String)] = [("kernel_task", "macOS", "the system and short tasks"), ("WindowServer", "WindowServer", "draws the screen"), ("mds", "Spotlight", "search index"), ("mdworker", "Spotlight", "search index"), ("mdbulkimport", "Spotlight", "search index"),
        ("corespotlightd", "Spotlight", "search index"), ("backupd", "Time Machine", "backup"), ("bird", "iCloud", "syncing files"), ("cloudd", "iCloud", "syncing files"), ("fileproviderd", "iCloud", "syncing files"), ("photoanalysisd", "Photos", "looking through pictures"),
        ("photolibraryd", "Photos", ""), ("syspolicyd", "Security checks", "looks at programs before they run"), ("XprotectService", "Security checks", "looks at programs before they run"), ("coreaudiod", "Sound", ""), ("bluetoothd", "Bluetooth", ""),
        ("com.apple.Virtualization.VirtualMachine", "Containers", "a virtual machine"), ("limactl", "Containers", "a virtual machine"), ("colima", "Containers", "a virtual machine"), ("qemu-system-aarch64", "Containers", "a virtual machine"), ("ollama", "Ollama", "")]
    if let k = known.first(where: { last == $0.0 || $0.0.hasPrefix("md") && last.hasPrefix($0.0) }) { return (k.1, k.2) }
    return (last.lowercased().hasPrefix("python") ? "python" : last.components(separatedBy: ": ")[0], "")       // "postgres: writer"
}

/// Adds up the processes of each app, the biggest first. Nil leaves a process out.
func appUse(_ all: [Proc], most: Int, amount: (Proc) -> Double?, name: (Proc) -> (name: String, note: String)) -> [(use: AppUse, pids: [Int32])] {
    var found: [String: (note: String, sum: Double, pids: [(pid: Int32, amount: Double)])] = [:]
    for p in all {
        guard let a = amount(p) else { continue }
        let n = name(p); var f = found[n.name] ?? ("", 0, [])
        if f.note.isEmpty { f.note = n.note }
        f.sum += a; f.pids.append((p.pid, a)); found[n.name] = f
    }
    let order = found.sorted { $0.value.sum != $1.value.sum ? $0.value.sum > $1.value.sum : $0.key < $1.key }
    return order.prefix(most).map { f in (AppUse(name: f.key, detail: f.value.note, amount: f.value.sum), f.value.pids.sorted { $0.amount > $1.amount }.map(\.pid)) }
}

/// Keeps those that stopped at 0%, so the card doesn't jump while it is open.
func steady(_ new: [AppUse], _ old: [AppUse]?) -> [AppUse] {
    guard let old, old.count > new.count else { return new }
    return new + old.filter { o in !new.contains { $0.name == o.name } }.prefix(old.count - new.count).map { AppUse(name: $0.name, detail: $0.detail, amount: 0) }
}

/// Finds out which apps use the most. It compares two looks, so the first answer takes a moment.
final class AppReader {
    private var last: (at: Date, time: [Int32: Double], gpu: [UInt64: UInt64], ticks: [UInt32])?
    private let cores = Double(ProcessInfo.processInfo.activeProcessorCount)
    static let most = 6

    func read(_ kind: LoadKind) -> [AppUse] {
        if kind != .memory, last.map({ Date().timeIntervalSince($0.at) > 10 }) ?? true { _ = look(); Thread.sleep(forTimeInterval: 1) }
        let old = last, all = look(), now = last!
        let took = old.map { now.at.timeIntervalSince($0.at) } ?? 1
        let found: [(use: AppUse, pids: [Int32])]
        switch kind {
        case .cpu:
            // Of the whole Mac, so the apps add up to the number on top.
            func part(_ p: Proc) -> Double? {
                let before = old?.time[p.pid] ?? (MacReader.start(p.pid).map { $0.at > old?.at ?? .distantFuture } == true ? 0 : p.time)      // new since the last look
                return max(0, p.time - before) / took / cores * 100
            }
            // What is left is the system itself, and programs that came and went in between, like compilers.
            let sum = all.compactMap(part).reduce(0, +), rest = old.flatMap { LoadMeter.busy(now.ticks, $0.ticks) }.map { max(0, $0 - sum) } ?? 0
            found = appUse(all + [Proc(pid: 0, parent: 0, time: 0, memory: 0, path: "kernel_task")], most: Self.most, amount: { $0.pid == 0 ? rest : part($0) }, name: Self.name)
        case .gpu:
            let share = LoadMeter.share(clients, old?.gpu ?? [:], took), users = Set(clients.map(\.pid))
            found = appUse(all, most: Self.most, amount: { users.contains($0.pid) ? share[$0.pid].flatMap { $0 >= 0.02 ? $0 : nil } : nil }, name: Self.name)
        default:
            found = appUse(all, most: Self.most, amount: { $0.pid > 0 ? Self.footprint($0.pid) ?? $0.memory : nil }, name: Self.name)
        }
        let apps = Set(all.filter { $0.path.contains(".app/") }.map(\.pid))
        return found.map { f in
            var u = f.use
            if u.detail.isEmpty { u.detail = Self.about(f.pids, apps) }
            return u
        }
    }

    private var clients: [GPUClient] = []
    private func look() -> [Proc] {
        let all = processes(MacReader.run("/bin/ps", ["-Axo", "pid=,ppid=,time=,rss=,comm="], timeout: 5) ?? "")
        clients = LoadMeter.graphics().clients
        last = (Date(), Dictionary(all.map { ($0.pid, $0.time) }, uniquingKeysWith: max), Dictionary(clients.map { ($0.id, $0.time) }, uniquingKeysWith: max), LoadMeter.ticks())
        return all
    }

    /// Helpers of the system that work for an app count for that app.
    private static let owner = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid").map { unsafeBitCast($0, to: (@convention(c) (Int32) -> Int32).self) }
    private static func name(_ p: Proc) -> (name: String, note: String) {
        if p.path.contains(".xpc/"), !p.path.contains(".app/"), appName(p.path).note.isEmpty, let o = owner?(p.pid), o > 0, o != p.pid {
            var buf = [CChar](repeating: 0, count: 4096)
            if proc_pidpath(o, &buf, 4096) > 0 { return appName(String(cString: buf)) }
        }
        return appName(p.path.isEmpty ? "kernel_task" : p.path)
    }
    /// What Activity Monitor shows as memory. Only known for the user's own programs.
    private static func footprint(_ pid: Int32) -> Double? {
        var r = rusage_info_v4()
        let ok = withUnsafeMutablePointer(to: &r) { $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { proc_pid_rusage(pid, RUSAGE_INFO_V4, $0) } }
        return ok == 0 ? Double(r.ri_phys_footprint) : nil
    }
    /// The projects it works in, or how many processes it has.
    private static func about(_ pids: [Int32], _ apps: Set<Int32>) -> String {
        var seen: [String] = []
        for pid in pids.prefix(40) where !apps.contains(pid) {
            var v = proc_vnodepathinfo()
            guard proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 else { continue }
            let cwd = withUnsafeBytes(of: &v.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
            guard cwd.hasPrefix(home + "/"), !cwd.hasPrefix(home + "/Library"), !cwd.hasPrefix(home + "/.") else { continue }
            let n = (SessionStore.root(cwd) as NSString).lastPathComponent
            if !seen.contains(n) { seen.append(n) }
        }
        if seen.isEmpty { return pids.count == 1 ? "" : "\(pids.count) processes" }
        return seen.prefix(3).joined(separator: ", ") + (seen.count > 3 ? " and \(seen.count - 3) more" : "")
    }
}

// MARK: Words

extension Load {
    /// What a tile says.
    func words(_ k: LoadKind) -> (value: String, corner: String, level: Int) {
        switch k {
        case .cpu:
            guard let now = cpu.last else { return ("Measuring", "", 0) }
            return ("\(Int(now.rounded()))%", throttled ? "Hot" : heat.map { "\(Int($0.rounded()))°C" } ?? "", throttled ? 1 : Self.level(cpu))
        case .gpu:
            guard let now = gpu.last else { return ("Measuring", "", 0) }
            return ("\(Int(now.rounded()))%", "", Self.level(gpu))
        case .memory:
            guard let m = memory else { return ("Measuring", "", 0) }
            return (memoryText(m.used), "of \(memoryText(m.total))", m.level)
        }
    }
    /// A virtual machine has no count for graphics.
    var kinds: [LoadKind] { LoadKind.allCases.filter { $0 != .gpu || cpu.isEmpty || !gpu.isEmpty } }
}

/// "24%", and "3.4%" for small ones
func shareText(_ p: Double) -> String { p >= 9.95 ? "\(Int(p.rounded()))%" : p < 0.05 ? "0%" : String(format: "%.1f%%", p) }

/// Memory is sold in units of 1024: "13.0 GB"
func memoryText(_ bytes: Double) -> String {
    let g = bytes / 1_073_741_824
    return g < 0.95 ? "\(Int((bytes / 1_048_576).rounded())) MB" : g.rounded() == g || g >= 100 ? "\(Int(g.rounded())) GB" : String(format: "%.1f GB", g)
}

/// What stays the same while the board is open, and a few numbers that change slowly.
struct LoadFacts: Equatable {
    var chip = "", fast = 0, slow = 0, gpuCores: Int?, gpuMemory: Double?, started: Date?
    var lowPower = false

    /// The line above the apps.
    func line(_ k: LoadKind, _ l: Load, now: Date = Date()) -> [String] {
        var out: [String?]
        switch k {
        case .cpu: out = [chip.isEmpty ? nil : chip, slow > 0 ? "\(fast) fast and \(slow) efficient cores" : "\(fast) cores", lowPower ? "Low Power Mode" : nil, started.map { "on for \(longTime(now.timeIntervalSince($0)))" }]
        case .gpu: out = [gpuCores.map { "\($0) cores" }, gpuMemory.map { "\(memoryText($0)) of memory" }]
        case .memory:
            guard let m = l.memory else { return [] }
            out = [m.level == 2 ? "Nearly full" : m.level == 1 ? "Tight" : "Enough room", "\(memoryText(m.swapped)) moved to the disk", "\(memoryText(m.compressed)) compressed"]
        }
        return out.compactMap { $0 }
    }

    static func read(_ old: LoadFacts) -> LoadFacts {
        var f = old
        if f.chip.isEmpty {
            f.chip = LoadMeter.text("machdep.cpu.brand_string").replacingOccurrences(of: "Apple ", with: "")
            let fast = LoadMeter.number("hw.perflevel0.logicalcpu"); f.fast = fast > 0 ? fast : ProcessInfo.processInfo.activeProcessorCount; f.slow = LoadMeter.number("hw.perflevel1.logicalcpu")
            var t = timeval(), n = MemoryLayout<timeval>.size
            if sysctlbyname("kern.boottime", &t, &n, nil, 0) == 0 { f.started = Date(timeIntervalSince1970: Double(t.tv_sec)) }
        }
        let g = LoadMeter.graphics(); f.gpuCores = g.cores; f.gpuMemory = g.memory
        f.lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        return f
    }
}
