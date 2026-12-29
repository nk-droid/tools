import AppKit

/// Opens a task's session where the owner works, and finds the folders they used lately.
enum Opener {
    static var code: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") }

    /// Brings up the project's window. For Claude it then asks the extension for the session: that link goes
    /// to the window in front, so the window comes first. Codex has no link that is known to work for these sessions.
    static func open(_ j: Job) {
        guard let app = code else { return }
        let known = window(for: j.folder)
        NSWorkspace.shared.open([known ?? URL(fileURLWithPath: j.folder)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            guard error == nil, let link = link(j) else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + (known == nil ? 4 : 1)) { NSWorkspace.shared.open(link) }
        }
    }
    static func link(_ j: Job) -> URL? {
        guard j.provider == .claude, let s = j.session, UUID(uuidString: s) != nil else { return nil }
        return URL(string: "vscode://anthropic.claude-code/open?session=\(s)")
    }

    /// The command that goes on with the session in Terminal.
    static func command(_ j: Job) -> String {
        func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        let s = j.session ?? ""
        if j.provider == .claude { return "cd \(quoted(j.folder)) && claude --resume \(s)" }
        // The copy inside the VS Code extension isn't in the PATH, and an older one may not be able to go on.
        let program = j.program.map { $0.contains("/.vscode/") ? quoted($0) : "codex" } ?? "codex"
        return "cd \(quoted(j.folder)) && \(program) resume \(s)"
    }

    /// The open VS Code folder or workspace file that contains `folder`.
    static func window(for folder: String) -> URL? {
        func json(_ p: String) -> [String: Any]? { fm.contents(atPath: p).flatMap(object) }
        let state = json(home + "/Library/Application Support/Code/User/globalStorage/storage.json")?["windowsState"] as? [String: Any]
        var windows = state?["openedWindows"] as? [[String: Any]] ?? []
        if let last = state?["lastActiveWindow"] as? [String: Any] { windows.append(last) }
        var best: (URL, Int)?
        func consider(_ f: String, _ target: URL) {
            guard folder == f || folder.hasPrefix(f + "/"), f.count > (best?.1 ?? 0) else { return }
            best = (target, f.count)
        }
        for w in windows {
            if let f = (w["folder"] as? String).flatMap(URL.init(string:)), f.isFileURL { consider(f.path, f) }
            if let c = ((w["workspaceIdentifier"] as? [String: Any])?["configURIPath"] as? String).flatMap(URL.init(string:)), c.isFileURL {
                for f in json(c.path)?["folders"] as? [[String: Any]] ?? [] {
                    guard let p = f["path"] as? String else { continue }
                    consider(URL(fileURLWithPath: p, relativeTo: c.deletingLastPathComponent()).standardizedFileURL.path, c)
                }
            }
        }
        return best?.0
    }
}

/// Project folders from the history of Claude and Codex, newest first.
enum RecentFolders {
    static func find(max: Int = 9) -> [String] {
        func newest(_ paths: [String]) -> [(String, Date)] {
            paths.compactMap { p in ((try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date).map { (p, $0) } }.sorted { $0.1 > $1.1 }
        }
        func list(_ d: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: d)) ?? []).filter { !$0.hasPrefix(".") }.map { "\(d)/\($0)" } }
        var found: [(String, Date)] = []
        for (dir, _) in newest(list(home + "/.claude/projects")).prefix(30) {
            guard let (file, at) = newest(list(dir).filter { $0.hasSuffix(".jsonl") }).first, let cwd = folder(in: file) else { continue }
            found.append((cwd, at))
        }
        let days = list(home + "/.codex/sessions").sorted().suffix(2).flatMap(list).sorted().suffix(3).flatMap(list).sorted().suffix(14).flatMap(list)
        for (file, at) in newest(days).prefix(40) { if let cwd = folder(in: file) { found.append((cwd, at)) } }

        var out: [String] = []
        for (f, _) in found.sorted(by: { $0.1 > $1.1 }) where out.count < max {
            // Scratch folders and copies the programs make for themselves aren't projects.
            guard let r = FolderRule.real(f), FolderRule.problem(r) == nil, !out.contains(r), !r.hasPrefix("/private/"), !r.contains("/.claude/"), !r.contains("/.codex/") else { continue }
            out.append(r)
        }
        return out
    }

    /// The first "cwd" near the start of a session file.
    static func folder(in file: String) -> String? {
        guard let h = FileHandle(forReadingAtPath: file) else { return nil }
        defer { try? h.close() }
        guard let d = try? h.read(upToCount: 200_000) else { return nil }
        let text = String(decoding: d, as: UTF8.self)
        guard let r = text.range(of: #""cwd":"(/(?:[^"\\]|\\.)*)""#, options: .regularExpression) else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(text[r].dropFirst(6).utf8), options: .fragmentsAllowed)) as? String
    }
}
