import Foundation

/// What was done on one day in one project.
struct DayWork: Codable, Equatable {
    var minutes = 0.0
    var commits: [String] = []
}

/// Keeps what was done and when, from Claude Code and Codex sessions and from commits. The tools delete their own history after a while, so this is saved.
struct WorkLog: Codable, Equatable {
    struct Moment: Codable, Equatable { var at: Double, folder: String }        // something was asked in that folder
    var read: [String: UInt64] = [:]        // how far each session file was read
    var moments: [Moment] = []              // of the last two months
    var days: [String: [String: DayWork]] = [:]     // by day, then by project folder

    static let longest = 30.0 * 60, short = 10.0 * 60       // a longer silence is a break. After the last question, ten minutes count

    // MARK: How long

    /// Seconds spent in each folder. Someone who works in several sessions is in one of them at a time, so time is never counted twice.
    static func spent(_ m: [Moment]) -> [(at: Double, folder: String, seconds: Double)] {
        let s = m.sorted { $0.at < $1.at }
        return s.indices.map { i in
            let gap = i + 1 < s.count ? s[i + 1].at - s[i].at : .infinity
            return (s[i].at, s[i].folder, gap > longest ? short : gap)
        }
    }

    /// The project a folder belongs to: the first folder below one of the work folders, or the repository.
    static func project(_ folder: String, roots: [String], repo: (String) -> String?) -> String {
        for r in roots where folder.hasPrefix(r + "/") { return r + "/" + folder.dropFirst(r.count + 1).split(separator: "/")[0] }
        return roots.contains(folder) ? folder : repo(folder) ?? folder
    }

    /// Adds to what is known already. A day never gets shorter, because older history may be gone.
    mutating func merge(_ new: [String: [String: DayWork]]) {
        for (day, projects) in new { for (p, w) in projects {
            var old = days[day, default: [:]][p] ?? DayWork()
            old.minutes = max(old.minutes, (w.minutes * 10).rounded() / 10)
            old.commits += w.commits.filter { !old.commits.contains($0) }
            days[day, default: [:]][p] = old
        } }
    }

    static func add(_ moments: [Moment], commits: [Commit], project: (String) -> String) -> [String: [String: DayWork]] {
        var out: [String: [String: DayWork]] = [:]
        for s in spent(moments) { out[Day(working: Date(timeIntervalSince1970: s.at)).text, default: [:]][project(s.folder), default: DayWork()].minutes += s.seconds / 60 }
        let groups = Dictionary(grouping: commits) { Day(working: Date(timeIntervalSince1970: $0.at)).text + "\n" + project($0.folder) }
        for (key, list) in groups {
            let k = key.components(separatedBy: "\n"), l = list.sorted { $0.at < $1.at }
            var w = out[k[0]]?[k[1]] ?? DayWork()
            // Without a session, the times of the commits say how long it took.
            if w.minutes == 0 { w.minutes = spent(l.map { Moment(at: $0.at, folder: "") }).map(\.seconds).reduce(0, +) / 60 }
            for c in l where !w.commits.contains(c.text) { w.commits.append(c.text) }
            out[k[0], default: [:]][k[1]] = w
        }
        return out
    }

    // MARK: Reading

    /// Reads what is new since the last time. Slow the first time.
    mutating func update(roots: [String], now: Date = Date(), claude: String = home + "/.claude/projects", codex: String = home + "/.codex/sessions") {
        let fm = FileManager.default, old = now.addingTimeInterval(-60 * 86400)
        var files: [(String, Bool)] = []
        for d in (try? fm.contentsOfDirectory(atPath: claude)) ?? [] { for f in (try? fm.contentsOfDirectory(atPath: claude + "/" + d)) ?? [] where f.hasSuffix(".jsonl") { files.append((claude + "/" + d + "/" + f, true)) } }
        if let e = fm.enumerator(atPath: codex) { for case let f as String in e where f.hasSuffix(".jsonl") { files.append((codex + "/" + f, false)) } }
        let todo = files.compactMap { path, isClaude -> (String, Bool, UInt64)? in
            guard let a = try? fm.attributesOfItem(atPath: path), let size = a[.size] as? UInt64, let at = a[.modificationDate] as? Date, at > old, size != read[path] else { return nil }
            return (path, isClaude, (read[path] ?? 0) > size ? 0 : read[path] ?? 0)
        }
        var found = [([Moment], UInt64)?](repeating: nil, count: todo.count)
        let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: todo.count) { i in
            let r = autoreleasepool { SessionFile.moments(todo[i].0, claude: todo[i].1, from: todo[i].2) }
            lock.lock(); found[i] = r; lock.unlock()
        }
        for (i, f) in found.enumerated() { if let f { moments += f.0; read[todo[i].0] = f.1 } }
        read = read.filter { k, _ in fm.fileExists(atPath: k) }
        var seen = Set<String>()
        moments = moments.filter { $0.at > old.timeIntervalSince1970 && seen.insert("\($0.at) \($0.folder)").inserted }.sorted { $0.at < $1.at }

        var repos: [String: String?] = [:]
        func repo(_ f: String) -> String? { if repos[f] == nil { repos[f] = .some(Git.root(f)) }; return repos[f]! }
        func project(_ f: String) -> String { Self.project(f, roots: roots, repo: repo) }
        let places = Set(roots.flatMap(Git.below) + moments.compactMap { m in roots.contains { m.folder == $0 || m.folder.hasPrefix($0 + "/") } ? repo(m.folder) : nil })
        let commits = Git.commits(Array(places), since: old)
        // The first day may have been cut in half.
        let first = Day(working: old).adding(1).text
        merge(Self.add(moments, commits: commits, project: project).filter { $0.key >= first })
    }
}

/// When something was asked in a session, and in which folder.
enum SessionFile {
    static func moments(_ path: String, claude: Bool, from: UInt64) -> ([WorkLog.Moment], UInt64)? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        let top = (try? h.read(upToCount: 400_000)) ?? Data()
        var folder = ""
        if !claude {        // Codex says it once, at the top
            guard let end = top.firstIndex(of: 10), let p = json(top[..<end])?["payload"] as? [String: Any], p["source"] is String, let c = p["cwd"] as? String, !isPassing(c) else { return ([], size(h)) }
            folder = c
        } else {            // where the session was started
            folder = top.split(separator: 10).lazy.compactMap { json($0)?["cwd"] as? String }.first ?? ""
            if isPassing(folder) { return ([], size(h)) }       // a test, or a program that asked something
        }
        try? h.seek(toOffset: from)
        var out: [WorkLog.Moment] = [], rest = Data(), done = from
        while let part = try? h.read(upToCount: 8 << 20), !part.isEmpty {
            rest.append(part)
            guard let last = rest.lastIndex(of: 10) else { continue }
            for l in rest[...last].split(separator: 10) {
                guard var m = moment(l, claude: claude, folder: folder) else { continue }
                if isPassing(m.folder) { m.folder = folder } else { folder = m.folder }     // it went to a temporary folder for a while
                out.append(m)
            }
            done += UInt64(last - rest.startIndex + 1); rest = Data(rest[(last + 1)...])
        }
        return (out, done)
    }
    static func isPassing(_ f: String) -> Bool { ["/private/", "/tmp/", "/var/"].contains { f.hasPrefix($0) } }
    private static func size(_ h: FileHandle) -> UInt64 { (try? h.seekToEnd()) ?? 0 }
    private static func json(_ d: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
    private static let user = Data("\"type\":\"user\"".utf8), tool = Data("\"tool_result\"".utf8), task = Data("\"type\":\"task_started\"".utf8)

    static func moment(_ l: Data, claude: Bool, folder: String = "") -> WorkLog.Moment? {
        if !claude {
            guard l.prefix(400).range(of: task) != nil, let d = json(l), let at = (d["timestamp"] as? String).flatMap(time) else { return nil }
            return .init(at: at, folder: folder)
        }
        guard l.range(of: user) != nil, l.range(of: tool) == nil, let d = json(l), d["type"] as? String == "user",
              d["isMeta"] as? Bool != true, d["isSidechain"] as? Bool != true, d["isCompactSummary"] as? Bool != true,
              let c = d["cwd"] as? String, let at = (d["timestamp"] as? String).flatMap(time) else { return nil }
        let content = (d["message"] as? [String: Any])?["content"]
        let text = content as? String ?? (content as? [[String: Any]])?.compactMap { $0["text"] as? String }.joined(separator: " ") ?? ""
        // Written by a program, not by a person.
        if ["<task-notification", "<local-command", "<command-name", "Caveat:", "This session is being continued"].contains(where: text.hasPrefix) { return nil }
        return .init(at: at, folder: c)
    }
    /// 2026-12-24T14:14:38.123Z, always in UTC.
    static func time(_ s: String) -> Double? {
        let n = s.utf8.map { Int($0) - 48 }
        guard n.count >= 20, n.count < 40 else { return nil }
        func two(_ i: Int) -> Int { n[i] * 10 + n[i + 1] }
        var y = two(0) * 100 + two(2); let m = two(5), d = two(8)
        guard (1...12).contains(m), (1...31).contains(d) else { return nil }
        y -= m <= 2 ? 1 : 0
        let era = y / 400, yoe = y - era * 400, doy = (153 * (m + (m > 2 ? -3 : 9)) + 2) / 5 + d - 1, doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return Double((era * 146097 + doe - 719468) * 86400 + two(11) * 3600 + two(14) * 60 + two(17))
    }
}

struct Commit: Equatable { var at: Double, folder: String, text: String }

enum Git {
    static func run(_ root: String, _ a: [String], seconds: Double = 60) -> (ok: Bool, out: String, err: String) {
        guard let g = Tool.path("git"), let r = Tool.run(g, ["--no-optional-locks", "-c", "core.quotepath=false", "-c", "core.fsmonitor=false", "-C", root] + a, seconds: seconds) else { return (false, "", "Git isn't installed") }
        return (r.status == 0, String(decoding: r.out, as: UTF8.self), String(decoding: r.err, as: UTF8.self))
    }
    static func line(_ root: String, _ a: [String]) -> String { run(root, a).out.trimmingCharacters(in: .whitespacesAndNewlines) }
    static func root(_ folder: String) -> String? {
        var d = folder
        while d.count > 1, d != home { if FileManager.default.fileExists(atPath: d + "/.git") { return d }; d = (d as NSString).deletingLastPathComponent }
        return nil
    }
    /// The repositories in a folder and one folder further down.
    static func below(_ folder: String) -> [String] {
        let fm = FileManager.default
        func inside(_ f: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: f)) ?? []).filter { !$0.hasPrefix(".") && $0 != "node_modules" }.map { f + "/" + $0 } }
        func isRepo(_ f: String) -> Bool { fm.fileExists(atPath: f + "/.git") }
        if isRepo(folder) { return [folder] }
        return inside(folder).flatMap { isRepo($0) ? [$0] : inside($0).filter(isRepo) }
    }
    /// Whether a commit was made by the person this Mac belongs to.
    static func isMine(name: String, email: String, me: (name: String, email: String)) -> Bool {
        let e = email.lowercased(), n = me.name.lowercased()
        return !me.email.isEmpty && e == me.email.lowercased() || !n.isEmpty && (name.lowercased() == n || e.hasSuffix("+\(n)@users.noreply.github.com"))
    }
    static func commits(_ repos: [String], since: Date) -> [Commit] {
        let lock = NSLock(); var out: [Commit] = []
        DispatchQueue.concurrentPerform(iterations: repos.count) { i in
            let r = repos[i], me = (line(r, ["config", "user.name"]), line(r, ["config", "user.email"]))
            let l = run(r, ["log", "--all", "--no-merges", "--since=@\(Int(since.timeIntervalSince1970))", "--format=%at%x09%an%x09%ae%x09%s"]).out.split(separator: "\n").compactMap { l -> Commit? in
                let p = l.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
                guard p.count == 4, let at = Double(p[0]), isMine(name: p[1], email: p[2], me: me) else { return nil }
                return Commit(at: at, folder: r, text: p[3])
            }
            lock.lock(); out += l; lock.unlock()
        }
        return out
    }
}
