import Foundation

/// One request to a model: when, and what it cost.
struct Cost { var id: Int, at: Double, amount: Double }

/// How much of a limit a project used.
struct ProjectUse: Identifiable {
    var provider: Provider, name: String, share: Double                  // percent of the whole limit
    var sessions: [(title: String, share: Double)]                       // the biggest first
    var id: String { "w:\(provider.rawValue):\(name)" }
}
struct SessionUse { var id: String, provider: Provider, project: String, title: String, costs: [Cost] }

/// Splits the used part of a limit between projects. Requests that were copied into a second file count once.
func splitUse(_ list: [SessionUse], provider: Provider, since: Date, used: Double) -> [ProjectUse] {
    var seen = Set<Int>(), sessions: [String: (project: String, title: String, sum: Double)] = [:]
    let from = since.timeIntervalSince1970
    for s in list where s.provider == provider {
        let sum = s.costs.reduce(0) { $1.at >= from && seen.insert($1.id).inserted ? $0 + $1.amount : $0 }
        guard sum > 0 else { continue }
        let old = sessions[s.id]
        sessions[s.id] = (s.project, s.title.isEmpty ? old?.title ?? "" : s.title, sum + (old?.sum ?? 0))
    }
    let total = sessions.values.reduce(0) { $0 + $1.sum }
    guard total > 0 else { return [] }
    return Dictionary(grouping: sessions.values, by: \.project).map { name, s in
        ProjectUse(provider: provider, name: name, share: s.reduce(0) { $0 + $1.sum } / total * used,
                   sessions: s.sorted { $0.sum > $1.sum }.map { (title: $0.title.isEmpty ? "Untitled session" : $0.title, share: $0.sum / total * used) })
    }.sorted { ($0.share, $1.name) > ($1.share, $0.name) }
}

func percent(_ p: Double) -> String { p > 0 && p < 1 ? "under 1%" : "\(Int(p.rounded()))%" }

/// "2026-12-29T15:14:52.169Z" to seconds. Session files have tens of thousands of these.
func seconds(_ s: String) -> Double {
    let n = s.utf8.map { Int($0) - 48 }
    guard n.count >= 19 else { return 0 }
    func num(_ a: Int, _ c: Int) -> Int { n[a..<a + c].reduce(0) { $0 * 10 + $1 } }
    var t = tm(); t.tm_year = Int32(num(0, 4) - 1900); t.tm_mon = Int32(num(5, 2) - 1); t.tm_mday = Int32(num(8, 2))
    t.tm_hour = Int32(num(11, 2)); t.tm_min = Int32(num(14, 2)); t.tm_sec = Int32(num(17, 2))
    return Double(timegm(&t))
}

/// Tokens in dollars at list prices, because reading saved context is far cheaper than writing. The plans don't say how
/// they count, so this is only good for comparing sessions.
func claudeCost(_ model: String, _ u: [String: Any]) -> Double {
    func n(_ d: [String: Any]?, _ k: String) -> Double { (d?[k] as? NSNumber)?.doubleValue ?? 0 }
    // Input, output and reading saved context, per million tokens.
    let p: (Double, Double, Double) = model.contains("fable") ? (8, 40, 0.2) : model.contains("sonnet") ? (2, 10, 0.1) : model.contains("haiku") ? (0.1, 0.5, 0.01) : (4, 20, 0.2)
    let hour = n(u["cache_creation"] as? [String: Any], "ephemeral_1h_input_tokens"), write = n(u, "cache_creation_input_tokens")
    return (n(u, "input_tokens") * p.0 + n(u, "output_tokens") * p.1 + n(u, "cache_read_input_tokens") * p.2 + hour * p.0 * 2 + max(0, write - hour) * p.0 * 1.25) / 1e6
}

struct ClaudeUse: LineFed {
    var costs: [Cost] = [], title = ""
    private var last = 0
    mutating func feed(_ line: Data, history: Bool) {
        if line.has("\"type\":\"ai-title\""), let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any] { title = d["aiTitle"] as? String ?? title; return }
        // Every part of an answer is a line of its own, with the same numbers.
        guard line.has("\"type\":\"assistant\""), line.has("\"usage\":{"), let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              d["type"] as? String == "assistant", let m = d["message"] as? [String: Any], let u = m["usage"] as? [String: Any], let id = m["id"] as? String else { return }
        let h = id.hashValue
        guard h != last else { return }
        last = h
        let c = claudeCost(m["model"] as? String ?? "", u)
        if c > 0 { costs.append(Cost(id: h, at: seconds(d["timestamp"] as? String ?? ""), amount: c)) }
    }
}

struct CodexUse: LineFed {
    var costs: [Cost] = []
    private var total = -1.0
    mutating func feed(_ line: Data, history: Bool) {
        guard line.has("\"type\":\"token_count\""), let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let info = (d["payload"] as? [String: Any])?["info"] as? [String: Any], let u = info["last_token_usage"] as? [String: Any] else { return }
        func n(_ d: [String: Any]?, _ k: String) -> Double { (d?[k] as? NSNumber)?.doubleValue ?? 0 }
        let sum = n(info["total_token_usage"] as? [String: Any], "total_tokens")
        guard sum != total else { return }      // only the limits were updated
        total = sum
        let time = d["timestamp"] as? String ?? "", cached = n(u, "cached_input_tokens")
        costs.append(Cost(id: "\(time)\(sum)".hashValue, at: seconds(time), amount: (n(u, "input_tokens") - cached + cached * 0.1 + n(u, "output_tokens") * 6) / 1e6))
    }
}

/// Adds up what every session on this Mac used in the last week, agents included.
final class UsageReader {
    private var claude: [String: Reader<ClaudeUse>] = [:], codex: [String: Reader<CodexUse>] = [:]
    private var projects: [String: String] = [:], parents: [String: String] = [:]
    private var from = Date.distantPast

    func load(now: Date = Date()) -> [SessionUse] {
        let week = now.addingTimeInterval(-7 * 86400 - 3600)
        if week.timeIntervalSince(from) > 86400 { claude = [:]; codex = [:]; from = week }     // drop what got too old
        func files(_ dir: String) -> [String] {
            guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: dir), includingPropertiesForKeys: [.contentModificationDateKey]) else { return [] }
            return e.compactMap { u -> String? in
                guard let u = u as? URL, u.pathExtension == "jsonl", let d = try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate, d >= from else { return nil }
                return u.path
            }.sorted()
        }
        let dir = home + "/.claude/projects/", mine = files(dir), theirs = files(CodexSessions.dir + "/sessions")
        func open<S>(_ paths: [String], _ have: inout [String: Reader<S>]) -> [Reader<S>] {
            let new = paths.filter { have[$0] == nil }
            var at = [UInt64](repeating: 0, count: new.count)
            at.withUnsafeMutableBufferPointer { b in
                nonisolated(unsafe) let b = b
                DispatchQueue.concurrentPerform(iterations: new.count) { b[$0] = position(of: from, in: new[$0]) }
            }
            for (p, a) in zip(new, at) { have[p] = Reader(path: p, from: a) }
            return paths.compactMap { have[$0] }
        }
        let a = open(mine, &claude), b = open(theirs, &codex)
        DispatchQueue.concurrentPerform(iterations: a.count + b.count) { $0 < a.count ? a[$0].update() : b[$0 - a.count].update() }

        let aliases = SessionStore.aliases()
        func project(_ key: String, _ cwd: () -> String) -> String {
            if let p = projects[key] { return p }
            let c = cwd(), r = SessionStore.root(c), p = c.isEmpty ? "Unknown" : aliases[r] ?? (r as NSString).lastPathComponent
            projects[key] = p
            return p
        }
        let names = CodexSessions.allNames(), talks = Antigravity.shared.talks(since: week, now: now)
        return zip(mine, a).map { path, r -> SessionUse in
            // Agents have files of their own, in a folder named after the session.
            let parts = path.dropFirst(dir.count).split(separator: "/", maxSplits: 2).map(String.init), main = parts.count < 3
            let id = parts.count > 1 ? (parts[1] as NSString).deletingPathExtension : path, whole = "\(dir)\(parts[0])/\(id).jsonl"
            return SessionUse(id: id, provider: .claude, project: project(id) { let c = startFolder(whole).cwd; return c.isEmpty ? startFolder(path).cwd : c },
                              title: main ? r.state.title : claude[whole]?.state.title ?? "", costs: r.state.costs)
        } + zip(theirs, b).map { path, r -> SessionUse in
            // Agents and automatic reviews count towards the session they belong to.
            let own = String(((path as NSString).lastPathComponent as NSString).deletingPathExtension.suffix(36))
            if projects[own] == nil {
                let a = CodexSessions.about(path)
                _ = project(own) { a?.cwd ?? "" }; parents[own] = a?.parent
            }
            let id = parents[own] ?? own
            return SessionUse(id: id, provider: .codex, project: projects[own]!, title: names[id] ?? "", costs: r.state.costs)
        } + talks.map { t -> SessionUse in
            SessionUse(id: t.root, provider: .antigravity, project: t.cwd.isEmpty ? "No folder" : project(t.root) { t.cwd }, title: t.isAgent ? talks.first { $0.id == t.root }?.title ?? "" : t.title, costs: t.log.costs)
        }
    }
}
