import Foundation

/// One usage limit of a plan.
struct Limit: Equatable {
    var used: Double          // percent
    var resets: Date?
}

struct Limits: Equatable {
    var fiveHour: Limit?
    var weekly: Limit?
    var asOf: Date

    /// When there is enough again, if less is left than the owner wants to keep. Nil means go.
    func hold(keepFiveHour: Int, keepWeekly: Int, now: Date) -> Date? {
        [(fiveHour, keepFiveHour), (weekly, keepWeekly)].compactMap { l, keep -> Date? in
            guard let l, l.used >= Double(100 - keep) else { return nil }
            guard let r = l.resets else { return now.addingTimeInterval(600) }
            return r > now ? r : nil                                   // it has started over since
        }.max()
    }
}

/// Claude's answer to a usage request.
func parseClaudeLimits(_ answer: [String: Any], asOf: Date) -> Limits? {
    guard let r = answer["response"] as? [String: Any], let u = r["response"] as? [String: Any], let all = u["rate_limits"] as? [String: Any] else { return nil }
    let iso = ISO8601DateFormatter(), fine = ISO8601DateFormatter()
    fine.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
    func limit(_ key: String) -> Limit? {
        guard let d = all[key] as? [String: Any], let used = (d["utilization_precise"] as? NSNumber ?? d["utilization"] as? NSNumber)?.doubleValue else { return nil }
        return Limit(used: used, resets: (d["resets_at"] as? String).flatMap { iso.date(from: $0) ?? fine.date(from: $0) })
    }
    let l = Limits(fiveHour: limit("five_hour"), weekly: limit("seven_day"), asOf: asOf)
    return l.fiveHour == nil && l.weekly == nil ? nil : l
}

/// The limits in one `rate_limit_event` of a running Claude.
func parseLimitEvent(_ info: [String: Any], asOf: Date) -> Limits? {
    guard let w = info["unifiedWindows"] as? [String: Any] else { return nil }
    func limit(_ key: String) -> Limit? {
        guard let d = w[key] as? [String: Any], let u = d["utilization"] as? NSNumber else { return nil }
        return Limit(used: (u.doubleValue * 1000).rounded() / 10, resets: (d["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
    }
    let l = Limits(fiveHour: limit("five_hour"), weekly: limit("seven_day"), asOf: asOf)
    return l.fiveHour == nil && l.weekly == nil ? nil : l
}

func parseCodexLimits(_ r: [String: Any], asOf: Date) -> Limits? {
    var out = Limits(asOf: asOf)
    for case let w as [String: Any] in [r["primary"], r["secondary"]] {
        guard let used = w["usedPercent"] as? NSNumber, let minutes = w["windowDurationMins"] as? NSNumber else { continue }
        let l = Limit(used: used.doubleValue, resets: (w["resetsAt"] as? NSNumber).map { Date(timeIntervalSince1970: $0.doubleValue) })
        if minutes.intValue <= 1440 { out.fiveHour = l } else { out.weekly = l }
    }
    return out.fiveHour == nil && out.weekly == nil ? nil : out
}

/// Asks the programs themselves for current limits. Each uses its own login, so
/// this app never sees one. No model is called and no session is started.
enum UsageRequest {
    static func ask(_ p: Provider, program: String, path: String) -> Limits? {
        switch p {
        case .claude:
            guard let line = ask(program, ["-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
                                           "--no-session-persistence", "--strict-mcp-config", "--settings", #"{"disableAllHooks":true}"#],
                                 [#"{"type":"control_request","request_id":"usage","request":{"subtype":"get_usage","skip_behaviors":true}}"#], path: path, until: "\"control_response\"") else { return nil }
            return object(line).flatMap { parseClaudeLimits($0, asOf: Date()) }
        case .codex:
            guard let line = ask(program, ["app-server"],
                                 [#"{"id":1,"method":"initialize","params":{"clientInfo":{"name":"lineup","version":"1.0"}}}"#,
                                  #"{"method":"initialized"}"#, #"{"id":2,"method":"account/rateLimits/read"}"#], path: path, until: "\"id\":2") else { return nil }
            return ((object(line)?["result"] as? [String: Any])?["rateLimits"] as? [String: Any]).flatMap { parseCodexLimits($0, asOf: Date()) }
        }
    }

    /// Starts a program, sends it some lines and returns the first answer line that contains `until`.
    private static func ask(_ program: String, _ arguments: [String], _ lines: [String], path: String, until: String, timeout: Double = 25) -> Data? {
        let p = Process(), input = Pipe(), output = Pipe()
        p.executableURL = URL(fileURLWithPath: program)
        p.arguments = arguments
        p.currentDirectoryURL = FileManager.default.temporaryDirectory
        p.environment = Tools.environment(path: path)
        p.standardInput = input; p.standardOutput = output; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        // A program that ends at once must not end this one with it.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        try? input.fileHandleForWriting.write(contentsOf: Data((lines.joined(separator: "\n") + "\n").utf8))
        var rest = Data(), answer: Data?
        let needle = Data(until.utf8)
        while answer == nil, case let chunk = output.fileHandleForReading.availableData, !chunk.isEmpty {
            rest.append(chunk)
            while answer == nil, let nl = rest.firstIndex(of: 10) {
                let line = rest.subdata(in: rest.startIndex..<nl)
                rest = rest.subdata(in: nl + 1..<rest.endIndex)
                if line.range(of: needle) != nil { answer = line }
            }
        }
        try? input.fileHandleForWriting.close()
        stop.cancel()
        DispatchQueue.global().asyncAfter(deadline: .now() + 3) { if p.isRunning { p.terminate() } }
        p.waitUntilExit()
        return answer
    }
}

func object(_ d: Data) -> [String: Any]? { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] }
