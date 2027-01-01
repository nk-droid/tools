import Foundation
import SQLite3

// Antigravity keeps every conversation in a small database of its own, one row for each step. They are only read here.

/// A message in Google's compact format, read without its description: the first number, text or message of each field.
struct Proto {
    private let data: Data
    private var numbers: [Int: UInt64] = [:], parts: [Int: Range<Int>] = [:]

    init(_ data: Data) {
        self.data = data
        var i = data.startIndex
        let end = data.endIndex
        func number() -> UInt64? {
            var v: UInt64 = 0, shift: UInt64 = 0
            while i < end, shift < 64 {
                let b = data[i]; i += 1
                v |= UInt64(b & 0x7f) << shift; shift += 7
                if b < 0x80 { return v }
            }
            return nil
        }
        while i < end, let key = number() {
            let id = Int(key >> 3)
            switch key & 7 {
            case 0: guard let v = number() else { return }; if numbers[id] == nil { numbers[id] = v }
            case 1: i += 8
            case 5: i += 4
            case 2:
                guard let n = number(), n <= UInt64(end - i) else { return }
                if parts[id] == nil { parts[id] = i..<i + Int(n) }
                i += Int(n)
            default: return
            }
        }
    }
    func has(_ id: Int) -> Bool { numbers[id] != nil || parts[id] != nil }
    func number(_ id: Int) -> Int { Int(truncatingIfNeeded: numbers[id] ?? 0) }
    func bytes(_ id: Int) -> Data { parts[id].map { data[$0] } ?? Data() }
    func text(_ id: Int) -> String { String(decoding: bytes(id), as: UTF8.self) }
    subscript(_ id: Int) -> Proto { Proto(bytes(id)) }
    /// This message as a time.
    var date: Date? { number(1) > 0 ? Date(timeIntervalSince1970: Double(number(1)) + Double(number(2)) / 1e9) : nil }
}

/// One step of a conversation.
struct AntigravityStep {
    enum Kind { case user, model, failure, message, tool, other }
    var index = 0, kind = Kind.other, status = 3, at = Date.distantPast, end: Date?
    var text = ""                 // what the person, the model or a message said, or what went wrong
    var goesOn = false            // the model called tools, so it isn't done
    var tool = "", input: [String: Any] = [:]
    var task: BackgroundTask?     // a command that went on in the background
    var cost = 0.0, other = false                 // other: it used a Claude or GPT model

    var isOver: Bool { [3, 4, 5, 6, 7, 12].contains(status) }
    var isStopped: Bool { status == 6 || status == 12 }
    var waits: Bool { status == 9 }

    init() {}
    init(index: Int, type: Int, status: Int, about: Data, payload: Data, task details: Data) {
        let a = Proto(about), p = Proto(payload), call = a[4]
        self.index = index; self.status = status
        at = a[1].date ?? .distantPast; end = a[7].date ?? a[8].date
        switch type {
        case 14: kind = .user; text = p[19].text(2)
        case 15:
            kind = .model
            let r = p[20]
            text = r.text(8).isEmpty ? r.text(1) : r.text(8); goesOn = r.has(7)
        case 17: kind = .failure; let e = p[24][3]; text = e.text(1) + "\n" + e.text(2) + (e.number(7) == 429 ? "\nRESOURCE_EXHAUSTED" : "")
        case 101: kind = .message; text = p[114].text(1)
        default:
            guard call.has(2) else { break }
            kind = .tool; tool = call.text(2)
            input = (try? JSONSerialization.jsonObject(with: call.bytes(3))) as? [String: Any] ?? [:]
        }
        if a.has(9) {
            let u = a[9]
            other = [26, 31, 32].contains(u.number(6))
            // Like the other tools: what was read again is cheap, and answers cost the most.
            cost = (Double(u.number(2)) + Double(u.number(4)) + Double(u.number(5)) * 0.1 + Double(u.number(3)) * 6) / 1e6
        }
        if !details.isEmpty {
            let d = Proto(details), name = d.text(7)
            task = BackgroundTask(id: d.text(1), kind: .command, started: d[8].date ?? at, name: firstLine(name.isEmpty ? d.text(4) : name))
        }
    }

    /// What a tool is used for, or nil when that says nothing about the work.
    static func describe(_ tool: String, _ input: [String: Any]) -> String? {
        if let s = input["toolSummary"] as? String, !s.isEmpty { return firstLine(s) }
        let file = (["Path", "TargetFile", "AbsolutePath"].lazy.compactMap { input[$0] as? String }.first).map { ($0 as NSString).lastPathComponent } ?? "a file"
        switch tool {
        case "read_file", "view_file": return "Reading \(file)"
        case "edit_file", "write_file", "write_to_file", "replace_file_content", "multi_replace_file_content": return "Editing \(file)"
        case "run_command": return "Running a command"
        case "search_web", "read_url_content": return "Searching the web"
        case "generate_image": return "Making a picture"
        case "invoke_subagent", "manage_subagents", "send_message": return "Working with its agents"
        case "manage_task": return "Checking on a command"
        case "enter_plan_mode": return "Planning"
        case "ask_question", "exit_plan_mode": return waitingForAnswer
        case "update_steps", "update_focus": return nil
        default: return "Using \(tool.replacingOccurrences(of: "_", with: " "))"
        }
    }
    /// What it waits for.
    var question: String {
        if tool == "ask_question" { return ((input["questions"] as? [[String: Any]])?.first?["question"] as? String) ?? "Antigravity has a question for you" }
        if tool == "exit_plan_mode" { return "A plan is ready for you to approve" }
        return "Asked for permission" + (Self.describe(tool, input).map { ": " + $0 } ?? "")
    }
}

/// What the steps of one conversation tell us.
struct AntigravityLog {
    var facts = Transcript()      // runs, activity, reply and open question
    var busySince: Date?, ended: Date?, asked: Date?
    var woken: Date?              // a message came in after it stopped, which mostly sets it to work again
    var stopped: String?, outOfUsage = false
    var usesOther = false         // the last model was one of Claude or GPT, which have limits of their own
    var inTool = false
    var tasks: [String: BackgroundTask] = [:]
    var last = Date.distantPast, first = ""
    var done: [Finish] = [], costs: [Cost] = []
    var edits: [(path: String, at: Double)] = [], places: [(path: String, at: Double)] = []
    private var began: Date?      // like busySince, but waiting for a background command doesn't end it

    mutating func feed(_ s: AntigravityStep) {
        let before = last
        last = max(last, s.at, s.end ?? .distantPast)
        if s.cost > 0 { usesOther = s.other; if !s.other { costs.append(Cost(id: "\(s.at.timeIntervalSince1970)".hashValue, at: s.at.timeIntervalSince1970, amount: s.cost)) } }
        switch s.kind {
        case .user:
            if first.isEmpty { first = s.text }
            if s.at.timeIntervalSince(before) > 1800 { busySince = nil }       // what came before was cut off
            if busySince == nil { busySince = s.at; began = s.at }
            clear()
        case .message:
            guard s.text.hasPrefix("[") else { return }
            if let id = s.text.firstMatch(of: #/sender=(\S+)/#).map({ String($0.1) }), tasks[id] != nil {
                if s.text.contains("is still running") { return }
                tasks[id] = nil
            }
            if busySince == nil, s.text.hasPrefix("[Message]") || s.text.hasPrefix("[Notice]") { woken = s.at }
        case .failure:
            // It tries again by itself after most errors.
            if s.text.contains("API error (attempt") { return }
            outOfUsage = s.text.contains("RESOURCE_EXHAUSTED") || s.text.contains("quota reached")
            if outOfUsage { usesOther = s.text.contains("Third-party") }
            stopped = outOfUsage ? "Ran out of Antigravity usage before finishing" : "Stopped with an error"
            stop(s.end ?? s.at, finished: false)
        case .model, .tool:
            if busySince == nil {
                // Tools that ran at the same time can be listed after the reply.
                if let e = ended, s.at <= e { return }
                busySince = woken ?? s.at; if began == nil { began = busySince }
                clear()
            }
            inTool = false; facts.openQuestion = nil; asked = nil
            if s.isStopped {
                // Stopping a command in the background doesn't stop the work.
                if let t = s.task { tasks[t.id] = nil } else { stop(s.end ?? s.at, finished: false); facts.interrupted = true }
                return
            }
            if s.kind == .model {
                guard !s.text.isEmpty, !s.goesOn, s.isOver, s.status != 7 else { return }
                facts.reply = s.text
                stop(s.end ?? s.at, finished: true)
                return
            }
            if let t = s.task { tasks[t.id] = t }
            if let a = AntigravityStep.describe(s.tool, s.input) { facts.activity = a }
            if s.waits { facts.openQuestion = ("\(s.index)", s.question); asked = s.at } else { inTool = !s.isOver && s.task == nil }
            let at = s.at.timeIntervalSince1970
            if ["edit_file", "write_file", "write_to_file", "replace_file_content", "multi_replace_file_content"].contains(s.tool), let p = (s.input["Path"] ?? s.input["TargetFile"]) as? String { edits.append((p, at)) }
            if s.tool == "run_command", let c = s.input["CommandLine"] as? String { places += EditLog.folders(c).map { ($0, at) } }
        case .other: break
        }
    }
    /// A run begins or goes on.
    private mutating func clear() {
        woken = nil; ended = nil; stopped = nil; outOfUsage = false; inTool = false; asked = nil
        facts.activity = ""; facts.reply = ""; facts.openQuestion = nil; facts.interrupted = false
    }
    private mutating func stop(_ at: Date, finished: Bool) {
        if finished, let b = busySince { facts.runs.append(max(0, at.timeIntervalSince(b))) }
        busySince = nil; ended = at; inTool = false; facts.openQuestion = nil; asked = nil
        if !finished { began = nil; facts.reply = ""; return }
        guard tasks.values.allSatisfy({ !$0.counts(at) }) else { return }      // only a pause
        done.append(Finish(at: at, took: began.map { at.timeIntervalSince($0) } ?? 0, text: String(firstLine(facts.reply).prefix(300)), question: closingQuestion(facts.reply)))
        began = nil
    }

    /// Whether it is at work. `written` is when its file last changed, `since` when Antigravity was started: what was going on before that is over.
    func isBusy(_ now: Date, written: Date, since: Date) -> Bool {
        guard busySince ?? woken != nil, last >= since else { return false }
        if facts.openQuestion != nil || inTool { return true }
        return now.timeIntervalSince(max(written, last)) < (busySince == nil ? 120 : 1800)
    }
}

extension BackgroundTask {
    /// A command that has run for hours is probably a server.
    func counts(_ now: Date) -> Bool { now.timeIntervalSince(started) < (kind == .command ? 10800 : 43200) }
}

/// Opens a database of another program without changing anything there.
final class Database {
    private var db: OpaquePointer?

    init?(_ path: String) {
        let url = "file:" + (path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path)
        // What was written last can be in a second file. Without one, reading as usual would create it.
        let more = ((try? FileManager.default.attributesOfItem(atPath: path + "-wal"))?[.size] as? NSNumber)?.intValue ?? 0
        for mode in more > 0 ? ["?mode=ro", "?immutable=1"] : ["?immutable=1"] {
            if sqlite3_open_v2(url + mode, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK, sqlite3_busy_timeout(db, 200) == SQLITE_OK, sqlite3_exec(db, "SELECT 1 FROM sqlite_master", nil, nil, nil) == SQLITE_OK { return }
            sqlite3_close(db); db = nil
        }
        return nil
    }
    deinit { sqlite3_close(db) }

    struct Row {
        let s: OpaquePointer
        func int(_ i: Int32) -> Int { Int(sqlite3_column_int64(s, i)) }
        func data(_ i: Int32) -> Data { sqlite3_column_blob(s, i).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(s, i))) } ?? Data() }
        func text(_ i: Int32) -> String { sqlite3_column_text(s, i).map { String(cString: $0) } ?? "" }
    }
    /// False when it couldn't be read to the end.
    func each(_ sql: String, _ row: (Row) -> Void) -> Bool {
        var s: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &s, nil) == SQLITE_OK, let s else { return false }
        defer { sqlite3_finalize(s) }
        while true {
            switch sqlite3_step(s) {
            case SQLITE_ROW: autoreleasepool { row(Row(s: s)) }
            case SQLITE_DONE: return true
            default: return false
            }
        }
    }
}

/// When a database last changed, with the second file it writes to first.
func stamp(_ path: String) -> (key: String, at: Date)? {
    func look(_ p: String) -> (Date, Int)? {
        guard let a = try? FileManager.default.attributesOfItem(atPath: p), let d = a[.modificationDate] as? Date else { return nil }
        return (d, (a[.size] as? NSNumber)?.intValue ?? 0)
    }
    guard let a = look(path) else { return nil }
    let b = look(path + "-wal").flatMap { $0.1 > 0 ? $0 : nil }
    return ("\(a.0.timeIntervalSince1970) \(a.1) \(b?.0.timeIntervalSince1970 ?? 0) \(b?.1 ?? 0)", max(a.0, b?.0 ?? a.0))
}

/// One conversation. Steps that are over are read once.
final class AntigravityFile {
    let path: String
    private(set) var log = AntigravityLog(), written = Date.distantPast
    private(set) var cwd = "", parent = "", root = ""
    private var settled = AntigravityLog(), next = 0, mark = Data(), key = ""

    init(path: String) { self.path = path }
    var id: String { ((path as NSString).lastPathComponent as NSString).deletingPathExtension }

    func update() {
        guard let s = stamp(path), s.key != key, let db = Database(path) else { return }
        // Going back to an earlier message takes steps away.
        if next > 0 {
            var same = false
            _ = db.each("SELECT metadata FROM steps WHERE idx = \(next - 1)") { same = Proto($0.data(0)).bytes(1) == mark }
            if !same { settled = AntigravityLog(); next = 0 }
        }
        var steps: [AntigravityStep] = [], marks: [Data] = []
        // Of the big part only what people and models wrote is needed.
        guard db.each("SELECT idx, step_type, status, metadata, CASE WHEN step_type IN (14, 15, 17, 101) THEN step_payload END, task_details FROM steps WHERE idx >= \(next) ORDER BY idx", { r in
            let about = r.data(3)
            steps.append(AntigravityStep(index: r.int(0), type: r.int(1), status: r.int(2), about: about, payload: r.data(4), task: r.data(5))); marks.append(Data(Proto(about).bytes(1)))
        }) else { return }
        let over = steps.firstIndex { !$0.isOver } ?? steps.count
        for s in steps[..<over] { settled.feed(s) }
        if over > 0 { next = steps[over - 1].index + 1; mark = marks[over - 1] }
        log = settled
        for s in steps[over...] { log.feed(s) }
        if cwd.isEmpty {
            _ = db.each("SELECT data FROM trajectory_metadata_blob LIMIT 1") { r in
                let m = Proto(r.data(0)), w = m[1].text(1)
                cwd = URL(string: w).flatMap { $0.isFileURL ? $0.path : nil } ?? ""
                parent = m.text(5); root = m.text(6)
            }
        }
        key = s.key; written = s.at
    }
}

/// Every conversation of the last week, for all pages of the board. Antigravity, its editor and its command-line tool each have a folder.
final class Antigravity {
    static let shared = Antigravity()
    static let apps = ["antigravity": "com.google.antigravity", "antigravity-ide": "com.google.antigravity-ide", "antigravity-cli": ""]

    struct Talk { var id: String, app: String, title: String, cwd: String, root: String, log: AntigravityLog, written: Date; var isAgent: Bool { root != id } }

    private let dir: String, lock = NSLock()
    private var files: [String: (file: AntigravityFile, app: String)] = [:]
    private var titles: [String: [String: String]] = [:], titleKeys: [String: String] = [:]
    private var running: [(pid: Int32, started: Date, hub: Bool)] = [], scanned = Date.distantPast

    init(dir: String = home + "/.gemini") { self.dir = dir }

    func talks(since: Date, now: Date = Date()) -> [Talk] {
        lock.lock(); defer { lock.unlock() }
        let week = now.addingTimeInterval(-8 * 86400)
        var found: [String: (path: String, app: String, at: Date)] = [:]
        for (folder, app) in Self.apps {
            let d = "\(dir)/\(folder)/conversations"
            for f in (try? FileManager.default.contentsOfDirectory(atPath: d)) ?? [] where f.hasSuffix(".db") {
                let id = String(f.dropLast(3))
                guard let s = stamp("\(d)/\(f)"), s.at > week, s.at > found[id]?.at ?? .distantPast else { continue }
                found[id] = ("\(d)/\(f)", app, s.at)
            }
            let list = "\(dir)/\(folder)/conversation_summaries.db"
            if let s = stamp(list), s.key != titleKeys[folder], let db = Database(list) {
                var t: [String: String] = [:]
                if db.each("SELECT conversation_id, title, preview FROM conversation_summaries", { r in t[r.text(0)] = r.text(1).isEmpty ? r.text(2) : r.text(1) }) { titles[folder] = t }
                titleKeys[folder] = s.key         // a new list has no table yet, so it is only read again once it changes
            }
        }
        files = files.filter { found[$0.key]?.path == $0.value.file.path }
        for (id, f) in found where files[id] == nil { files[id] = (AntigravityFile(path: f.path), f.app) }
        let some = files.filter { found[$0.key]!.at >= since }.map(\.value)
        DispatchQueue.concurrentPerform(iterations: some.count) { some[$0].file.update() }
        let names = titles.values.reduce(into: [String: String]()) { $0.merge($1) { a, b in a.isEmpty ? b : a } }
        return some.compactMap { f, app in
            guard f.written > .distantPast else { return nil }
            let t = names[f.id] ?? ""
            return Talk(id: f.id, app: app, title: String(firstLine(t.isEmpty ? f.log.first : t).prefix(120)), cwd: f.cwd, root: f.root.isEmpty ? f.parent.isEmpty ? f.id : f.parent : f.root, log: f.log, written: f.written)
        }
    }

    /// Conversations that did something in the last day, while Antigravity runs.
    func sessions(now: Date) -> [Session] {
        if now.timeIntervalSince(scanned) >= 10 { running = Self.processes(); scanned = now }
        return Self.sessions(talks(since: now.addingTimeInterval(-7 * 86400), now: now), started: running.map(\.started).min(), terminal: running.first { !$0.hub }?.pid ?? 0, aliases: SessionStore.aliases(), now: now)
    }
    static func sessions(_ all: [Talk], started: Date?, terminal: Int32 = 0, aliases: [String: String] = [:], now: Date) -> [Session] {
        guard let started else { return [] }
        let mine = all.filter { !$0.isAgent && ($0.log.last > now.addingTimeInterval(-86400) || $0.log.facts.openQuestion != nil && $0.log.last >= started) }, agents = all.filter(\.isAgent)
        let pool = all.filter { !$0.isAgent }.flatMap(\.log.facts.runs)
        return mine.map { t in
            let busy = t.log.isBusy(now, written: t.written, since: started), cut = !busy && t.log.busySince != nil
            let helpers = agents.compactMap { a -> BackgroundTask? in
                guard a.root == t.id, a.log.isBusy(now, written: a.written, since: started), let s = a.log.busySince ?? a.log.woken else { return nil }
                return BackgroundTask(id: a.id, kind: .agent, started: s, name: a.title.isEmpty ? "Agent" : a.title, activity: a.log.facts.activity)
            } + t.log.tasks.values.filter { $0.started >= started && $0.counts(now) }
            let sorted = helpers.sorted { $0.started < $1.started }, since = busy ? t.log.busySince ?? t.log.woken! : t.log.ended ?? t.log.last
            let (state, detail, eta) = classify(status: busy ? "busy" : "idle", since: since, now: now, transcript: t.log.facts, lastWrite: nil, alerts: Alerts(), pool: pool,
                                                background: sorted, stopped: busy ? nil : t.log.stopped)
            let root = SessionStore.root(t.cwd), behind = !busy && state == .working
            return Session(id: t.id, provider: .antigravity, pid: t.app.isEmpty ? terminal : 0, project: t.cwd.isEmpty ? "No folder" : aliases[root] ?? (root as NSString).lastPathComponent,
                           title: t.title, detail: detail, state: state, since: behind ? sorted[0].started : since, eta: eta, inBackground: behind, cwd: t.cwd,
                           outOfUsage: !busy && t.log.outOfUsage, helpers: sorted, ended: !busy, interrupted: cut || t.log.facts.interrupted,
                           waiting: busy && t.log.facts.openQuestion != nil, asked: busy ? t.log.asked : nil, app: t.app, usesOther: t.log.usesOther)
        }
    }

    /// What a conversation and its agents edited, and the folders they went to.
    func edits(_ id: String) -> (edits: [(path: String, at: Double)], places: [(path: String, at: Double)]) {
        let l = talks(since: .distantPast).filter { $0.root == id }
        return (l.flatMap(\.log.edits), l.flatMap(\.log.places))
    }

    /// Its programs that run agents. One of them, the hub, works for the apps and has no window.
    static func processes() -> [(pid: Int32, started: Date, hub: Bool)] {
        var pids = [Int32](repeating: 0, count: Int(proc_listallpids(nil, 0)) + 64)
        let n = Int(proc_listallpids(&pids, Int32(pids.count * MemoryLayout<Int32>.size)))
        return pids.prefix(max(0, n)).compactMap { pid in
            var name = [CChar](repeating: 0, count: 64)
            guard pid > 0, proc_name(pid, &name, 64) > 0, case let s = String(cString: name), s == "agy" || s.hasPrefix("language_server") else { return nil }
            var info = proc_bsdinfo()
            // Asking for the limits starts one too.
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0, info.pbi_ppid != UInt32(getpid()) else { return nil }
            if s != "agy" {        // other editors have a program with this name
                var path = [CChar](repeating: 0, count: 4096)
                guard proc_pidpath(pid, &path, 4096) > 0, String(cString: path).contains("ntigravity") else { return nil }
            }
            return (pid, Date(timeIntervalSince1970: Double(info.pbi_start_tvsec)), s != "agy" || info.e_tdev == UInt32.max)       // the command-line tool has a terminal
        }
    }
}

/// The answer of `agy usage --json`. Gemini models have one pair of limits, Claude and GPT models another.
func parseAntigravityLimits(_ data: Data, asOf: Date) -> Limits? {
    guard let d = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], d["status"] as? String == "SUCCESS",
          let groups = ((d["command"] as? [String: Any])?["data"] as? [String: Any])?["groups"] as? [[String: Any]] else { return nil }
    let iso = ISO8601DateFormatter(), fine = ISO8601DateFormatter()
    fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    func pair(_ g: [String: Any]) -> Limits.Pair {
        var p = Limits.Pair()
        for b in g["buckets"] as? [[String: Any]] ?? [] {
            let week = b["window"] as? String == "weekly", reset = (b["reset_time"] as? String).flatMap { iso.date(from: $0) ?? fine.date(from: $0) }
            // A zero is left out of the answer. Something with no number and no reset isn't a limit.
            guard let left = (b["remaining_fraction"] as? NSNumber)?.doubleValue ?? (reset == nil ? nil : 0) else { continue }
            // For an unused limit the reset is always a whole window away.
            let l = Limit(used: max(0, min(100, (1 - left) * 100)), resets: left >= 1 ? nil : reset, window: week ? 7 * 86400 : 5 * 3600)
            if week { p.weekly = l } else { p.fiveHour = l }
        }
        return p
    }
    func isGemini(_ g: [String: Any]) -> Bool { (g["buckets"] as? [[String: Any]] ?? []).contains { ($0["id"] as? String ?? "").hasPrefix("gemini") } || (g["name"] as? String ?? "").hasPrefix("Gemini") }
    guard let own = groups.first(where: isGemini).map(pair), own.fiveHour != nil || own.weekly != nil else { return nil }
    return Limits(fiveHour: own.fiveHour, weekly: own.weekly, asOf: asOf, other: groups.first { !isGemini($0) }.map(pair))
}
