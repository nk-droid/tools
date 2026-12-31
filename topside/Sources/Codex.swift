import Foundation

/// What one Codex session file tells us, fed line by line.
struct CodexLog: LineFed {
    var facts = Transcript()       // runs, activity, reply and open question
    var busySince: Date?
    var ended: Date?
    var stopped: String?           // why the last task ended early
    var outOfUsage = false
    var limits: Limits?

    mutating func feed(_ line: Data, history: Bool) {
        let head = line.prefix(400)
        let task = head.has("\"type\":\"task_started\"") || head.has("\"type\":\"task_complete\"") || head.has("\"type\":\"turn_aborted\"")
        let other = !history && (head.has("\"type\":\"agent_message\"") || head.has("\"type\":\"AgentMessage\"") || head.has("\"type\":\"token_count\"") || head.has("\"type\":\"function_call"))
        guard task || other, let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let p = d["payload"] as? [String: Any], let type = p["type"] as? String else { return }
        func time(_ key: String) -> Date? { (p[key] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } }

        switch type {
        case "task_started":
            busySince = time("started_at"); ended = nil; stopped = nil; outOfUsage = false
            facts.activity = ""; facts.reply = ""; facts.openQuestion = nil; facts.interrupted = false
        case "task_complete", "turn_aborted":
            busySince = nil; facts.openQuestion = nil
            ended = time("completed_at") ?? (d["timestamp"] as? String).flatMap(Transcript.date)
            facts.reply = p["last_agent_message"] as? String ?? ""
            facts.interrupted = type == "turn_aborted"
            if let e = p["error"] as? [String: Any] {
                outOfUsage = (e["codex_error_info"] as? String)?.contains("usage_limit") == true
                stopped = outOfUsage ? "Ran out of Codex usage before finishing" : "Stopped with an error"
            } else if type == "task_complete", let ms = (p["duration_ms"] as? NSNumber)?.doubleValue { facts.runs.append(ms / 1000) }
        case "agent_message":
            facts.activity = firstLine(p["message"] as? String ?? "")
        case "item_completed":          // newer versions
            if let i = p["item"] as? [String: Any], i["type"] as? String == "AgentMessage" { facts.activity = firstLine((i["content"] as? [[String: Any]] ?? []).compactMap { $0["text"] as? String }.joined()) }
        case "token_count":
            if let r = p["rate_limits"] as? [String: Any], let t = (d["timestamp"] as? String).flatMap(Transcript.date),
               let l = parseCodexLimits(r, asOf: t) { limits = l }
        case "function_call" where p["name"] as? String == "request_user_input":
            let a = (p["arguments"] as? String).flatMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) } as? [String: Any]
            let q = (a?["questions"] as? [[String: Any]])?.first?["question"] as? String
            facts.openQuestion = (p["call_id"] as? String ?? "", q ?? "Codex has a question for you")
        case "function_call_output":
            if let q = facts.openQuestion, q.id == p["call_id"] as? String { facts.openQuestion = nil }
        default: break
        }
    }
}

/// Codex writes the same limits in two spellings: files and live answers.
func parseCodexLimits(_ r: [String: Any], asOf: Date) -> Limits? {
    guard (r["limit_id"] ?? r["limitId"]) as? String == "codex" else { return nil }
    var out = Limits(asOf: asOf)
    for case let w as [String: Any] in [r["primary"], r["secondary"]] {
        guard let used = (w["used_percent"] ?? w["usedPercent"]) as? NSNumber,
              let minutes = (w["window_minutes"] ?? w["windowDurationMins"]) as? NSNumber else { continue }
        let reset = ((w["resets_at"] ?? w["resetsAt"]) as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) }
        let l = Limit(used: used.doubleValue, resets: reset, window: minutes.doubleValue * 60)
        if minutes.intValue <= 1440 { out.fiveHour = l } else { out.weekly = l }
    }
    return out.fiveHour == nil && out.weekly == nil ? nil : out
}

/// Open Codex sessions. A running Codex holds a lock file for each session it
/// has open, so the files it has open say which sessions those are.
final class CodexSessions {
    private struct Thread { var reader: Reader<CodexLog>; var cwd: String; var byUser: Bool; var parent: String?; var nickname: String; var vscode: Bool; var created: Date }
    private var threads: [String: Thread] = [:]
    private var names: [String: String] = [:], namesDate: Date?
    private var files: [String: (pid: Int32, path: String?)] = [:], scanned = Date.distantPast
    private(set) var limits: Limits?
    static let dir = home + "/.codex"

    func load(now: Date) -> [Session] {
        // Looking through every process is the slow part, and sessions rarely open or close.
        if now.timeIntervalSince(scanned) >= 10 { files = Self.openFiles(); scanned = now }
        let open = files
        threads = threads.filter { open[$0.key] != nil }
        for (id, f) in open where threads[id] == nil { threads[id] = f.path.flatMap(Self.thread) }
        let mine = threads.filter { $0.value.byUser }, agents = threads.filter { $0.value.parent != nil }
        let readers = (Array(mine.values) + Array(agents.values)).map(\.reader)
        DispatchQueue.concurrentPerform(iterations: readers.count) { readers[$0].update() }
        limits = readers.compactMap { $0.state.limits }.max { $0.asOf < $1.asOf }
        loadNames()
        let pool = mine.values.flatMap { $0.reader.state.facts.runs }
        return mine.map { id, t in
            let log = t.reader.state, since = log.busySince ?? log.ended ?? t.created
            let helpers = agents.compactMap { key, a -> BackgroundTask? in
                guard a.parent == id, let start = a.reader.state.busySince else { return nil }
                return BackgroundTask(id: key, kind: .agent, started: start, name: names[key] ?? a.nickname, activity: a.reader.state.facts.activity)
            }.sorted { $0.started < $1.started }
            let (state, detail, eta) = classify(status: log.busySince == nil ? "idle" : "busy", since: since, now: now, transcript: log.facts,
                                                lastWrite: nil, alerts: Alerts(), pool: pool, background: helpers, stopped: log.stopped)
            return Session(id: id, provider: .codex, pid: open[id]?.pid ?? 0, project: (SessionStore.root(t.cwd) as NSString).lastPathComponent,
                           title: names[id] ?? "", detail: detail, state: state, since: since, eta: eta,
                           inBackground: log.busySince == nil && state == .working, cwd: t.cwd, inVSCode: t.vscode, outOfUsage: log.outOfUsage,
                           helpers: helpers, ended: log.busySince == nil, interrupted: log.facts.interrupted)
        }
    }

    /// Where a session ran and whether it is one of the user's own.
    static func about(_ path: String) -> (cwd: String, byUser: Bool, vscode: Bool, parent: String?)? { thread(path).map { ($0.cwd, $0.byUser, $0.vscode, $0.parent) } }

    private static func thread(_ path: String) -> Thread? {
        guard let h = FileHandle(forReadingAtPath: path) else { return nil }
        defer { try? h.close() }
        guard let start = try? h.read(upToCount: 4 << 20), let end = start.firstIndex(of: 10),
              let d = (try? JSONSerialization.jsonObject(with: start[..<end])) as? [String: Any],
              let p = d["payload"] as? [String: Any] else { return nil }
        let origin = p["originator"] as? String ?? "", source = p["source"] as? String
        let spawn = ((p["source"] as? [String: Any])?["subagent"] as? [String: Any])?["thread_spawn"] as? [String: Any]
        return Thread(reader: Reader(path: path), cwd: p["cwd"] as? String ?? "",
                      byUser: p["parent_thread_id"] == nil && (p["thread_source"] as? String ?? "user") == "user" && source != nil && source != "exec",
                      parent: (spawn?["parent_thread_id"] ?? p["parent_thread_id"]) as? String, nickname: p["agent_nickname"] as? String ?? "Agent",
                      vscode: source == "vscode" || origin.contains("vscode"),
                      created: (p["timestamp"] as? String).flatMap(Transcript.date) ?? Date())
    }

    private func loadNames() {
        let path = Self.dir + "/session_index.jsonl"
        let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        guard date != namesDate else { return }
        namesDate = date
        names = Self.allNames()
    }

    /// Session names by id.
    static func allNames() -> [String: String] {
        var out: [String: String] = [:]
        for line in (FileManager.default.contents(atPath: dir + "/session_index.jsonl") ?? Data()).split(separator: 10) {
            guard let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
                  let id = d["id"] as? String, let n = d["thread_name"] as? String else { continue }
            out[id] = n
        }
        return out
    }

    /// Process ids of running Codex programs, newest first.
    static func processes() -> [Int32] {
        var pids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        var found: [(Int32, UInt64)] = []
        for pid in pids.prefix(max(0, n)) where pid > 0 {
            var name = [CChar](repeating: 0, count: 64)
            guard proc_name(pid, &name, 64) > 0, String(cString: name) == "codex" else { continue }
            var info = proc_bsdinfo()
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { continue }
            found.append((pid, info.pbi_start_tvsec))
        }
        return found.sorted { $0.1 > $1.1 }.map(\.0)
    }

    /// Session id to the process that has it open and its session file.
    private static func openFiles() -> [String: (pid: Int32, path: String?)] {
        var locks: [String: Int32] = [:], logs: [String] = []
        for pid in processes() {
            let size = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, nil, 0)
            guard size > 0 else { continue }
            var fds = [proc_fdinfo](repeating: proc_fdinfo(), count: Int(size) / MemoryLayout<proc_fdinfo>.stride + 16)
            let got = proc_pidinfo(pid, PROC_PIDLISTFDS, 0, &fds, Int32(fds.count * MemoryLayout<proc_fdinfo>.stride))
            for fd in fds.prefix(max(0, Int(got)) / MemoryLayout<proc_fdinfo>.stride) where fd.proc_fdtype == UInt32(PROX_FDTYPE_VNODE) {
                var v = vnode_fdinfowithpath()
                guard proc_pidfdinfo(pid, fd.proc_fd, PROC_PIDFDVNODEPATHINFO, &v, Int32(MemoryLayout<vnode_fdinfowithpath>.size)) > 0 else { continue }
                let path = withUnsafeBytes(of: &v.pvip.vip_path) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                if path.contains("/thread-writer-locks/"), path.hasSuffix(".lock") {
                    let id = ((path as NSString).lastPathComponent as NSString).deletingPathExtension
                    if !id.hasPrefix(".") { locks[id] = pid }
                } else if path.contains("/.codex/sessions/"), path.hasSuffix(".jsonl") { logs.append(path) }
            }
        }
        var out: [String: (pid: Int32, path: String?)] = [:]
        for (id, pid) in locks { out[id] = (pid, logs.first { $0.contains(id) } ?? find(id)) }
        return out
    }

    static func log(_ id: String) -> String? { find(id) }
    private static func find(_ id: String) -> String? {
        let e = FileManager.default.enumerator(atPath: dir + "/sessions")
        while let f = e?.nextObject() as? String { if f.hasSuffix(".jsonl"), f.contains(id) { return "\(dir)/sessions/\(f)" } }
        return nil
    }
}
