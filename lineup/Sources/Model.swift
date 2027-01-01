import Foundation

enum Provider: String, Codable, CaseIterable {
    case claude, codex
    var name: String { self == .claude ? "Claude" : "Codex" }
}

/// How much a task may do without asking. There is nothing stronger than these two.
enum Permission: String, Codable, CaseIterable {
    case careful, auto
    var name: String { self == .careful ? "Careful" : "Auto" }

    func meaning(_ p: Provider) -> String {
        switch (self, p) {
        case (.careful, .claude): return "Edits files here. Runs only commands your Claude settings already allow."
        case (.careful, .codex): return "Edits files and runs commands here, without network access."
        case (.auto, .claude): return "Claude checks each command itself, runs the safe ones and refuses the rest."
        case (.auto, .codex): return "Codex checks each step outside this folder and allows the safe ones."
        }
    }
}

/// Something a program wanted to do and was refused.
struct Action: Codable, Equatable {
    enum Refusal: String, Codable { case prompt, ownRule, codex }
    var tool: String
    var input: String            // the whole input, as JSON with sorted keys
    var by = Refusal.prompt

    init(tool: String, input: [String: Any], by: Refusal = .prompt) { self.tool = tool; self.input = Self.json(input); self.by = by }
    init(command: String) { self.init(tool: "Bash", input: ["command": command], by: .codex) }

    static func json(_ o: [String: Any]) -> String {
        (try? JSONSerialization.data(withJSONObject: o, options: [.sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }
    private var fields: [String: Any] { (try? JSONSerialization.jsonObject(with: Data(input.utf8))) as? [String: Any] ?? [:] }

    /// Fields that only describe an action and don't change what it does.
    private static let describing: [String: Set<String>] = ["Bash": ["description", "timeout"], "WebFetch": ["prompt"], "Read": ["offset", "limit", "pages"]]
    private var exact: String { Self.json(fields.filter { !(Self.describing[tool] ?? []).contains($0.key) }) }

    /// The same action, down to the last character.
    func isSame(as other: Action) -> Bool { tool == other.tool && exact == other.exact }

    /// Exactly what would be allowed.
    var text: String {
        let rest = fields.filter { !(Self.describing[tool] ?? []).contains($0.key) }
        if rest.count == 1, let t = (rest["command"] ?? rest["url"] ?? rest["query"] ?? rest["file_path"]) as? String { return t }
        if let t = fields["file_path"] as? String, isEdit { return t }
        return exact
    }
    /// The same for reading: the command as it is written, and what else belongs to it.
    var shown: (text: String, also: String?) {
        guard tool == "Bash", let command = fields["command"] as? String else { return (text, nil) }
        let rest = fields.filter { $0.key != "command" && !Self.describing["Bash"]!.contains($0.key) }
        let also = rest.keys.sorted().map { k in k == "run_in_background" && rest[k] as? Bool == true ? "Runs in the background" : "\(k): \(Self.json(["": rest[k]!]).dropFirst(4).dropLast())" }
        return (command, also.isEmpty ? nil : also.joined(separator: ", "))
    }
    /// "Run a command", "Open a web page"
    var what: String {
        switch tool {
        case "Bash": return "Run a command"
        case "WebFetch": return "Open a web page"
        case "WebSearch": return "Search the web"
        case "Read": return "Read a file"
        case "Write", "Edit", "MultiEdit", "NotebookEdit": return "Change a file"
        default: return tool.hasPrefix("mcp__") ? "Use " + tool.dropFirst(5).replacingOccurrences(of: "__", with: ", ") : "Use \(tool)"
        }
    }
    private var isEdit: Bool { ["Write", "Edit", "MultiEdit", "NotebookEdit"].contains(tool) }

    /// Why this can't be allowed from here, or nil if it can. A yes covers only what is shown, so all of it has to be shown.
    var cannotAllow: String? {
        if by == .codex { return "Codex has no way to allow a single command. Open the session to go on." }
        if by == .ownRule { return "Your own settings block this, so it stays refused." }
        if isEdit { return "A file change can't be allowed from here. Open the session to look at it." }
        if tool.isEmpty || tool.range(of: #"^[A-Za-z0-9_-]+$"#, options: .regularExpression) == nil || fields.isEmpty { return "This can't be allowed from here. Open the session." }
        if text.count > 3000 { return "Too long to check here. Open the session." }
        if hasHiddenCharacters(text) || hasHiddenCharacters(shown.text) { return "It has hidden characters, so it can't be allowed from here." }
        return nil
    }
}

func hasHiddenCharacters(_ s: String) -> Bool {
    s.unicodeScalars.contains { c in
        if c == "\n" || c == "\t" { return false }
        switch c.properties.generalCategory {
        case .control, .format, .lineSeparator, .paragraphSeparator, .privateUse, .surrogate, .unassigned: return true
        case .spaceSeparator: return c != " "
        default: return false
        }
    }
}

/// One task on the list. ("Task" already means something else in Swift.)
struct Job: Codable, Identifiable, Equatable {
    enum State: String, Codable { case waiting, running, needsYou, done }
    enum Problem: String, Codable { case folder, refused, interrupted, stopped, timeLimit, login, model, failed }

    var id: String
    var title: String
    var text: String
    var folder: String
    var provider = Provider.claude
    var permission = Permission.careful
    var added = Date()
    var order = 0.0

    var state = State.waiting
    var problem: Problem?
    var note = ""                    // what went wrong, in plain words
    var skipped = false              // the owner let the later tasks go on

    var session: String?             // the program's own id for the session
    var began = false                // that session exists, so it can go on
    var next: String?                // what to say when it goes on
    var program: String?             // the claude or codex that ran it
    var notBefore: Date?
    var limited = false              // waits for a usage limit
    var retries = 0, limitTries = 0

    var runs = 0
    var startedAt: Date?             // the current or last run
    var startUptime = 0.0            // the same, on a clock that stops while the Mac sleeps
    var stopping: Problem?           // it was told to stop, and why
    var worked = 0.0                 // seconds, all runs that ended
    var allowance = 0.0              // `worked` when the time limit last started over
    var finished: Date?

    var result = ""
    var refused: [Action] = []
    var allowed: [Action] = []
    var files: [String] = []         // changed files
    var fileCount: Int?              // nil if the folder isn't a git repo
    var commits: Int?
    var attached = false
    var tonight = false              // chosen for the night in Topside: it starts although the list is paused, its folder is fine, and it never pushes
    var held = false                 // Pause was pressed after that

    init(id: String, title: String, text: String, folder: String) { self.id = id; self.title = title; self.text = text; self.folder = folder }

    /// Reads what is there and keeps the defaults for the rest, so a new version can read old files.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ or: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? or }
        id = try c.decode(String.self, forKey: .id); text = try c.decode(String.self, forKey: .text); folder = try c.decode(String.self, forKey: .folder)
        state = try c.decode(State.self, forKey: .state); provider = try c.decode(Provider.self, forKey: .provider)
        title = get(.title, ""); permission = get(.permission, .careful); added = get(.added, Date()); order = get(.order, 0)
        problem = get(.problem, nil); note = get(.note, ""); skipped = get(.skipped, false)
        session = get(.session, nil); began = get(.began, false); next = get(.next, nil); program = get(.program, nil)
        notBefore = get(.notBefore, nil); limited = get(.limited, false); retries = get(.retries, 0); limitTries = get(.limitTries, 0)
        runs = get(.runs, 0); startedAt = get(.startedAt, nil); startUptime = get(.startUptime, 0); stopping = get(.stopping, nil)
        worked = get(.worked, 0); allowance = get(.allowance, 0); finished = get(.finished, nil)
        result = get(.result, ""); refused = get(.refused, []); allowed = get(.allowed, []); files = get(.files, [])
        fileCount = get(.fileCount, nil); commits = get(.commits, nil); attached = get(.attached, false)
        tonight = get(.tonight, false); held = get(.held, false)
    }

    var project: String { (folder as NSString).lastPathComponent }
    /// Whether it may start at all. `started`: the list isn't paused.
    func mayRun(_ started: Bool) -> Bool { started || tonight && !held }
    /// It has done part of its work, so nothing else should touch its folder in between.
    var isHalfDone: Bool { state == .waiting && began }
}

struct Settings: Codable, Equatable {
    var started = false                      // paused until Start is pressed
    var allowed: [String] = []               // folders tasks may run in
    var keepFiveHour = 10, keepWeekly = 5    // percent of the limits left for the owner
    var maxMinutes = 120
    var folder: String?                      // the last choices in the add box
    var provider = Provider.claude
    var permission = Permission.careful

    init() {}
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func get<T: Decodable>(_ k: CodingKeys, _ or: T) -> T { (try? c.decodeIfPresent(T.self, forKey: k)) ?? or }
        started = get(.started, false); allowed = get(.allowed, [])
        keepFiveHour = min(90, max(0, get(.keepFiveHour, 10))); keepWeekly = min(90, max(0, get(.keepWeekly, 5)))
        maxMinutes = min(24 * 60, max(5, get(.maxMinutes, 120)))
        folder = get(.folder, nil); provider = get(.provider, .claude); permission = get(.permission, .careful)
    }
}

// MARK: Words

/// Plain text from one line of Markdown.
func plain(_ line: String) -> String {
    var t = line.replacingOccurrences(of: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1", options: .regularExpression)
    t = t.replacingOccurrences(of: #"^\s*(#+|[-*>]|\d+\.)\s+"#, with: "", options: .regularExpression)
    t = t.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
    return t.trimmingCharacters(in: .whitespaces)
}
func firstLine(_ text: String) -> String {
    text.split(whereSeparator: \.isNewline).lazy.map { plain(String($0)) }.first { !$0.isEmpty && !$0.hasPrefix("Written for:") } ?? ""
}
/// One line without control characters, cut to a length that fits a row.
func shortTitle(_ s: String, max: Int = 100) -> String {
    let t = String(s.map { $0.isNewline || $0 == "\t" ? " " : $0 }.filter { !hasHiddenCharacters(String($0)) }).trimmingCharacters(in: .whitespaces)
    return t.count <= max ? t : t.prefix(max - 1).trimmingCharacters(in: .whitespaces) + "…"
}
/// "45s", "12m", "1h 5m", "2d 3h"
func shortTime(_ seconds: Double) -> String {
    let s = max(0, Int(seconds)), m = s / 60
    if s < 60 { return "\(s)s" }
    if m < 60 { return "\(m)m" }
    if m < 1440 { return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }
    return m % 1440 < 60 ? "\(m / 1440)d" : "\(m / 1440)d \(m % 1440 / 60)h"
}
/// "4:30 PM", "tomorrow at 5:00 AM", "Thursday at 5:00 AM"
func clock(_ d: Date, now: Date = Date()) -> String {
    let time = d.formatted(date: .omitted, time: .shortened), cal = Calendar.current
    if cal.isDate(d, inSameDayAs: now) { return time }
    if let t = cal.date(byAdding: .day, value: 1, to: now), cal.isDate(d, inSameDayAs: t) { return "tomorrow at \(time)" }
    if d.timeIntervalSince(now) < 6 * 86400, d > now { return "\(d.formatted(.dateTime.weekday(.wide))) at \(time)" }
    return "\(d.formatted(.dateTime.day().month())) at \(time)"
}
/// "at 4:30 PM", "tomorrow at 5:00 AM"
func at(_ d: Date, now: Date = Date()) -> String { let c = clock(d, now: now); return c.contains(" at ") ? c : "at \(c)" }
/// A full stop at the end, unless there is something already.
func sentence(_ s: String) -> String { s.isEmpty || ".!?…:".contains(s.last!) ? s : s + "." }
func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }
/// "/Users/me/x" as "~/x"
func shortPath(_ p: String) -> String { p == home ? "~" : p.hasPrefix(home + "/") ? "~" + p.dropFirst(home.count) : p }

let home = FileManager.default.homeDirectoryForCurrentUser.path
