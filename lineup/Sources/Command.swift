import Foundation

/// The command line: adding a task, asking how things are, and the check behind "Allow these and continue".
enum Command {
    struct Problem: LocalizedError { let text: String; init(_ t: String) { text = t }; var errorDescription: String? { text } }
    static let names = ["add", "status", "allow-check", "help"]
    static let usage = """
        Lineup add --in <folder> --with claude|codex --title <short title> --file <text file> [--attach <folder>] [--may careful|auto] [--tonight]
        Lineup status --json
        """

    static func run(_ a: [String]) -> Int32 {
        do {
            switch a.first {
            case "add": print(try add(Array(a.dropFirst())))
            case "status": print(status())
            case "allow-check":
                guard a.count > 1 else { return 1 }
                if let yes = AllowCheck.answer(FileHandle.standardInput.readDataToEndOfFile(), list: a[1]) { print(yes) }
            default: print(usage)
            }
            return 0
        } catch {
            FileHandle.standardError.write(Data((error.localizedDescription + "\n").utf8))
            return 1
        }
    }

    static func add(_ a: [String], place: Place = .standard) throws -> String {
        var o: [String: String] = [:], i = 0, a = a
        let tonight = a.contains("--tonight"); a.removeAll { $0 == "--tonight" }
        while i < a.count {
            guard ["--in", "--with", "--title", "--file", "--attach", "--may"].contains(a[i]) else { throw Problem("Lineup doesn't know \(shortTitle(a[i], max: 40)).") }
            guard i + 1 < a.count else { throw Problem("\(a[i]) needs a value.") }
            guard o[a[i]] == nil else { throw Problem("\(a[i]) is there twice.") }
            o[a[i]] = a[i + 1]; i += 2
        }
        guard let folder = o["--in"], folder.hasPrefix("/") else { throw Problem("Say which folder with --in and its full path.") }
        guard let real = FolderRule.real(folder) else { throw Problem("There is no folder \(folder).") }
        if let p = FolderRule.problem(real) { throw Problem(p) }
        guard let provider = o["--with"].flatMap(Provider.init(rawValue:)) else { throw Problem("Say --with claude or --with codex.") }

        guard let may = Permission(rawValue: o["--may"] ?? "careful") else { throw Problem("Say --may careful or --may auto.") }

        let data: Data
        if let f = o["--file"] {
            guard let d = fm.contents(atPath: f) else { throw Problem("The file \(f) can't be read.") }
            data = d
        } else {
            guard isatty(0) == 0 else { throw Problem("Say what to do with --file, or send it on standard input.") }
            data = FileHandle.standardInput.readDataToEndOfFile()
        }
        guard data.count <= 1 << 20 else { throw Problem("The task is too long. Lineup takes up to 1 MB of text.") }
        guard var text = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) else { throw Problem("The task isn't UTF-8 text.") }
        guard !text.isEmpty else { throw Problem("The task is empty.") }

        let id = Place.newID(), title = shortTitle(o["--title"] ?? "")
        var attach: String?
        if var f = o["--attach"] {
            while f.count > 1, f.hasSuffix("/") { f.removeLast() }
            guard f.hasPrefix("/"), let real = FolderRule.real(f), real != "/", real != home else { throw Problem("There is no folder \(f) to attach.") }
            attach = real
            text = Place.replace(f, with: place.attachments(id), in: text)
        }
        let r = Request(id: id, title: title.isEmpty ? shortTitle(firstLine(text)) : title, text: text, folder: real, provider: provider, added: Date(), attached: attach != nil, permission: may, tonight: tonight ? true : nil)
        do { try place.drop(r, attach: attach, in: place.inbox) } catch let e as Place.TooMuch { throw e } catch { throw Problem("The task couldn't be saved: \(error.localizedDescription)") }
        let allowed = tonight || Place.load(Settings.self, place.settings)?.allowed.contains(real) == true
        return "{\"id\":\"\(id)\",\"state\":\"\(allowed ? "waiting" : "needs-folder")\"}"
    }

    static func status(place: Place = .standard) -> String {
        let l = place.load(copyDamaged: false), allowed = Set(l.settings.allowed)
        let new = place.names(place.inbox).compactMap { Place.load(Request.self, "\(place.inbox)/\($0)/request.json") }
        func isWaiting(_ j: Job) -> Bool { j.state == .waiting && (j.tonight || allowed.contains(j.folder)) }
        let running = l.jobs.contains { $0.state == .running && Proc.run(pidFile: place.pid($0), startedAt: $0.startedAt ?? .distantPast) != nil }
        let waiting = l.jobs.filter(isWaiting).count + new.filter { $0.tonight == true || allowed.contains($0.folder) }.count
        let needs = l.jobs.filter { $0.state == .needsYou || $0.state == .waiting && !isWaiting($0) }.count + new.filter { $0.tonight != true && !allowed.contains($0.folder) }.count
        return "{\"running\":\(running),\"waiting\":\(waiting),\"needsYou\":\(needs),\"done\":\(l.jobs.filter { $0.state == .done }.count)}"
    }
}

/// Lets Claude do exactly the actions the owner allowed, and nothing wider.
///
/// Claude's own rules, like Bash(npm test), also match with a redirect or a harmless
/// prefix added, and need escaping. So Claude asks this check before each action instead: it says
/// yes if the action is the same down to the last character, and otherwise nothing, which
/// leaves the normal rules in charge. The owner's own deny rules still win.
enum AllowCheck {
    struct List: Codable { var folder: String; var actions: [Action] }

    /// Writes the list and the settings that point Claude to it. Returns the path of the settings.
    static func prepare(_ j: Job, place: Place, binary: String) throws -> String {
        let list = place.file(j.id, "allowed.json"), settings = place.file(j.id, "allowed-settings.json")
        try Place.save(List(folder: j.folder, actions: j.allowed), list)
        func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let hook: [String: Any] = ["type": "command", "command": "\(quoted(binary)) allow-check \(quoted(list))", "timeout": 20]
        let tools = Set(j.allowed.map(\.tool)).sorted().joined(separator: "|")
        try Place.write(JSONSerialization.data(withJSONObject: ["hooks": ["PreToolUse": [["matcher": tools, "hooks": [hook]]]]], options: [.prettyPrinted, .withoutEscapingSlashes]), to: settings)
        return settings
    }

    /// The answer for one action Claude is about to do, or nil to say nothing.
    static func answer(_ question: Data, list path: String) -> String? {
        guard let q = object(question), let tool = q["tool_name"] as? String, let input = q["tool_input"] as? [String: Any],
              let list = Place.load(List.self, path) else { return nil }
        // The yes was for this folder. Elsewhere the same command means something else.
        guard let cwd = (q["cwd"] as? String).flatMap(FolderRule.real), cwd == list.folder || cwd.hasPrefix(list.folder + "/") else { return nil }
        let a = Action(tool: tool, input: input)
        guard list.actions.contains(where: { $0.cannotAllow == nil && $0.isSame(as: a) }) else { return nil }
        return #"{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"allow","permissionDecisionReason":"Allowed in Lineup"}}"#
    }
}
