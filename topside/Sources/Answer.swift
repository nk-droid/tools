import Foundation

/// A permission prompt or a question from a Claude Code session, waiting for an answer.
struct Ask: Identifiable {
    struct Option { var label: String, detail: String }
    struct Question { var text: String, options: [Option], several: Bool }

    static let columns = 70, most = 14      // what fits on the board
    let id: Int, session: String, at: Date
    var title: String, note: String         // "Wants to run a command", "Run the tests"
    var lines: [String] = []                // everything that would be allowed
    var tooLong = false                     // it can't be shown in full, so it can't be allowed from here
    var questions: [Question] = []
    private let input: [String: Any]

    init?(_ d: [String: Any], id: Int, at: Date = Date()) {
        guard let session = d["session_id"] as? String, let tool = d["tool_name"] as? String, tool != "ExitPlanMode" else { return nil }
        self.id = id; self.session = session; self.at = at
        input = d["tool_input"] as? [String: Any] ?? [:]
        note = firstLine(input["description"] as? String ?? "")
        if tool == "AskUserQuestion" {
            title = "Has a question"
            for q in input["questions"] as? [[String: Any]] ?? [] {
                guard let t = q["question"] as? String, let o = q["options"] as? [[String: Any]], !o.isEmpty else { return nil }
                questions.append(Question(text: t, options: o.map { Option(label: $0["label"] as? String ?? "", detail: $0["description"] as? String ?? "") }, several: q["multiSelect"] as? Bool ?? false))
            }
            if questions.isEmpty { return nil }
            return
        }
        let file = (input["file_path"] ?? input["notebook_path"]) as? String, name = file.map { ($0 as NSString).lastPathComponent } ?? "a file"
        func marked(_ s: Any?, _ mark: String) -> String { (s as? String ?? "").components(separatedBy: "\n").map { mark + $0 }.joined(separator: "\n") }
        var body: String?
        switch tool {
        case "Bash":
            title = input["dangerouslyDisableSandbox"] as? Bool == true ? "Wants to run a command outside the sandbox" : "Wants to run a command"
            body = input["command"] as? String
        case "Write": title = "Wants to write \(name)"; body = file.map { $0 + "\n" + marked(input["content"], "+ ") }
        case "Edit":
            title = "Wants to edit \(name)" + (input["replace_all"] as? Bool == true ? ", every match" : "")
            body = file.map { $0 + "\n" + marked(input["old_string"], "- ") + "\n" + marked(input["new_string"], "+ ") }
        case "Read": title = "Wants to read \(name)"; body = file
        case "WebFetch": title = "Wants to open a web page"; body = input["url"] as? String
        default:
            let parts = tool.components(separatedBy: "__")
            title = parts.count > 2 && parts[0] == "mcp" ? "Wants to use \(parts[2...].joined(separator: " ")) from \(parts[1])" : "Wants to use \(tool)"
        }
        let all = body ?? (try? JSONSerialization.data(withJSONObject: input, options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes])).map { String(decoding: $0, as: UTF8.self) } ?? ""
        // Characters that don't show, or that change the order of the text, could hide what is being allowed.
        let hidden = all.unicodeScalars.contains { [.control, .format, .privateUse, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) && $0 != "\n" && $0 != "\t" }
        lines = Self.wrap(all, Self.columns)
        tooLong = hidden || lines.count > Self.most || all.isEmpty
        if lines.count > Self.most { lines = lines.prefix(Self.most - 1) + ["and \(lines.count - Self.most + 1) more lines"] }
    }

    static func wrap(_ text: String, _ width: Int) -> [String] {
        text.replacingOccurrences(of: "\t", with: "    ").components(separatedBy: "\n").flatMap { line -> [String] in
            var out: [String] = [], now = "", used = 0
            for c in line {
                let w = c.isASCII ? 1 : 2
                if used + w > width { out.append(now); now = ""; used = 0 }
                now.append(c); used += w
            }
            return out + [now]
        }
    }

    // The answers, in the form Claude Code expects from a PermissionRequest hook.
    private func decision(_ d: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: ["hookSpecificOutput": ["hookEventName": "PermissionRequest", "decision": d]])) ?? Data()
    }
    var allowed: Data { decision(["behavior": "allow"]) }
    var denied: Data { decision(["behavior": "deny", "message": "The user denied this from Topside."]) }
    /// One answer for each question, in order.
    func answered(_ a: [String]) -> Data {
        var new = input
        new["answers"] = Dictionary(zip(questions.map(\.text), a), uniquingKeysWith: { $1 })
        return decision(["behavior": "allow", "updatedInput": new])
    }
}

/// Takes requests from the hook and hands the answers back. Only programs of the same user can connect.
final class AnswerDesk {
    private(set) var asks: [Ask] = []
    private(set) var answered: [String: Date] = [:]        // when each session last got an answer from here
    var changed: () -> Void = {}
    /// Whether a session is on the board. Others, such as `claude -p` runs, go on at once.
    var known: (String) -> Bool = { _ in true }
    private var open: [Int: (fd: Int32, watch: DispatchSourceRead)] = [:], count = 0
    private var listener: Int32 = -1

    static let folder = home + "/Library/Application Support/Topside"
    static let socket = folder + "/ask.sock"

    func listen(_ path: String = AnswerDesk.socket) -> Bool {
        let fm = FileManager.default
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        unlink(path)
        var a = sockaddr_un(); a.sun_family = sa_family_t(AF_UNIX)
        let size = MemoryLayout.size(ofValue: a.sun_path)
        guard path.utf8.count < size else { return false }
        _ = withUnsafeMutablePointer(to: &a.sun_path) { p in path.withCString { strlcpy(UnsafeMutableRawPointer(p).assumingMemoryBound(to: CChar.self), $0, size) } }
        listener = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        let before = umask(0o177); defer { umask(before) }
        let ok = withUnsafePointer(to: &a) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(listener, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        guard listener >= 0, ok == 0, Darwin.listen(listener, 32) == 0 else { return false }
        let fd = listener
        Thread.detachNewThread { [weak self] in
            while true {
                let c = accept(fd, nil, nil)
                if c < 0 { if errno == EINTR || errno == ECONNABORTED { continue }; return }
                DispatchQueue.global(qos: .userInitiated).async { self?.take(c) }
            }
        }
        return true
    }

    private func take(_ c: Int32) {
        var user: uid_t = 0, group: gid_t = 0, on: Int32 = 1, wait = timeval(tv_sec: 5, tv_usec: 0)
        setsockopt(c, SOL_SOCKET, SO_NOSIGPIPE, &on, 4); setsockopt(c, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        func read(_ n: Int) -> Data? {
            var d = Data(count: n), got = 0
            while got < n {
                let r = d.withUnsafeMutableBytes { Darwin.read(c, $0.baseAddress! + got, n - got) }
                if r <= 0 { return nil }
                got += r
            }
            return d
        }
        guard getpeereid(c, &user, &group) == 0, user == getuid(), let head = read(4) else { close(c); return }
        let n = head.reduce(0) { $0 << 8 | Int($1) }
        guard n > 0, n <= 64 << 20, let body = read(n), let d = (try? JSONSerialization.jsonObject(with: body)) as? [String: Any],
              known(d["session_id"] as? String ?? "") else { close(c); return }
        DispatchQueue.main.async { [weak self] in
            guard let self else { close(c); return }
            self.count += 1
            guard let ask = Ask(d, id: self.count) else { close(c); return }
            // Nothing more is sent, so when this can be read, the hook is gone.
            let watch = DispatchSource.makeReadSource(fileDescriptor: c, queue: .main)
            watch.setEventHandler { [weak self] in self?.finish(ask.id, nil) }
            watch.setCancelHandler { close(c) }
            self.open[ask.id] = (c, watch); self.asks.append(ask)
            watch.resume()
            self.changed()
        }
    }

    /// Sends the answer, or nothing, which leaves the prompt in Claude Code as it is.
    func finish(_ id: Int, _ answer: Data?) {
        guard let o = open.removeValue(forKey: id) else { return }
        if answer != nil, let a = asks.first(where: { $0.id == id }) { answered[a.session] = Date() }
        asks.removeAll { $0.id == id }
        if let answer { _ = answer.withUnsafeBytes { write(o.fd, $0.baseAddress, $0.count) } }
        o.watch.cancel()
        changed()
    }

    /// Drops prompts that were answered in Claude Code itself: the session stopped waiting after they came.
    func update(_ list: [Session], now: Date = Date()) {
        for a in asks {
            let s = list.first { $0.id == a.session }
            if s.map({ !$0.waiting && $0.changed > a.at }) ?? (now.timeIntervalSince(a.at) > 4) { finish(a.id, nil) }
        }
    }
    func made(_ a: [Ask]) { asks = a }      // for samples
}

/// Finds places in JSON text, so one entry can be added or removed without touching the rest of the file.
struct JSONText {
    let b: [UInt8]
    init(_ s: String) { b = Array(s.utf8) }

    func skip(_ i: Int) -> Int { var i = i; while i < b.count, [32, 9, 10, 13].contains(b[i]) { i += 1 }; return i }
    /// Just after the value that starts at `i`.
    func end(_ i: Int) -> Int {
        var i = i, depth = 0
        while i < b.count {
            switch b[i] {
            case 34:
                i += 1
                while i < b.count, b[i] != 34 { i += b[i] == 92 ? 2 : 1 }
                if depth == 0 { return i + 1 }
            case 123, 91: depth += 1
            case 125, 93:
                depth -= 1
                if depth == 0 { return i + 1 }
                if depth < 0 { return i }
            case 44, 32, 9, 10, 13: if depth == 0 { return i }
            default: break
            }
            i += 1
        }
        return i
    }
    /// The members of an object, or the items of an array, with where they start and end.
    func parts(_ at: Int) -> [(key: String?, from: Int, value: Int, to: Int)] {
        var out: [(String?, Int, Int, Int)] = [], i = skip(at + 1)
        let object = b[at] == 123
        while i < b.count, b[i] != 125, b[i] != 93 {
            let from = i
            var key: String?
            if object {
                let e = end(i)
                key = (try? JSONSerialization.jsonObject(with: Data(b[i..<e]), options: .fragmentsAllowed)) as? String
                i = skip(skip(e) + 1)
            }
            let to = end(i)
            out.append((key, from, i, to))
            i = skip(to)
            if i < b.count, b[i] == 44 { i = skip(i + 1) }
        }
        return out
    }
    func replacing(_ r: Range<Int>, _ s: String) -> String { String(decoding: b[..<r.lowerBound] + Array(s.utf8) + b[r.upperBound...], as: UTF8.self) }
}

/// The entry in Claude Code's settings that lets the board answer prompts.
enum AnswerSetup {
    static let helper = AnswerDesk.folder + "/answer", settings = home + "/.claude/settings.json"
    static var command: String { "\"\(helper)\"" }
    struct Failed: Error { let why: String }

    private static func entries(_ d: Any?) -> [[String: Any]] { ((d as? [String: Any])?["hooks"] as? [String: Any])?["PermissionRequest"] as? [[String: Any]] ?? [] }
    private static func mine(_ e: [String: Any]) -> Bool { (e["hooks"] as? [[String: Any]] ?? []).contains { $0["command"] as? String == command } }
    private static func parse(_ s: String) -> Any? { try? JSONSerialization.jsonObject(with: Data(s.utf8)) }

    static func isOn(_ path: String = settings) -> Bool {
        (try? String(contentsOfFile: path, encoding: .utf8)).map { entries(parse($0)).contains(where: mine) } ?? false
    }

    /// The settings with the entry added. Everything else stays as it was, letter for letter.
    static func adding(_ old: String) throws -> String {
        let old = old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "{}\n" : old
        guard let before = parse(old) as? [String: Any] else { throw Failed(why: "Claude Code's settings file can't be read") }
        if entries(before).contains(where: mine) { return old }
        let j = JSONText(old), root = j.skip(0), quoted = command.replacingOccurrences(of: "\"", with: "\\\"")
        let item = "{ \"hooks\": [{ \"type\": \"command\", \"command\": \"\(quoted)\", \"timeout\": 86400 }] }"
        func put(_ s: String, in at: Int) -> String { j.replacing(at + 1..<at + 1, s + (j.parts(at).isEmpty ? "" : ",")) }
        let new: String
        if let hooks = j.parts(root).first(where: { $0.key == "hooks" }) {
            guard j.b[hooks.value] == 123 else { throw Failed(why: "The hooks in Claude Code's settings have an unknown form") }
            if let list = j.parts(hooks.value).first(where: { $0.key == "PermissionRequest" }) {
                guard j.b[list.value] == 91 else { throw Failed(why: "The hooks in Claude Code's settings have an unknown form") }
                let items = j.parts(list.value)
                new = items.last.map { j.replacing($0.to..<$0.to, ",\n      \(item)") } ?? put("\n      \(item)\n    ", in: list.value)
            } else { new = put("\n    \"PermissionRequest\": [\n      \(item)\n    ]", in: hooks.value) }
        } else { new = put("\n  \"hooks\": {\n    \"PermissionRequest\": [\n      \(item)\n    ]\n  }", in: root) }
        try check(old: old, new: new, on: true)
        return new
    }

    static func removing(_ old: String) throws -> String {
        guard let before = parse(old), entries(before).contains(where: mine) else { return old }
        let j = JSONText(old)
        guard let hooks = j.parts(j.skip(0)).first(where: { $0.key == "hooks" }), let list = j.parts(hooks.value).first(where: { $0.key == "PermissionRequest" }) else { return old }
        /// Cuts out one part with the comma that goes with it.
        func cut(_ i: Int, of parts: [(key: String?, from: Int, value: Int, to: Int)]) -> String {
            i > 0 ? j.replacing(parts[i - 1].to..<parts[i].to, "") : j.replacing(parts[0].from..<(parts.count > 1 ? parts[1].from : parts[0].to), "")
        }
        let items = j.parts(list.value), at = entries(before).firstIndex(where: mine)!
        let members = j.parts(hooks.value)
        let new = items.count == 1 ? cut(members.firstIndex { $0.key == "PermissionRequest" }!, of: members) : cut(at, of: items)
        try check(old: old, new: new, on: false)
        return new
    }

    /// Nothing but this one entry may differ.
    private static func check(old: String, new: String, on: Bool) throws {
        func rest(_ s: String) -> NSDictionary? {
            guard var d = parse(s) as? [String: Any] else { return nil }
            var h = d["hooks"] as? [String: Any] ?? [:]
            let e = entries(d).filter { !mine($0) }
            h["PermissionRequest"] = e.isEmpty ? nil : e
            d["hooks"] = h.isEmpty ? nil : h
            return d as NSDictionary
        }
        guard let a = rest(old), let b = rest(new), a == b, entries(parse(new)).contains(where: mine) == on else {
            throw Failed(why: "Claude Code's settings have a form this app doesn't know, so nothing was changed")
        }
    }

    /// Turns answering on or off. The file from before the first change is kept in the app's folder.
    static func set(_ on: Bool, helperFrom source: String?, path: String = settings) throws {
        let fm = FileManager.default, real = URL(fileURLWithPath: path).resolvingSymlinksInPath().path
        let old = fm.fileExists(atPath: real) ? try String(contentsOfFile: real, encoding: .utf8) : ""
        let new = on ? try adding(old) : try removing(old)
        if on, let source { try installHelper(source) }
        guard new != old else { return }
        let copy = AnswerDesk.folder + "/claude-settings-before.json"
        if path == settings, on, !old.isEmpty { try? fm.removeItem(atPath: copy); try old.write(toFile: copy, atomically: true, encoding: .utf8); chmod(copy, 0o600) }
        let mode = (try? fm.attributesOfItem(atPath: real))?[.posixPermissions]
        try new.write(toFile: real, atomically: true, encoding: .utf8)
        if let mode { try? fm.setAttributes([.posixPermissions: mode], ofItemAtPath: real) }
    }

    static func installHelper(_ source: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(atPath: AnswerDesk.folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard !fm.contentsEqual(atPath: source, andPath: helper) else { return }
        let next = helper + ".new"
        try? fm.removeItem(atPath: next)
        try fm.copyItem(atPath: source, toPath: next)
        guard rename(next, helper) == 0 else { throw Failed(why: "The helper program couldn't be installed") }
    }
}
