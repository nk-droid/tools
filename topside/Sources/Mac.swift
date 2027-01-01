import Foundation

/// A process that accepts connections on a port.
struct Listener {
    var pid: Int32, parent: Int32, port: Int, started: Date
    var path = "", args: [String] = [], cwd = ""
}

/// One row on the System page: a program and its helpers, or the containers of one project.
struct Server: Identifiable {
    var id: String
    var name: String, detail: String
    var ports: [Int]
    var web: Set<Int> = []              // ports a browser can open
    var since: Date
    var pids: [Int32] = []              // the first one is the parent
    var containers: [String] = []
    var isPublic = false                // reachable from the internet
    var clashes: [Int: String] = [:]    // a port something else uses as well
    var canStop = true

    /// Some programs listen on a dozen ports. Three fit beside the name, and the rest is a click away.
    var firstPorts: [Int] { let all = web.sorted(); return all.count < 5 ? all : Array(all.prefix(3)) }
    var morePorts: [Int] { Array(web.sorted().dropFirst(firstPorts.count)) }
}

private let databases = ["postgres": "PostgreSQL", "redis-server": "Redis", "mysqld": "MySQL", "mongod": "MongoDB"]
private let notWeb: Set<Int> = [22, 25, 53, 1025, 1433, 3306, 3310, 5432, 5672, 6379, 9092, 27017]

/// Leaves out apps, macOS itself, editors, coding tools, and helpers that only pass connections on.
func isServer(_ l: Listener) -> Bool {
    let name = (l.path as NSString).lastPathComponent, all = l.args.joined(separator: " ")
    return !["/System/", "/usr/libexec/", "/usr/sbin/", "/Applications/", "/Library/"].contains { l.path.hasPrefix($0) }
        && !l.path.contains("/Library/Application Support/") && !["claude", "codex", "agy", "adb", "limactl", "Topside"].contains(name)
        && !all.contains("/.colima/") && !all.contains("/.lima/") && !all.contains("GradleDaemon")
}

/// "uvicorn", "next-server", "serve.py"
func programName(_ args: [String], path: String) -> String {
    let first = (args.first ?? path).split(separator: " ").first.map(String.init) ?? path
    let name = (first as NSString).lastPathComponent
    guard name.lowercased().hasPrefix("python") || ["node", "bun", "deno", "ruby"].contains(name) else { return name }
    if let m = args.firstIndex(of: "-m"), m + 1 < args.count { return args[m + 1] }
    return args.dropFirst().first { !$0.hasPrefix("-") }.map { ($0 as NSString).lastPathComponent } ?? name
}

/// One server per program: helpers that listen as well are joined with their parent.
func group(_ all: [Listener], home: String, root: (String) -> String) -> [Server] {
    let kept = all.filter(isServer), parents = Dictionary(kept.map { ($0.pid, $0.parent) }, uniquingKeysWith: { a, _ in a })
    func top(_ pid: Int32) -> Int32 { var p = pid; while let q = parents[p], parents[q] != nil { p = q }; return p }
    return Dictionary(grouping: kept) { top($0.pid) }.compactMap { pid, group -> Server? in
        guard let main = group.first(where: { $0.pid == pid }) else { return nil }
        let program = (main.path as NSString).lastPathComponent, ports = Set(group.map(\.port)).sorted()
        var s = Server(id: "p\(pid)", name: "", detail: "", ports: ports, since: main.started,
                       pids: [pid] + Set(group.map(\.pid)).subtracting([pid]).sorted())
        if let db = databases[program] {
            s.name = db; s.detail = "Database"; s.canStop = false
            return s
        }
        if program == "ngrok" || program == "cloudflared" {
            let target = main.args.dropFirst().last { $0.range(of: #"(^|:)\d{2,5}$"#, options: .regularExpression) != nil }
            s.name = program; s.isPublic = true; s.ports = []   // its own port is only a status page
            s.detail = target.map { "Port \($0.split(separator: ":").last!) is open to the internet" } ?? "Opens this Mac to the internet"
            return s
        }
        // Started from somewhere else, a server often gets its folder as an argument.
        let inHome = { (p: String) in p.hasPrefix(home + "/") }
        guard let folder = inHome(main.cwd) ? main.cwd : main.args.dropFirst().first(where: inHome) else { return nil }
        let r = root(folder), inside = folder == r ? "" : String(folder.dropFirst(r.count + 1))
        s.name = (r as NSString).lastPathComponent
        s.detail = [inside, programName(main.args, path: main.path)].filter { !$0.isEmpty }.joined(separator: ", ")
        s.web = Set(ports).subtracting(notWeb)
        return s
    }
}

/// Reads `docker ps` lines: name, ports, status, project.
func containers(_ text: String, now: Date) -> [Server] {
    var out: [String: Server] = [:]
    for line in text.split(separator: "\n") {
        let f = line.components(separatedBy: "\t")
        guard f.count >= 4 else { continue }
        let project = f[3].isEmpty ? f[0] : f[3]
        var s = out[project] ?? Server(id: "c\(project)", name: project, detail: "", ports: [], since: now)
        s.containers.append(f[0])
        s.since = min(s.since, now.addingTimeInterval(-upTime(f[2])))
        let r = try! NSRegularExpression(pattern: #":(\d+)->(\d+)/tcp"#), ns = f[1] as NSString
        for m in r.matches(in: f[1], range: NSRange(location: 0, length: ns.length)) {
            guard let port = Int(ns.substring(with: m.range(at: 1))), let inner = Int(ns.substring(with: m.range(at: 2))), !s.ports.contains(port) else { continue }
            s.ports = (s.ports + [port]).sorted()
            if !notWeb.contains(inner) { s.web.insert(port) }
        }
        s.detail = s.containers.count == 1 ? "1 container" : "\(s.containers.count) containers"
        out[project] = s
    }
    return Array(out.values)
}

/// "Up 2 hours (healthy)", "Up About a minute"
func upTime(_ status: String) -> Double {
    let units: [(String, Double)] = [("second", 1), ("minute", 60), ("hour", 3600), ("day", 86400), ("week", 604800), ("month", 2592000), ("year", 31536000)]
    let n = status.split(separator: " ").compactMap { Double($0) }.first ?? 1
    return n * (units.first { status.contains($0.0) }?.1 ?? 0)
}

/// Marks ports that two servers share: which one answers then depends on the address.
func markClashes(_ list: [Server]) -> [Server] {
    var list = list
    for i in list.indices {
        for p in list[i].ports {
            if let other = list.first(where: { $0.id != list[i].id && $0.ports.contains(p) }) {
                list[i].clashes[p] = other.name == list[i].name ? "another \(other.name) server" : other.containers.isEmpty ? other.name : "\(other.name) containers"
            }
        }
    }
    return list.sorted { ($0.isPublic ? 0 : $0.canStop ? 1 : 2, -$0.since.timeIntervalSince1970) < ($1.isPublic ? 0 : $1.canStop ? 1 : 2, -$1.since.timeIntervalSince1970) }
}

struct Disk: Equatable {
    var free: Double, total: Double     // bytes
    /// 0 is fine, 1 is low, 2 is nearly full.
    var level: Int { free < 8e9 ? 2 : free < 20e9 ? 1 : 0 }

    static func now() -> Disk? {
        // A fresh URL, because values are cached on it.
        guard let v = try? URL(fileURLWithPath: NSHomeDirectory()).resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeTotalCapacityKey]),
              let free = v.volumeAvailableCapacityForImportantUsage, let total = v.volumeTotalCapacity, total > 0 else { return nil }
        return Disk(free: Double(free), total: Double(total))
    }
}

/// Alerts once when the disk gets low and once when it is nearly full. It needs 3 GB more room to start over.
func diskAlert(_ d: Disk, told: Int) -> (alert: Bool, told: Int) {
    if d.level > told { return (true, d.level) }
    return (false, min(told, Disk(free: d.free - 3e9, total: d.total).level))
}

func gigabytes(_ bytes: Double) -> String { bytes < 9.95e9 ? String(format: "%.1f GB", bytes / 1e9) : "\(Int((bytes / 1e9).rounded())) GB" }

struct Folder: Codable, Identifiable {
    var path: String, name: String, bytes: Double
    var isCache = false, detail = ""
    var id: String { path }
}

/// The biggest folders from `du -d 2` output. A folder gives way to its big subfolders.
func biggest(_ du: String, root: String) -> [Folder] {
    var sizes: [String: Double] = [:]
    for l in du.split(separator: "\n") {
        let f = l.split(separator: "\t", maxSplits: 1)
        if f.count == 2, let k = Double(f[0].trimmingCharacters(in: .whitespaces)) { sizes[String(f[1])] = k * 1024 }
    }
    let big = sizes.filter { $0.value >= 3e9 && $0.key != root }
    return big.filter { a in !big.keys.contains { $0.hasPrefix(a.key + "/") } }
        .map { Folder(path: $0.key, name: String($0.key.dropFirst(root.count + 1)), bytes: $0.value) }
}

/// Reads what is running on this Mac.
final class MacReader {
    private var docker: [Server] = [], dockerAt = Date.distantPast

    func servers(now: Date = Date()) -> [Server] {
        if now.timeIntervalSince(dockerAt) >= 10 { docker = Self.docker(now: now); dockerAt = now }
        return markClashes(group(Self.listeners(), home: home, root: SessionStore.root) + docker)
    }
    func forgetContainers() { dockerAt = .distantPast }

    static func start(_ pid: Int32) -> (parent: Int32, at: Date)? {
        var i = proc_bsdinfo()
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return nil }
        return (Int32(i.pbi_ppid), Date(timeIntervalSince1970: Double(i.pbi_start_tvsec)))
    }

    static func listeners() -> [Listener] {
        var pids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        var out: [Listener] = []
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard size > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride + 16)
            let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.stride))
            var ports = Set<Int>()
            for fd in fds.prefix(max(0, Int(got)) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_SOCKET) {
                var s = socket_fdinfo()
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDSOCKETINFO, &s, Int32(MemoryLayout<socket_fdinfo>.size)) > 0,
                      s.psi.soi_kind == Int32(SOCKINFO_TCP), s.psi.soi_proto.pri_tcp.tcpsi_state == Int32(TSI_S_LISTEN) else { continue }
                ports.insert(Int(UInt16(bigEndian: UInt16(truncatingIfNeeded: s.psi.soi_proto.pri_tcp.tcpsi_ini.insi_lport))))
            }
            guard !ports.isEmpty, let (parent, at) = start(pid) else { continue }
            var buf = [CChar](repeating: 0, count: 4096)
            let path = proc_pidpath(pid, &buf, 4096) > 0 ? String(cString: buf) : ""
            var v = proc_vnodepathinfo()
            let ok = proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0
            let cwd = ok ? withUnsafeBytes(of: &v.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) } : ""
            let args = arguments(pid)
            out += ports.map { Listener(pid: pid, parent: parent, port: $0, started: at, path: path, args: args, cwd: cwd) }
        }
        return out
    }

    /// Every folder a running program works in, and every program file that is running.
    static func places() -> [String] {
        var pids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        var out = Set<String>()
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            var buf = [CChar](repeating: 0, count: 4096), v = proc_vnodepathinfo()
            if proc_pidpath(pid, &buf, 4096) > 0 { out.insert(String(cString: buf)) }
            if proc_pidinfo(pid, PROC_PIDVNODEPATHINFO, 0, &v, Int32(MemoryLayout<proc_vnodepathinfo>.size)) > 0 {
                out.insert(withUnsafeBytes(of: &v.pvi_cdir.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) })
            }
        }
        return out.filter { $0.count > 1 }
    }

    static func arguments(_ pid: Int32) -> [String] {
        var mib = [CTL_KERN, KERN_PROCARGS2, pid], size = 0
        guard sysctl(&mib, 3, nil, &size, nil, 0) == 0, size > 4 else { return [] }
        var buf = [UInt8](repeating: 0, count: size)
        guard sysctl(&mib, 3, &buf, &size, nil, 0) == 0 else { return [] }
        let count = Int(buf.withUnsafeBytes { $0.load(as: Int32.self) })
        // The program's path comes first, then padding, then the arguments.
        var i = 4
        while i < size, buf[i] != 0 { i += 1 }
        while i < size, buf[i] == 0 { i += 1 }
        return buf[i..<size].split(separator: 0, maxSplits: count, omittingEmptySubsequences: false).prefix(count).map { String(decoding: $0, as: UTF8.self) }
    }

    static func run(_ path: String, _ args: [String], timeout: Double) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = args
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        let data = (try? out.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit(); stop.cancel()
        return String(decoding: data, as: UTF8.self)
    }

    static let dockerPath = ["/opt/homebrew/bin/docker", "/usr/local/bin/docker", home + "/.docker/bin/docker"]
        .first { FileManager.default.isExecutableFile(atPath: $0) }

    private static func docker(now: Date) -> [Server] {
        guard let d = dockerPath else { return [] }
        let format = "{{.Names}}\t{{.Ports}}\t{{.Status}}\t{{.Label \"com.docker.compose.project\"}}"
        return containers(run(d, ["ps", "--format", format], timeout: 5) ?? "", now: now)
    }

    /// Asks a server to stop, or ends it at once when `force` is set. Containers keep their data.
    static func stop(_ s: Server, force: Bool) {
        if !s.containers.isEmpty {
            if let d = dockerPath { _ = run(d, ["stop"] + s.containers, timeout: 60) }
            return
        }
        // Only if it is still the same process, because numbers get reused.
        guard let pid = s.pids.first, let p = start(pid), abs(p.at.timeIntervalSince(s.since)) < 1 else { return }
        if force { s.pids.forEach { kill($0, SIGKILL) } } else { kill(pid, SIGTERM) }
    }

    /// Measures tool folders and the folders projects live in. Takes a few minutes, at the lowest priority.
    static func folders(projects: [String]) -> [Folder] {
        func du(_ args: [String]) -> String { run("/usr/sbin/taskpolicy", ["-b", "/usr/bin/du", "-k"] + args, timeout: 600) ?? "" }
        let lib = home + "/Library/"
        let tools: [(String, String, Bool)] = [
            (home + "/.npm", "npm", true), (lib + "Caches/uv", "uv", true), (lib + "Caches/pip", "pip", true), (lib + "Caches/pnpm", "pnpm", true),
            (home + "/.gradle/caches", "Gradle", true), (lib + "Caches/Homebrew", "Homebrew", true), (lib + "Caches/ms-playwright", "Playwright", true),
            (lib + "Caches/CocoaPods", "CocoaPods", true), (lib + "Developer/Xcode/DerivedData", "Xcode builds", true),
            (home + "/.ollama", "Ollama models", false), (home + "/.colima", "Containers (Colima)", false),
            (lib + "Android", "Android tools", false),
            (lib + "Developer/CoreSimulator", "iPhone simulators", false), (home + "/.claude", "Claude Code history", false), (home + "/.codex", "Codex history", false), (home + "/.gemini", "Antigravity history", false)]
        let there = tools.filter { FileManager.default.fileExists(atPath: $0.0) }
        var out: [Folder] = []
        for l in du(["-s"] + there.map(\.0)).split(separator: "\n") {
            let f = l.split(separator: "\t", maxSplits: 1)
            if f.count == 2, let k = Double(f[0]), let t = there.first(where: { $0.0 == String(f[1]) }) { out.append(Folder(path: t.0, name: t.1, bytes: k * 1024, isCache: t.2)) }
        }
        for p in projects { out += biggest(du(["-d", "2", p]), root: p) }
        return out.sorted { $0.bytes > $1.bytes }
    }
}
