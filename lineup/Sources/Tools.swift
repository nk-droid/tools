import Foundation

/// Finds and starts the programs, and keeps track of what they start.
enum Tools {
    // MARK: Environment

    /// What the programs get to see. They must not think they run inside another Claude session.
    static func environment(path: String) -> [String: String] {
        var e = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") && !$0.key.hasPrefix("LINEUP") }
        e["PATH"] = path
        // Orbit's hooks hold a finished session open for up to 30 minutes, to let the owner reply from another device. The list can't wait for that.
        e["ORBIT_REMOTE_RUN"] = "lineup"
        return e
    }
    static let usualPath = "\(home)/.local/bin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"

    /// The PATH that Terminal would have, so that node, pnpm and the like are found. Takes a moment, so ask once.
    static func loginPath() -> String {
        let shell = getpwuid(getuid()).flatMap { $0.pointee.pw_shell }.map { String(cString: $0) } ?? "/bin/zsh"
        guard let out = output(shell, ["-l", "-i", "-c", "echo LINEUP_PATH; /usr/bin/printenv PATH"], environment: environment(path: usualPath), timeout: 10),
              let r = out.range(of: "LINEUP_PATH\n") else { return usualPath }
        let found = out[r.upperBound...].prefix { !$0.isNewline }
        guard found.contains("/bin") else { return usualPath }
        let have = Set(found.split(separator: ":"))
        return ([String(found)] + usualPath.split(separator: ":").filter { !have.contains($0) }.map(String.init)).joined(separator: ":")
    }

    /// Runs a short command and returns what it printed, or nil if it failed or took too long.
    static func output(_ program: String, _ arguments: [String], in folder: String? = nil, environment: [String: String]? = nil, timeout: Double = 20) -> String? {
        let p = Process(), pipe = Pipe()
        p.executableURL = URL(fileURLWithPath: program); p.arguments = arguments
        if let folder { p.currentDirectoryURL = URL(fileURLWithPath: folder) }
        p.environment = environment ?? self.environment(path: usualPath)
        p.standardInput = FileHandle.nullDevice; p.standardOutput = pipe; p.standardError = FileHandle.nullDevice
        let over = DispatchSemaphore(value: 0), drained = DispatchSemaphore(value: 0), lock = NSLock()
        var data = Data()
        p.terminationHandler = { _ in over.signal() }
        pipe.fileHandleForReading.readabilityHandler = { h in
            let d = h.availableData
            if d.isEmpty { h.readabilityHandler = nil; drained.signal(); return }
            lock.lock(); data.append(d); lock.unlock()
        }
        defer { pipe.fileHandleForReading.readabilityHandler = nil }
        guard (try? p.run()) != nil else { return nil }
        guard over.wait(timeout: .now() + timeout) == .success else { p.terminate(); kill(p.processIdentifier, SIGKILL); return nil }
        // Something the command left running may keep the pipe open, so don't wait for long.
        _ = drained.wait(timeout: .now() + 1.5)
        lock.lock(); defer { lock.unlock() }
        return p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    // MARK: Finding claude and codex

    static func find(_ p: Provider, path: String, place: Place) -> String? {
        if let o = ProcessInfo.processInfo.environment["LINEUP_\(p.rawValue.uppercased())"] { return o }
        let inPath = path.split(separator: ":").map { "\($0)/\(p.rawValue)" }
        switch p {
        case .claude: return (inPath + ["\(home)/.claude/local/claude"]).first(where: fm.isExecutableFile)
        case .codex:
            // The Codex extension brings its own copy, which is often newer than the installed one.
            let ext = home + "/.vscode/extensions"
            let bundled = place.names(ext).filter { $0.hasPrefix("openai.chatgpt-") }.flatMap { e in place.names("\(ext)/\(e)/bin").map { "\(ext)/\(e)/bin/\($0)/codex" } }
            var seen = Set<String>()
            let all = (inPath + bundled).filter { fm.isExecutableFile(atPath: $0) && seen.insert(($0 as NSString).resolvingSymlinksInPath).inserted }
            return newest(all, path: path, cache: place.root + "/codex-versions.json")
        }
    }

    /// The one that prints the highest version. Asking takes a moment, so answers are kept until the file changes.
    static func newest(_ programs: [String], path: String, cache: String) -> String? {
        let known = Place.load([String: String].self, cache) ?? [:]
        var now: [String: String] = [:], best: (String, Version)?
        for p in programs {
            let real = (p as NSString).resolvingSymlinksInPath
            let key = "\(p) \(((try? fm.attributesOfItem(atPath: real))?[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
            guard let text = known[key] ?? output(p, ["--version"], environment: environment(path: path), timeout: 8), let v = Version(text) else { continue }
            now[key] = text
            if best.map({ $0.1 < v }) ?? true { best = (p, v) }
        }
        if now != known { try? Place.save(now, cache) }
        return best?.0
    }

    struct Version: Comparable {
        let main: [Int], pre: [String]        // 0.180.0 and alpha.5.1
        init?(_ text: String) {
            guard let r = text.range(of: #"\d+(\.\d+)+(-[0-9A-Za-z.]+)?"#, options: .regularExpression) else { return nil }
            let parts = text[r].split(separator: "-", maxSplits: 1)
            main = parts[0].split(separator: ".").compactMap { Int($0) }; pre = parts.count > 1 ? parts[1].split(separator: ".").map(String.init) : []
        }
        static func < (a: Version, b: Version) -> Bool {
            if a.main != b.main { return a.main.lexicographicallyPrecedes(b.main) }
            if a.pre.isEmpty || b.pre.isEmpty { return !a.pre.isEmpty && b.pre.isEmpty }      // an alpha comes before the release
            return a.pre.lexicographicallyPrecedes(b.pre) { x, y in if let i = Int(x), let j = Int(y) { return i < j }; return x < y }
        }
    }

    // MARK: Starting

    struct CannotStart: LocalizedError { let code: Int32; var errorDescription: String? { "It couldn't be started: \(String(cString: strerror(code)))" } }

    /// Starts a program on its own, so it carries on if Lineup ends. It reads the task from a file and writes to files.
    /// A tiny shell line notes the process id before it turns into the program, so it is known even if Lineup crashes right now.
    static func start(_ program: String, _ arguments: [String], input: String, output: String, errors: String, pidFile: String, folder: String, environment: [String: String]) throws -> pid_t {
        var actions: posix_spawn_file_actions_t?, attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions); posix_spawnattr_init(&attributes)
        defer { posix_spawn_file_actions_destroy(&actions); posix_spawnattr_destroy(&attributes) }
        posix_spawn_file_actions_addopen(&actions, 0, input, O_RDONLY, 0)
        posix_spawn_file_actions_addopen(&actions, 1, output, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        posix_spawn_file_actions_addopen(&actions, 2, errors, O_WRONLY | O_CREAT | O_APPEND, 0o600)
        if #available(macOS 26, *) { posix_spawn_file_actions_addchdir(&actions, folder) } else { posix_spawn_file_actions_addchdir_np(&actions, folder) }
        var all = sigset_t(), none = sigset_t()
        sigfillset(&all); sigemptyset(&none)
        posix_spawnattr_setsigdefault(&attributes, &all); posix_spawnattr_setsigmask(&attributes, &none)
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_SETSIGDEF | POSIX_SPAWN_SETSIGMASK | POSIX_SPAWN_CLOEXEC_DEFAULT))
        let argv = ["/bin/sh", "-c", #"echo $$ > "$1" || exit 1; shift; exec "$@""#, "lineup", pidFile, program] + arguments
        var a = argv.map { strdup($0) } + [nil], e = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
        defer { a.forEach { free($0) }; e.forEach { free($0) } }
        var pid: pid_t = 0
        let r = posix_spawn(&pid, "/bin/sh", &actions, &attributes, &a, &e)
        guard r == 0 else { throw CannotStart(code: r) }
        return pid
    }
}

/// A running process. The start time tells it apart from a later one with the same number.
struct Proc: Hashable {
    let pid: pid_t, parent: pid_t, group: pid_t, started: Double

    static func info(_ pid: pid_t) -> Proc? {
        var i = proc_bsdinfo()
        guard pid > 0, proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &i, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0, i.pbi_status != 5 else { return nil }      // 5: ended, but not cleared away yet
        return Proc(pid: pid, parent: pid_t(i.pbi_ppid), group: pid_t(i.pbi_pgid), started: Double(i.pbi_start_tvsec) + Double(i.pbi_start_tvusec) / 1e6)
    }
    static func all() -> [Proc] {
        var pids = [pid_t](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 128)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<pid_t>.size)))
        return pids.prefix(max(0, n)).compactMap(info)
    }
    var isAlive: Bool { Proc.info(pid)?.started == started }

    /// The process a run was started as, if it still runs. It must have started when the run did, not just have the same number.
    static func run(pidFile: String, startedAt: Date) -> Proc? {
        guard let s = fm.contents(atPath: pidFile).map({ String(decoding: $0, as: UTF8.self) }), let pid = pid_t(s.trimmingCharacters(in: .whitespacesAndNewlines)),
              let p = info(pid), p.started > startedAt.timeIntervalSince1970 - 2, p.started < startedAt.timeIntervalSince1970 + 30 else { return nil }
        return p
    }
    /// The same for a run this Lineup started itself. The file is written a moment after the start, so the process is asked directly until then.
    static func run(child: pid_t, pidFile: String, startedAt: Date) -> Proc? { run(pidFile: pidFile, startedAt: startedAt) ?? info(child) }

    /// Everything these processes started, directly or not, and what shares their group.
    static func family(of known: Set<Proc>, in all: [Proc]) -> Set<Proc> {
        let byParent = Dictionary(grouping: all, by: \.parent), living = Set(all)
        var out = known.intersection(living), queue = Array(out)
        let groups = Set(known.map(\.group)).filter { $0 > 1 }, first = known.map(\.started).min() ?? .infinity
        for p in all where groups.contains(p.group) && p.started >= first && out.insert(p).inserted { queue.append(p) }
        while let p = queue.popLast() { for c in byParent[p.pid] ?? [] where c.started >= p.started && out.insert(c).inserted { queue.append(c) } }
        return out
    }
    func signal(_ s: Int32) { if isAlive { kill(pid, s) } }
}
