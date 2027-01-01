import Foundation

/// One usage limit of the Claude plan.
struct Limit: Equatable {
    var used: Double          // percent
    var resets: Date?
    var window: Double        // seconds

    /// Percent left. A window that has already reset is full again.
    func left(_ now: Date) -> Int {
        if let r = resets, r <= now { return 100 }
        return max(0, 100 - Int(used.rounded(.up)))
    }

    /// When it runs out if use continues at the window's average rate, or nil
    /// if it lasts until the reset. Too early in a window, there's no telling.
    func runsOut(_ now: Date) -> Date? {
        guard let r = resets, r > now, used < 100 else { return nil }
        let elapsed = window - r.timeIntervalSince(now)
        guard elapsed > window * 0.1, used > 0 else { return nil }
        let out = now.addingTimeInterval((100 - used) * elapsed / used)
        return out < r ? out : nil
    }
}

struct Limits: Equatable {
    struct Pair: Equatable { var fiveHour: Limit?, weekly: Limit? }
    var fiveHour: Limit?
    var weekly: Limit?
    var asOf: Date
    var other: Pair?          // Antigravity counts Claude and GPT models apart from its own

    /// The second pair, once any of it was used.
    var otherInUse: Limits? { other.flatMap { o in [o.fiveHour, o.weekly].contains { $0?.used ?? 0 > 0 } ? Limits(fiveHour: o.fiveHour, weekly: o.weekly, asOf: asOf) : nil } }
    /// The ones that count for a session.
    func of(_ s: Session) -> Limits { s.usesOther ? Limits(fiveHour: other?.fiveHour, weekly: other?.weekly, asOf: asOf) : self }
}

/// Whether a session that ran out of usage at `stop` can go on. The limits must
/// have been read since, with something left in each, and either one of them was
/// seen empty since the stop or a new window has started.
func usageIsBack(_ l: Limits?, since stop: Date, sawEmpty: Bool, now: Date) -> Bool {
    guard let l, l.asOf > stop else { return false }
    let all = [l.fiveHour, l.weekly].compactMap { $0 }
    guard !all.isEmpty, all.allSatisfy({ $0.left(now) > 0 && ($0.resets ?? .distantFuture) > now }) else { return false }
    return sawEmpty || all.contains { l in
        guard let r = l.resets else { return true }        // unused since its last reset
        return r.addingTimeInterval(-l.window) >= stop
    }
}

/// Reads the copy Claude Code saves in ~/.claude.json.
func parseLimits(_ config: [String: Any]) -> Limits? {
    guard let saved = config["cachedUsageUtilization"] as? [String: Any],
          let at = saved["fetchedAtMs"] as? Double, let all = saved["utilization"] as? [String: Any] else { return nil }
    let iso = ISO8601DateFormatter(), fine = ISO8601DateFormatter()
    fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    func limit(_ key: String, _ window: Double) -> Limit? {
        guard let d = all[key] as? [String: Any],
              let used = (d["utilization_precise"] as? NSNumber ?? d["utilization"] as? NSNumber)?.doubleValue else { return nil }
        let r = (d["resets_at"] as? String).flatMap { iso.date(from: $0) ?? fine.date(from: $0) }
        return Limit(used: used, resets: r, window: window)
    }
    return Limits(fiveHour: limit("five_hour", 5 * 3600), weekly: limit("seven_day", 7 * 86400), asOf: Date(timeIntervalSince1970: at / 1000))
}

/// "48m", "1h 58m", "3d 4h"
func longTime(_ seconds: Double) -> String {
    let m = max(1, Int(seconds / 60))
    if m < 60 { return "\(m)m" }
    if m < 1440 { return m % 60 == 0 ? "\(m / 60)h" : "\(m / 60)h \(m % 60)m" }
    return m % 1440 < 60 ? "\(m / 1440)d" : "\(m / 1440)d \(m % 1440 / 60)h"
}

/// Asks the tools themselves for current limits. Each uses its own login, so
/// this app never sees one. No model is called and no session is started.
enum UsageRequest {
    /// Claude Code answers by refreshing its saved copy.
    static func claude() -> Bool {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        guard let path = ["\(home)/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else { return false }
        return ask(path, ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                          "--no-session-persistence", "--strict-mcp-config", "--settings", #"{"disableAllHooks":true}"#],
                   [#"{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}"#],
                   until: "\"control_response\"") != nil
    }

    /// Uses the Codex version that is already running, else the installed one.
    static func codex() -> Limits? {
        var running: String?
        if let pid = CodexSessions.processes().first {
            var buf = [CChar](repeating: 0, count: 4096)
            if proc_pidpath(pid, &buf, 4096) > 0 { running = String(cString: buf) }
        }
        guard let path = [running, "/opt/homebrew/bin/codex", "/usr/local/bin/codex"].compactMap({ $0 })
            .first(where: { FileManager.default.isExecutableFile(atPath: $0) }),
              let line = ask(path, ["app-server"],
                             [#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"topside","version":"1.0"}}}"#,
                              #"{"method":"initialized"}"#, #"{"id":2,"method":"account/rateLimits/read"}"#], until: "\"id\":2"),
              let d = (try? JSONSerialization.jsonObject(with: line)) as? [String: Any],
              let r = (d["result"] as? [String: Any])?["rateLimits"] as? [String: Any] else { return nil }
        return parseCodexLimits(r, asOf: Date())
    }

    /// Its command-line tool comes with the app. Without the variable it would also look for a newer version of itself and install it.
    static func antigravity() -> Limits? {
        guard let path = antigravityTool, let r = Tool.run(path, ["--log-file", "/dev/null", "usage", "--json"], extra: ["AGY_CLI_DISABLE_AUTO_UPDATE": "true"], seconds: 40), r.status == 0 else { return nil }
        return parseAntigravityLimits(r.out, asOf: Date())
    }
    static var antigravityTool: String? {
        ["\(home)/.gemini/bin/agy", "\(home)/.local/bin/agy", "/opt/homebrew/bin/agy", "/usr/local/bin/agy"].first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// Starts a tool, sends it some lines and returns the first answer line that contains `until`.
    private static func ask(_ path: String, _ arguments: [String], _ lines: [String], until: StaticString, timeout: Double = 25) -> Data? {
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: path)
        p.arguments = arguments
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") }
        p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        try? input.fileHandleForWriting.write(contentsOf: Data((lines.joined(separator: "\n") + "\n").utf8))
        var rest = Data(), answer: Data?
        while answer == nil, case let chunk = output.fileHandleForReading.availableData, !chunk.isEmpty {
            rest.append(chunk)
            while answer == nil, let nl = rest.firstIndex(of: 10) {
                let line = rest.subdata(in: rest.startIndex..<nl)
                rest = rest.subdata(in: nl + 1..<rest.endIndex)
                if line.has(until) { answer = line }
            }
        }
        try? input.fileHandleForWriting.close()
        stop.cancel()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if p.isRunning { p.terminate() } }
        p.waitUntilExit()
        return answer
    }
}
