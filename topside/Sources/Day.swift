import Foundation

/// Something a session finished.
struct Finish { var at: Date, took: Double, text: String, question: String? }

/// What a session did over the last two days.
struct Work {
    var id: String, provider: Provider, project: String, title: String, cwd: String, inVSCode: Bool
    var done: [Finish], running: Bool, app = ""
}

struct ProjectDay: Identifiable {
    var name: String, tools: [Provider], done: [Finish], total: Double   // newest first
    var id: String { name }
}

/// A day ends at 5 in the morning, so a late night counts as one day.
func dayStart(_ now: Date, _ cal: Calendar = .current) -> Date {
    cal.date(byAdding: .hour, value: 5, to: cal.startOfDay(for: now.addingTimeInterval(-5 * 3600)))!
}

/// What each project finished, the busiest first. Short runs are mostly quick answers, so they are left out
/// unless a project has nothing else.
func projectDays(_ work: [Work], from: Date, to: Date) -> [ProjectDay] {
    Dictionary(grouping: work, by: \.project).compactMap { name, list -> ProjectDay? in
        let all = list.flatMap { w in w.done.filter { $0.at >= from && $0.at < to } }.sorted { $0.at > $1.at }
        guard let newest = all.first else { return nil }
        let long = all.filter { $0.took >= 60 }
        let tools = Provider.allCases.filter { p in list.contains { w in w.provider == p && w.done.contains { $0.at >= from && $0.at < to } } }
        return ProjectDay(name: name, tools: tools, done: long.isEmpty ? [newest] : long, total: all.map(\.took).reduce(0, +))
    }.sorted { ($0.total, $0.name) > ($1.total, $1.name) }
}

/// Everything that waits for an answer: sessions that need you, and others that ended with a question.
/// Ones that were snoozed or removed are left out.
func waitingOnYou(_ work: [Work], open: [Session], away: [String: Away] = [:], now: Date = Date()) -> [Session] {
    let need = open.filter { $0.state == .needsYou }, ids = Set(need.map(\.id))
    return need + work.compactMap { w -> Session? in
        guard !ids.contains(w.id), !w.running, let last = w.done.last, let q = last.question, !(away[w.id]?.hides(last.at, now) ?? false) else { return nil }
        if var s = open.first(where: { $0.id == w.id }) {
            guard s.state != .working else { return nil }
            s.state = .needsYou; s.detail = q
            return s
        }
        return Session(id: w.id, provider: w.provider, pid: 0, project: w.project, title: w.title, detail: q, state: .needsYou, since: last.at,
                       cwd: w.cwd, inVSCode: w.inVSCode, app: w.app)
    }.sorted { $0.since > $1.since }
}

struct DayLog: LineFed {
    var facts = Transcript(), done: [Finish] = []
    var title = ""
    private var began: Date?, seenStop: Date?

    mutating func feed(_ line: Data, history: Bool) {
        if line.has("\"type\":\"ai-title\""), let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] { title = d["aiTitle"] as? String ?? title }
        let was = facts.runStart
        facts.feed(line)
        if began == nil { began = facts.runStart }
        guard let stop = facts.stoppedAt, stop != seenStop else {
            if was != nil, facts.runStart == nil { began = nil }   // stopped by hand or by a limit
            return
        }
        seenStop = stop
        // With agents or commands still running, this is only a pause.
        guard helpers(facts, since: .distantPast, now: stop).isEmpty else { return }
        if !facts.reply.isEmpty {
            done.append(Finish(at: stop, took: began.map { stop.timeIntervalSince($0) } ?? 0, text: String(firstLine(facts.reply).prefix(300)), question: closingQuestion(facts.reply)))
        }
        began = nil
    }
}

struct DayCodex: LineFed {
    var log = CodexLog(), done: [Finish] = []
    mutating func feed(_ line: Data, history: Bool) {
        let was = log.busySince
        log.feed(line, history: true)
        guard let was, log.busySince == nil, log.stopped == nil, !log.facts.interrupted, !log.facts.reply.isEmpty, let end = log.ended else { return }
        done.append(Finish(at: end, took: end.timeIntervalSince(was), text: String(firstLine(log.facts.reply).prefix(300)), question: closingQuestion(log.facts.reply)))
    }
}

/// Where the lines written after `date` start. Session files can be hundreds of MB, and they are in order of time.
func position(of date: Date, in path: String) -> UInt64 {
    guard let h = FileHandle(forReadingAtPath: path), var hi = try? h.seekToEnd() else { return 0 }
    defer { try? h.close() }
    var lo: UInt64 = 0, best: UInt64 = 0
    while hi > lo, hi - lo > 1 << 20 {
        let mid = lo + (hi - lo) / 2
        var found: (Date, UInt64)?
        autoreleasepool {
            try? h.seek(toOffset: mid)
            var data = Data()
            while found == nil, data.count < 32 << 20, let more = try? h.read(upToCount: 1 << 20), !more.isEmpty {
                data.append(more)
                var from = data.firstIndex(of: 10).map { $0 + 1 } ?? data.endIndex
                while let nl = data[from...].firstIndex(of: 10) {
                    if let d = (try? JSONSerialization.jsonObject(with: data[from..<nl])) as? [String: Any],
                       let t = (d["timestamp"] as? String).flatMap(Transcript.date) { found = (t, mid + UInt64(from)); break }
                    from = nl + 1
                }
            }
        }
        if let (t, at) = found, t < date { lo = max(mid, at); best = at } else { hi = mid }
    }
    return best
}

/// The folder a Claude session started in, from the top of its file. It can move to other folders later.
func startFolder(_ path: String) -> (cwd: String, entry: String) {
    guard let h = FileHandle(forReadingAtPath: path) else { return ("", "") }
    defer { try? h.close() }
    for line in ((try? h.read(upToCount: 2 << 20)) ?? Data()).split(separator: 10) where Data(line).has("\"cwd\":\"") {
        if let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let c = d["cwd"] as? String { return (c, d["entrypoint"] as? String ?? "") }
    }
    return ("", "")
}

/// Reads what was finished today and yesterday, from every session file written to since then.
final class DayReader {
    private var claude: [String: (reader: Reader<DayLog>, cwd: String, entry: String)] = [:]
    private var codex: [String: (reader: Reader<DayCodex>, cwd: String, byUser: Bool, vscode: Bool)] = [:]
    private var from = Date.distantPast

    func load(now: Date = Date()) -> [Work] {
        let start = dayStart(dayStart(now).addingTimeInterval(-3600 * 6))
        if start != from { claude = [:]; codex = [:]; from = start }
        let fm = FileManager.default, dir = home + "/.claude/projects"
        func recent(_ p: String) -> Bool { ((try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date).map { $0 >= start } ?? false }
        let mine = ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).flatMap { p in
            ((try? fm.contentsOfDirectory(atPath: "\(dir)/\(p)")) ?? []).filter { $0.hasSuffix(".jsonl") }.map { "\(dir)/\(p)/\($0)" } }.filter(recent)
        let theirs = ((try? fm.subpathsOfDirectory(atPath: CodexSessions.dir + "/sessions")) ?? [])
            .filter { $0.hasSuffix(".jsonl") }.map { CodexSessions.dir + "/sessions/" + $0 }.filter(recent)

        let newMine = mine.filter { claude[$0] == nil }, newTheirs = theirs.filter { codex[$0] == nil }
        var starts = [UInt64](repeating: 0, count: newMine.count)
        starts.withUnsafeMutableBufferPointer { b in
            nonisolated(unsafe) let b = b
            DispatchQueue.concurrentPerform(iterations: newMine.count) { b[$0] = position(of: start, in: newMine[$0]) }
        }
        for (p, s) in zip(newMine, starts) { let f = startFolder(p); claude[p] = (Reader(path: p, from: s), f.cwd, f.entry) }
        for p in newTheirs { if let m = CodexSessions.about(p) { codex[p] = (Reader(path: p), m.cwd, m.byUser, m.vscode) } }
        let a = mine.compactMap { claude[$0]?.reader }, b = theirs.compactMap { codex[$0] }.filter(\.byUser).map(\.reader)
        DispatchQueue.concurrentPerform(iterations: a.count + b.count) { $0 < a.count ? a[$0].update() : b[$0 - a.count].update() }

        let aliases = SessionStore.aliases()
        var roots: [String: String] = [:]
        func project(_ cwd: String) -> String {
            let r = roots[cwd] ?? SessionStore.root(cwd); roots[cwd] = r
            return aliases[r] ?? (r as NSString).lastPathComponent
        }
        func name(_ p: String) -> String { ((p as NSString).lastPathComponent as NSString).deletingPathExtension }
        return mine.compactMap { p -> Work? in
            guard let c = claude[p], !c.reader.state.done.isEmpty, !c.entry.hasPrefix("sdk-") else { return nil }
            let l = c.reader.state
            return Work(id: name(p), provider: .claude, project: project(c.cwd), title: l.title, cwd: c.cwd, inVSCode: c.entry == "claude-vscode",
                        done: l.done, running: l.facts.runStart != nil)
        } + theirs.compactMap { p -> Work? in
            guard let c = codex[p], c.byUser, !c.reader.state.done.isEmpty else { return nil }
            return Work(id: String(name(p).suffix(36)), provider: .codex, project: project(c.cwd), title: "", cwd: c.cwd, inVSCode: c.vscode,
                        done: c.reader.state.done, running: c.reader.state.log.busySince != nil)
        } + Antigravity.shared.talks(since: start, now: now).compactMap { t -> Work? in
            guard !t.isAgent, t.log.done.contains(where: { $0.at >= start }) else { return nil }
            return Work(id: t.id, provider: .antigravity, project: t.cwd.isEmpty ? "No folder" : project(t.cwd), title: t.title, cwd: t.cwd, inVSCode: false,
                        done: t.log.done.filter { $0.at >= start }, running: t.log.busySince != nil && now.timeIntervalSince(t.written) < 1800, app: t.app)
        }
    }
}
