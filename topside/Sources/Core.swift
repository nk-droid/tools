import Foundation

enum SessionState: Int, CaseIterable {
    case needsYou, working, finished, idle

    var label: String {
        switch self {
        case .needsYou: return "Needs you"
        case .working: return "Working"
        case .finished: return "Just finished"
        case .idle: return "Idle"
        }
    }
}

enum Eta: Equatable {
    case left(Double, Double)   // seconds, from and to
    case overdue
}

enum Provider: String, CaseIterable {
    case claude = "Claude", codex = "Codex", antigravity = "Antigravity"
    /// Who gives the second opinion.
    var reviewer: Provider { self == .claude ? .codex : .claude }
}

struct Session: Identifiable {
    var id: String
    var provider = Provider.claude
    var pid: Int32
    var project: String
    var title: String
    var detail: String
    var state: SessionState
    var since: Date
    var eta: Eta?
    var usual: Eta?, fromLog = false      // usual: from how long runs took before, when `eta` comes from the log
    var inBackground = false
    var cwd: String
    var inVSCode = false
    var outOfUsage = false     // stopped because a limit was used up
    var usageIsBack = false    // and there is usage again
    var helpers: [BackgroundTask] = []
    var ended = false          // not running, whether or not it needs you
    var interrupted = false    // stopped by hand
    var waiting = false        // Claude Code shows a prompt
    var changed = Date.distantPast   // when Claude Code last changed the state
    var ask: Ask?              // the prompt, when it can be answered from the board
    var asksMore = 0           // prompts after that one
    var asked: Date?           // when what it needs you for came up, if that isn't `since`
    var away: Away?            // taken off Needs you
    var app = ""               // the Antigravity app it is in
    var usesOther = false      // it uses the limits for Claude and GPT models in Antigravity
    /// It stopped, so what it did can be looked at.
    var canReview: Bool { state != .working && ask == nil && !waiting }
    /// A prompt says what is needed already. A log is only read by the tool that wrote it, and Antigravity isn't asked.
    var canCheck: Bool { provider != .antigravity && ask == nil && !waiting }
}

/// "45s", "12m", "3h", "2d"
func shortTime(_ seconds: Double) -> String {
    let s = max(0, Int(seconds))
    if s < 60 { return "\(s)s" }
    if s < 3600 { return "\(s / 60)m" }
    if s < 86400 { return "\(s / 3600)h" }
    return "\(s / 86400)d"
}

/// Given how long the current run has taken, look only at past runs that
/// lasted longer than that. The range covers the middle 70% of them; a single
/// number was wrong by more than a factor of 2 most of the time.
func estimate(elapsed: Double, past: [Double]) -> Eta? {
    guard past.count >= 5 else { return nil }
    let longer = past.filter { $0 > elapsed }.sorted()
    guard longer.count >= 4 else { return .overdue }
    let top = Double(longer.count - 1)
    return .left(longer[Int(0.15 * top)] - elapsed, longer[Int((0.85 * top).rounded(.up))] - elapsed)
}

func rangeText(_ from: Double, _ to: Double) -> String {
    if to < 60 { return "under 1m left" }
    let a = shortTime(from), b = shortTime(to)
    if from < 60 { return "up to \(b) left" }
    if a == b { return "about \(b) left" }
    return a.last == b.last ? "\(a.dropLast()) to \(b) left" : "\(a) to \(b) left"
}

/// Something a session started that runs beside it.
struct BackgroundTask {
    enum Kind: String { case agent, command, monitor }
    var id = ""
    var kind = Kind.command
    var started: Date
    var name: String
    var until: Date?           // when a monitor gives up
    var activity = ""          // what an agent is doing right now
}

/// "Waiting for 3 agents and 1 command"
func waitingText(_ tasks: [BackgroundTask]) -> String {
    let parts = [BackgroundTask.Kind.agent, .command, .monitor].compactMap { k -> String? in
        let n = tasks.filter { $0.kind == k }.count
        return n == 0 ? nil : "\(n) \(k.rawValue)\(n == 1 ? "" : "s")"
    }
    return "Waiting for " + (parts.count < 3 ? parts.joined(separator: " and ") : "\(parts[0]), \(parts[1]) and \(parts[2])")
}

/// Notices when a session is done: it worked for at least a minute, including
/// background work, and has stayed stopped for a few seconds. The wait avoids
/// reporting the short gaps between a finished task and Claude picking it up.
struct DoneWatch {
    private var began: [String: Date] = [:], left: [String: Date] = [:]

    mutating func update(_ list: [Session], now: Date) -> [Session] {
        let open = Set(list.map(\.id))
        began = began.filter { open.contains($0.key) }; left = left.filter { open.contains($0.key) }
        var done: [Session] = []
        for s in list {
            if s.state == .working {
                if began[s.id] == nil { began[s.id] = s.since }
                left[s.id] = nil
            } else if s.ended, let b = began[s.id] {
                let l = left[s.id] ?? now
                left[s.id] = l
                guard s.interrupted || now.timeIntervalSince(l) >= 6 else { continue }
                if !s.interrupted, l.timeIntervalSince(b) >= 60 { done.append(s) }
                began[s.id] = nil; left[s.id] = nil
            }
        }
        return done
    }
}

/// What an agent is doing, from its own log.
struct AgentLog: LineFed {
    var activity = ""
    mutating func feed(_ line: Data, history: Bool) {
        guard !history, line.has("\"tool_use\""), line.has("\"type\":\"assistant\""),
              let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let blocks = (d["message"] as? [String: Any])?["content"] as? [[String: Any]] else { return }
        for b in blocks where b["type"] as? String == "tool_use" {
            activity = Transcript.describe(b["name"] as? String ?? "", b["input"] as? [String: Any] ?? [:])
        }
    }
}

/// Plain text from one line of Markdown.
func plain(_ line: String) -> String {
    var t = line.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"^\s*(#+|[-*>]|\d+\.)\s+"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    return t.trimmingCharacters(in: .whitespaces)
}

/// The closing question of a reply, if it ends with one.
func closingQuestion(_ text: String) -> String? {
    guard let last = text.split(separator: "\n").map({ plain(String($0)) }).last(where: { !$0.isEmpty }),
          last.hasSuffix("?") else { return nil }
    let body = last.dropLast()
    if let cut = body.range(of: #"[.!?:]\s+"#, options: [.regularExpression, .backwards]) {
        return String(last[cut.upperBound...])
    }
    return last
}

func firstLine(_ text: String) -> String {
    text.split(separator: "\n").map { plain(String($0)) }.first { !$0.isEmpty && !$0.hasPrefix("Written for:") } ?? ""
}

/// Something built up from the lines of a growing file. `history` is set for
/// old lines, where only the start and end of runs matter.
protocol LineFed {
    init()
    mutating func feed(_ line: Data, history: Bool)
}

/// What one Claude transcript tells us.
struct Transcript: LineFed {
    var runs: [Double] = []        // seconds per finished run
    var runStart: Date?
    var stoppedAt: Date?           // when a run last came to its end
    var moved: Date?               // when a run last started or ended
    var activity = ""              // what the last tool call was for
    var reply = ""                 // text written since the last tool call
    var openQuestion: (id: String, text: String)?
    var outOfUsage = false
    var interrupted = false
    var background: [String: BackgroundTask] = [:]   // commands, agents and monitors still running
    var agentCalls: [String: BackgroundTask] = [:]   // agents Claude is waiting on directly
    private var ended = Set<String>()
    private var agentNames: [String: String] = [:]
    private var names: [String: String] = [:]        // tool call id to description

    private static let iso: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    static func date(_ s: String) -> Date? { iso.date(from: s) }

    mutating func feed(_ line: Data, history: Bool = false) {
        if line.has("\"type\":\"queue-operation\"") { return endTasks(line) }
        let isStop = line.has("\"stop_hook_summary\"")
        let isUser = !isStop && line.has("\"type\":\"user\"")
        let isError = !isStop && !isUser && line.has("\"isApiErrorMessage\":true")
        let isAssistant = isError || !history && !isStop && !isUser && line.has("\"type\":\"assistant\"")
        guard isStop || isUser || isAssistant else { return }
        if history && isUser && line.has("\"tool_use_id\"")
            && !line.has("\"backgroundTaskId\"") && !line.has("\"async_launched\"")
            && !line.has("\"task_id\"") && !line.has("\"timeoutMs\"")
            && !line.has("\"resumedAgentId\"") { return }
        guard let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              d["isSidechain"] as? Bool != true else { return }
        let time = (d["timestamp"] as? String).flatMap { Self.iso.date(from: $0) }

        if isStop {
            if let s = runStart, let t = time, t > s { runs.append(t.timeIntervalSince(s)) }
            runStart = nil; agentCalls = [:]; stoppedAt = time; moved = time ?? moved
            return
        }
        let content = (d["message"] as? [String: Any])?["content"]
        let blocks = content as? [[String: Any]] ?? []

        if isError, d["isApiErrorMessage"] as? Bool == true {
            // The run ends here without a stop record, and doesn't count as a finished one.
            runStart = nil; reply = ""; agentCalls = [:]; moved = time ?? moved
            outOfUsage = d["error"] as? String == "rate_limit"
            return
        }
        if isAssistant {
            outOfUsage = false
            for b in blocks {
                switch b["type"] as? String {
                case "text": reply = b["text"] as? String ?? ""
                case "tool_use":
                    let name = b["name"] as? String ?? "", input = b["input"] as? [String: Any] ?? [:]
                    reply = ""
                    activity = Self.describe(name, input)
                    if let id = b["id"] as? String {
                        names[id] = activity
                        if name == "Agent" || name == "Task", let t = time {
                            agentCalls[id] = BackgroundTask(id: id, kind: .agent, started: t, name: activity)
                        }
                    }
                    if name == "AskUserQuestion" || name == "ExitPlanMode" {
                        let q = (input["questions"] as? [[String: Any]])?.first?["question"] as? String
                        openQuestion = (b["id"] as? String ?? "", q ?? "A plan is ready for you to approve")
                    }
                default: break
                }
            }
            return
        }

        let results = blocks.filter { $0["type"] as? String == "tool_result" }
        if !results.isEmpty {
            let call = results[0]["tool_use_id"] as? String ?? ""
            if let r = d["toolUseResult"] as? [String: Any] {
                let agent = r["status"] as? String == "async_launched" ? r["agentId"] as? String : nil
                // A monitor that never gives up is watching something like a server, so it isn't waiting for an end.
                let limit = r["persistent"] as? Bool == false ? (r["timeoutMs"] as? NSNumber)?.doubleValue : nil
                let monitor = limit == nil ? nil : r["taskId"] as? String
                if let id = r["backgroundTaskId"] as? String ?? agent ?? monitor, !ended.contains(id), let t = time {
                    background[id] = BackgroundTask(id: id, kind: agent != nil ? .agent : monitor != nil ? .monitor : .command, started: t,
                                                    name: firstLine(r["description"] as? String ?? names[call] ?? ""),
                                                    until: limit.map { t.addingTimeInterval($0 / 1000) })
                }
                if let id = r["task_id"] as? String { end(id) }     // stopped by Claude
                if let id = r["agentId"] as? String { agentNames[id] = firstLine(r["description"] as? String ?? names[call] ?? "") }
                if let id = r["resumedAgentId"] as? String, let t = time {   // sent back to work
                    ended.remove(id)
                    background[id] = BackgroundTask(id: id, kind: .agent, started: t, name: agentNames[id] ?? "")
                }
            }
            for r in results { let id = r["tool_use_id"] as? String ?? ""; names[id] = nil; agentCalls[id] = nil }
            if let q = openQuestion, results.contains(where: { $0["tool_use_id"] as? String == q.id }) { openQuestion = nil }
            return
        }
        let report = (d["origin"] as? [String: Any])?["kind"] as? String == "peer"   // an agent reports back, which starts a run
        guard d["isMeta"] as? Bool != true || report, d["isCompactSummary"] as? Bool != true else { return }
        let text = content as? String ?? blocks.compactMap { $0["text"] as? String }.joined()
        openQuestion = nil; outOfUsage = false; moved = time ?? moved
        if text.hasPrefix("[Request interrupted") { runStart = nil; interrupted = true; agentCalls = [:]; return }
        interrupted = false
        if runStart == nil { runStart = time; activity = ""; reply = "" }
    }

    private mutating func end(_ id: String) { ended.insert(id); background[id] = nil }

    /// Every ending is queued as a message for Claude: a notification with a status, or an agent's final report.
    /// Later copies of the message are ignored, because the agent may be back at work by then.
    private mutating func endTasks(_ line: Data) {
        guard line.has("\"operation\":\"enqueue\""), line.has("<status>") || line.has("[Subagent hand-back]"),
              let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any], let text = d["content"] as? String else { return }
        let from = "<agent-message from=\""
        if text.hasPrefix(from), text.contains("[Subagent hand-back]") { end(String(text.dropFirst(from.count).prefix { $0 != "\"" })) }
        for block in text.components(separatedBy: "<task-notification>").dropFirst() {
            let body = block.components(separatedBy: "</task-notification>")[0]
            guard body.contains("<status>"), let a = body.range(of: "<task-id>"),
                  let b = body.range(of: "</task-id>"), a.upperBound <= b.lowerBound else { continue }
            let id = String(body[a.upperBound..<b.lowerBound])
            let summary = body.components(separatedBy: "<summary>").last?.components(separatedBy: "</summary>")[0] ?? ""
            guard summary.hasPrefix("Agent"), summary.hasSuffix("is waiting on its own background work") else { end(id); continue }
            // Not over yet: the agent goes on when its own commands end.
            if background[id] == nil, let t = (d["timestamp"] as? String).flatMap({ Self.iso.date(from: $0) }) {
                ended.remove(id)
                background[id] = BackgroundTask(id: id, kind: .agent, started: t, name: agentNames[id] ?? "")
            }
        }
    }

    static func describe(_ tool: String, _ input: [String: Any]) -> String {
        if let d = input["description"] as? String, !d.isEmpty { return firstLine(d) }
        let file = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "a file"
        switch tool {
        case "Read": return "Reading \(file)"
        case "Edit", "Write", "NotebookEdit": return "Editing \(file)"
        case "WebSearch", "WebFetch": return "Searching the web"
        case "AskUserQuestion", "ExitPlanMode": return waitingForAnswer
        default: return tool.hasPrefix("mcp__") ? "Using a connected tool" : "Using \(tool)"
        }
    }
}

extension Data {
    func has(_ needle: StaticString) -> Bool {
        withUnsafeBytes { h in
            guard let base = h.baseAddress else { return false }
            return memmem(base, h.count, needle.utf8Start, needle.utf8CodeUnitCount) != nil
        }
    }
}

struct Alerts { var attention: Date?; var error: Date? }

/// Background work that is still going. Work from before this process started
/// died with the old one, and a command older than 3 hours is probably a server.
func helpers(_ t: Transcript?, since: Date, now: Date) -> [BackgroundTask] {
    ((t?.background.values.map { $0 } ?? []) + (t?.agentCalls.values.map { $0 } ?? []))
        .filter { $0.started >= since && ($0.until ?? .distantFuture) > now
            && now.timeIntervalSince($0.started) < ($0.kind == .command ? 10800 : 43200) }
        .sorted { $0.started < $1.started }
}

/// Turns the raw facts about a session into the state shown on the board.
let waitingForAnswer = "Waiting for your answer"
func classify(status: String, since: Date, now: Date, transcript t: Transcript?, lastWrite: Date?,
              alerts: Alerts, pool: [Double],
              background: [BackgroundTask] = [], stopped: String? = nil, waitingFor: String? = nil) -> (SessionState, String, Eta?) {
    let age = now.timeIntervalSince(since), recent = age < 86400
    if status == "busy" || status == "waiting" {
        if let q = t?.openQuestion { return (.needsYou, plain(q.text), nil) }
        if status == "waiting" { return (.needsYou, waitingFor == "permission prompt" ? "Asked for permission" : "Waiting for you", nil) }
        if let a = alerts.attention, a >= since, a >= (lastWrite ?? .distantPast).addingTimeInterval(-3) {
            return (.needsYou, "Asked for permission", nil)
        }
        let own = t?.runs ?? []      // a handful of runs says too little, so borrow the other sessions'
        let doing = t?.activity ?? ""       // the answer can be in before Claude writes anything new
        return (.working, doing == waitingForAnswer ? "" : doing, estimate(elapsed: age, past: own.count >= 12 ? own : pool))
    }
    if let stopped { return (recent ? .needsYou : .idle, stopped, nil) }
    if recent, let e = alerts.error, e >= since.addingTimeInterval(-5) { return (.needsYou, "Stopped with an error", nil) }
    if let q = closingQuestion(t?.reply ?? "") { return (recent ? .needsYou : .idle, q, nil) }
    if !background.isEmpty {
        return (.working, waitingText(background), nil)
    }
    return (age < 3600 ? .finished : .idle, firstLine(t?.reply ?? ""), nil)
}

/// The pages of the board.
enum Tab: String, CaseIterable {
    case sessions = "Sessions", today = "Summary", mac = "System", subscriptions = "Subscriptions"
}
