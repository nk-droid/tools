import Foundation

/// Why a run didn't get to its end.
enum Trouble: String, Equatable { case limit, login, model, temporary, noSession, other }

/// What the output of one run says, fed line by line.
struct RunLog {
    let provider: Provider
    var session: String?
    var activity = ""                 // what it is doing right now
    var said = ""                     // the last thing it wrote
    var ended = false                 // it said itself that it was over
    var failure: String?              // the error it ended with
    var kind: Trouble?                // what sort of error, if it says so itself
    var refused: [Action] = []
    var limits: Limits?
    var limitReached = false          // it was turned away because of a usage limit
    var limitResets: Date?
    private var calls: [String: Action] = [:]
    private var refusedCalls = Set<String>()

    init(_ p: Provider) { provider = p }

    mutating func feed(_ line: Data, now: Date = Date()) {
        guard let d = object(line), let type = d["type"] as? String else { return }     // a broken line says nothing
        if provider == .claude { claude(type, d, now) } else { codex(type, d) }
    }

    // MARK: Claude

    private mutating func claude(_ type: String, _ d: [String: Any], _ now: Date) {
        let mine = d["parent_tool_use_id"] == nil || d["parent_tool_use_id"] is NSNull     // not from one of its agents
        switch type {
        case "system":
            switch d["subtype"] as? String {
            case "init": session = d["session_id"] as? String ?? session; ended = false; failure = nil
            case "permission_denied":
                guard let id = d["tool_use_id"] as? String else { return }
                let own = ["rule", "hook"].contains(d["decision_reason_type"] as? String ?? "")
                refuse(id, calls[id] ?? Action(tool: d["tool_name"] as? String ?? "", input: [:]), own: own)
            default: break
            }
        case "assistant":
            guard let m = d["message"] as? [String: Any] else { return }
            let blocks = m["content"] as? [[String: Any]] ?? []
            for b in blocks where b["type"] as? String == "tool_use" {
                let name = b["name"] as? String ?? "", input = b["input"] as? [String: Any] ?? [:]
                if let id = b["id"] as? String { calls[id] = Action(tool: name, input: input) }
                if mine { activity = Self.describe(name, input) }
            }
            guard mine else { return }
            ended = false
            let text = blocks.filter { $0["type"] as? String == "text" }.compactMap { $0["text"] as? String }.joined(separator: "\n")
            if !text.isEmpty { said = text; if !blocks.contains(where: { $0["type"] as? String == "tool_use" }) { activity = firstLine(text) } }
            if let e = d["error"] as? String { kind = Self.kind(e); failure = text } else { kind = nil; failure = nil }
        case "user":
            // Finished calls aren't needed any more, except the refused ones.
            for b in (d["message"] as? [String: Any])?["content"] as? [[String: Any]] ?? [] {
                if let id = b["tool_use_id"] as? String, b["is_error"] as? Bool != true { calls[id] = nil }
            }
        case "rate_limit_event":
            guard let i = d["rate_limit_info"] as? [String: Any] else { return }
            if let l = parseLimitEvent(i, asOf: now) { limits = l }
            limitReached = i["status"] as? String == "rejected"
            limitResets = limitReached ? (i["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) } : nil
        case "tool_progress":
            if d["tool_name"] as? String == "Stop" { activity = "Finished, waiting for one of your Stop hooks" }
        case "result":
            ended = true
            session = d["session_id"] as? String ?? session
            for r in d["permission_denials"] as? [[String: Any]] ?? [] {
                let id = r["tool_use_id"] as? String ?? UUID().uuidString
                refuse(id, Action(tool: r["tool_name"] as? String ?? "", input: r["tool_input"] as? [String: Any] ?? [:]), own: false)
            }
            let text = d["result"] as? String ?? ""
            if d["is_error"] as? Bool == true || (d["subtype"] as? String ?? "success") != "success" {
                let errors = (d["errors"] as? [String] ?? []).joined(separator: "\n")
                failure = [text, errors, failure ?? "", d["subtype"] as? String ?? ""].first { !$0.isEmpty }
                let status = (d["api_error_status"] as? NSNumber)?.intValue
                if kind == nil || kind == .other { kind = Self.kind(status: status) ?? kind }
            } else { failure = nil; kind = nil; if !text.isEmpty { said = text } }
        default: break
        }
    }

    private mutating func refuse(_ id: String, _ a: Action, own: Bool) {
        guard refusedCalls.insert(id).inserted else { return }
        var a = a
        if own { a.by = .ownRule }
        if !refused.contains(where: { $0.isSame(as: a) }) { refused.append(a) }
    }

    /// Claude's names for what went wrong.
    private static func kind(_ e: String) -> Trouble {
        switch e {
        case "authentication_failed", "oauth_org_not_allowed": return .login
        case "model_not_found": return .model
        case "server_error", "overloaded": return .temporary
        default: return .other                      // rate_limit can be a used up plan or a short pause, so the text decides
        }
    }
    private static func kind(status: Int?) -> Trouble? {
        switch status {
        case 401?, 403?: return .login
        case 404?: return .model
        case 408?, 409?: return .temporary
        case let s? where s >= 500: return .temporary
        default: return nil
        }
    }

    static func describe(_ tool: String, _ input: [String: Any]) -> String {
        if let d = input["description"] as? String, !d.isEmpty { return shortTitle(firstLine(d)) }
        let file = (input["file_path"] as? String).map { ($0 as NSString).lastPathComponent } ?? "a file"
        switch tool {
        case "Bash": return "Running " + shortTitle(input["command"] as? String ?? "a command")
        case "Read": return "Reading \(file)"
        case "Edit", "Write", "NotebookEdit": return "Editing \(file)"
        case "Grep", "Glob": return "Searching the files"
        case "WebSearch", "WebFetch": return "Searching the web"
        default: return tool.hasPrefix("mcp__") ? "Using a connected tool" : "Using \(tool)"
        }
    }

    // MARK: Codex

    private mutating func codex(_ type: String, _ d: [String: Any]) {
        switch type {
        case "thread.started": session = d["thread_id"] as? String ?? session
        case "turn.started": ended = false; failure = nil; kind = nil
        case "turn.completed": ended = true; failure = nil; kind = nil
        case "turn.failed":
            ended = true
            if let m = (d["error"] as? [String: Any])?["message"] as? String { setFailure(m) } else if failure == nil { failure = "" }
        case "error":                                                    // may be followed by another try
            if let m = d["message"] as? String { setFailure(m); if m.hasPrefix("Reconnecting") { activity = "Waiting for the network" } }
        case "item.started", "item.updated", "item.completed":
            guard let i = d["item"] as? [String: Any] else { return }
            switch i["type"] as? String {
            case "agent_message":
                guard let t = i["text"] as? String, !t.isEmpty else { return }
                said = t; activity = firstLine(t)
            case "command_execution":
                let c = Self.command(i["command"] as? String ?? "")
                if i["status"] as? String == "declined" { refuse(i["id"] as? String ?? c, Action(command: c), own: false) } else if type == "item.started" { activity = "Running " + shortTitle(c) }
            case "file_change":
                let paths = (i["changes"] as? [[String: Any]] ?? []).compactMap { $0["path"] as? String }
                if i["status"] as? String == "declined" { refuse(i["id"] as? String ?? "", Action(command: "Change " + paths.joined(separator: ", ")), own: false) }
                activity = paths.count == 1 ? "Editing \((paths[0] as NSString).lastPathComponent)" : "Editing \(plural(max(1, paths.count), "file"))"
            case "web_search": activity = "Searching the web"
            case "mcp_tool_call": activity = "Using a connected tool"
            default: break
            }
        default: break
        }
    }

    /// Errors from the server come as JSON inside the message.
    private mutating func setFailure(_ message: String) {
        failure = message
        guard let d = object(Data(message.utf8)), let e = d["error"] as? [String: Any] else { return }
        failure = e["message"] as? String ?? message
        kind = (e["code"] as? String)?.contains("model") == true ? .model : Self.kind(status: (d["status"] as? NSNumber)?.intValue)
    }

    /// The command inside `/bin/zsh -lc "…"`.
    static func command(_ c: String) -> String {
        guard let r = c.range(of: #"^\S*sh -l?c "#, options: .regularExpression) else { return c }
        let body = c[r.upperBound...]
        guard body.count >= 2, let q = body.first, q == "\"" || q == "'", body.last == q else { return String(body) }
        return String(body.dropFirst().dropLast()).replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
    }
}

/// What sort of error a message is about, when nothing else says so.
func trouble(in text: String) -> Trouble {
    let t = text.lowercased()
    func has(_ words: String...) -> Bool { words.contains { t.contains($0) } }
    if has("no conversation found", "session not found", "no rollout found", "thread not found", "conversation not found") { return .noSession }
    if has("rate limit"), !has("usage limit", "hit your") { return .temporary }
    if t.range(of: #"(hit|reached|exceeded) your .{0,40}limit|usage limit|limit reached|out of (usage|credits)"#, options: .regularExpression) != nil { return .limit }
    if has("/login", "not logged in", "invalid api key", "token has expired", "codex login", "log in again", "sign in again", "authenticat", "unauthorized", "refresh token") { return .login }
    if has("model is not supported", "issue with the selected model", "model_not_found", "requires a newer version of codex")
        || t.range(of: #"model .{0,60}(not supported|not found|does not exist|not exist|no access)"#, options: .regularExpression) != nil { return .model }
    if has("overloaded", "unable to connect", "connection", "network", "timed out", "timeout", "econnreset", "enotfound", "etimedout", "econnrefused", "fetch failed", "stream disconnected",
           "too many requests", "internal server error", "bad gateway", "service unavailable", "high demand", "temporarily")
        || t.range(of: #"\b(429|5[0-9][0-9])\b"#, options: .regularExpression) != nil { return .temporary }
    return .other
}

/// How a run came out.
enum Outcome: Equatable {
    case done, refused, stopped(Job.Problem), interrupted
    case trouble(Trouble, String)
}

/// `exit` is nil if Lineup wasn't there to see it, or if a signal ended the program.
func outcome(_ log: RunLog, stopping: Job.Problem?, exit: Int32?, errors: String) -> Outcome {
    if log.ended, log.failure == nil { return log.refused.isEmpty ? .done : .refused }
    if let stopping { return .stopped(stopping) }
    if log.ended || log.failure != nil && exit != nil {
        let text = log.failure ?? ""
        if log.limitReached { return .trouble(.limit, text) }
        let byText = trouble(in: text)
        if byText == .limit || byText == .noSession { return .trouble(byText, text) }
        if let k = log.kind, k != .other { return .trouble(k, text) }
        return .trouble(byText, text)
    }
    let e = errors.trimmingCharacters(in: .whitespacesAndNewlines)
    if let exit, exit != 0 || !e.isEmpty { return .trouble(trouble(in: e), e.isEmpty ? "It ended with code \(exit) and gave no reason." : e) }
    if trouble(in: e) == .noSession { return .trouble(.noSession, e) }
    return .interrupted
}

/// Follows a file that another program is still writing.
final class Follower {
    let path: String
    private(set) var log: RunLog
    private var offset: UInt64 = 0, rest = Data(), dropping = false
    static let longest = 32 << 20              // a longer line than this is thrown away

    init(path: String, provider: Provider) { self.path = path; log = RunLog(provider) }

    /// `last`: nothing more will come, so a line without an end counts too.
    func read(last: Bool = false) {
        guard let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: offset)
        while autoreleasepool(invoking: { take(h) }) {}
        if last, !rest.isEmpty { log.feed(rest); rest = Data() }
    }

    private func take(_ h: FileHandle) -> Bool {
        guard let chunk = try? h.read(upToCount: 4 << 20), !chunk.isEmpty else { return false }
        offset += UInt64(chunk.count)
        var from = chunk.startIndex
        while let nl = chunk[from...].firstIndex(of: 10) {
            if dropping { dropping = false } else { rest.append(chunk[from..<nl]); if !rest.isEmpty { log.feed(rest) } }
            rest = Data(); from = nl + 1
        }
        if !dropping { rest.append(chunk[from...]) }
        if rest.count > Self.longest { rest = Data(); dropping = true }
        return true
    }
}
