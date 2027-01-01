import SwiftUI

// Commits that are only on this Mac. Each one is checked here for keys, passwords and private details before a button offers to push it.

/// A project with commits that aren't on the server yet.
struct Unpushed: Identifiable, Equatable {
    struct Commit: Equatable { var hash: String, title: String, at: Date }
    var root: String, name: String, branch: String
    var remote: String? = nil, server = "GitHub", page: URL? = nil      // no remote: the project is only on this Mac
    var isNew = false, follows = false                      // the branch isn't over there yet, and it has one to compare with
    var commits: [Commit]                                   // newest first
    var behind = 0, open = 0                                // newer ones over there when it was last looked at, and files that aren't committed
    var id: String { root }
    var head: String { commits[0].hash }
    var at: Date { commits[0].at }
}

/// Something in a commit that shouldn't leave this Mac, or that is worth a look.
struct PushFinding: Equatable {
    enum Level: Int { case stop, look, style }              // style: told once for all commits
    var what: String, file = "", line: Int? = nil, commit = "", level = Level.stop, times = 1
    var text: String {
        if level == .style { return times == 1 ? what : "\(what), in \(times) places" }
        let n = (file as NSString).lastPathComponent
        return file.isEmpty ? what : line.map { "\(what) in \(n):\($0)" } ?? "\(what), \(n)"
    }
}

/// A push that worked, shown for a while.
struct Pushed: Identifiable, Equatable { var root: String, name: String, count: Int, server: String, page: URL? = nil, at = Date(); var id: String { root } }

enum PushState: Equatable { case checking, ready([PushFinding]), pushing }

func plural(_ n: Int, _ word: String) -> String { "\(n) \(word)\(n == 1 ? "" : "s")" }

// MARK: Reading

enum PushReader {
    static func git(_ root: String, _ a: [String], input: String = "", extra: [String: String] = [:], seconds: Double = 30) -> Tool.Result? {
        Tool.path("git").flatMap { Tool.run($0, ["--no-optional-locks", "-c", "core.quotepath=false", "-c", "core.fsmonitor=false", "-C", root] + a, input: Data(input.utf8), extra: extra, seconds: seconds) }
    }
    private static func text(_ root: String, _ a: [String]) -> String? {
        git(root, a).flatMap { $0.status == 0 && !$0.timedOut ? String(decoding: $0.out, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : nil }
    }

    /// Folders with a repository of their own. Extra working copies have a file there and share the commits of the main one.
    static func repos(in tops: [String], depth: Int = 5) -> [String] {
        var todo = tops.map { ($0, 0) }, found: [String] = []
        while let (dir, at) = todo.popLast() {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: dir + "/.git", isDirectory: &isDir), isDir.boolValue { found.append(dir) }
            guard at < depth, let d = opendir(dir) else { continue }
            defer { closedir(d) }
            var inside = 0
            while inside < 200, let e = readdir(d) {
                guard e.pointee.d_type == DT_DIR else { continue }
                let n = withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } }
                if n.hasPrefix(".") || rebuilt[n] != nil || isGenerated(n) { continue }
                inside += 1; todo.append(("\(dir)/\(n)", at + 1))
            }
        }
        return found.sorted()
    }

    /// Where a repository lives on the web, and what to call that place.
    static func place(_ url: String) -> (server: String, page: URL?) {
        guard let m = url.firstMatch(of: #/^(?:(?:https?|ssh|git):\/\/)?(?:[^@\/]+@)?([^\/:]+)(?::\d+(?=\/))?[:\/](.+?)(?:\.git)?\/?$/#), !url.hasPrefix("/"), !url.hasPrefix("."), !url.hasPrefix("file:") else { return ("the other copy", nil) }
        // A second account often has a made-up host name, such as github-work.
        let raw = String(m.1).lowercased(), host = raw.contains("github") && !raw.contains(".") ? "github.com" : raw
        let name = host == "github.com" ? "GitHub" : host == "gitlab.com" ? "GitLab" : host == "bitbucket.org" ? "Bitbucket" : host
        return (name, URL(string: "https://\(host)/\(m.2)"))
    }

    static func settings(_ root: String) -> [String: String] {
        guard let r = git(root, ["config", "--null", "--get-regexp", #"^(remote\..*\.(url|pushurl)|remote\.pushdefault|branch\..*\.(remote|pushremote|merge)|core\.(sshcommand|hookspath))$"#]) else { return [:] }
        var s: [String: String] = [:]
        for l in String(decoding: r.out, as: UTF8.self).split(separator: "\0") { let p = l.split(separator: "\n", maxSplits: 1); if p.count == 2 { s[String(p[0])] = String(p[1]) } }
        return s
    }

    /// Nil when everything is over there already, or when no branch is checked out.
    static func read(_ root: String, name: String? = nil) -> Unpushed? {
        guard let b = text(root, ["symbolic-ref", "-q", "--short", "HEAD"]), !b.isEmpty else { return nil }
        let s = settings(root), remotes = s.keys.compactMap { k in k.hasPrefix("remote.") && k.hasSuffix(".url") ? String(k.dropFirst(7).dropLast(4)) : nil }.sorted()
        let chosen = s["branch.\(b).pushremote"] ?? s["remote.pushdefault"] ?? s["branch.\(b).remote"].flatMap { $0 == "." ? nil : $0 }
        let remote = chosen.flatMap { remotes.contains($0) ? $0 : nil } ?? (remotes.contains("origin") ? "origin" : remotes.count == 1 ? remotes[0] : nil)
        // The branch with the same name over there. One with another name is never pushed to.
        let there = remote.flatMap { r in text(root, ["rev-parse", "-q", "--verify", "refs/remotes/\(r)/\(b)"]).map { _ in "refs/remotes/\(r)/\(b)" } }
        let range = there.map { ["\($0)..HEAD"] } ?? remote.map { ["HEAD", "--not", "--remotes=\($0)"] } ?? ["HEAD"]
        guard let log = text(root, ["log", "--format=%H%x09%ct%x09%s"] + range), !log.isEmpty else { return nil }
        let commits = log.split(separator: "\n").compactMap { l -> Unpushed.Commit? in
            let p = l.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            return p.count == 3 ? .init(hash: String(p[0]), title: String(p[2]), at: Date(timeIntervalSince1970: Double(p[1]) ?? 0)) : nil
        }
        guard !commits.isEmpty else { return nil }
        var u = Unpushed(root: root, name: name ?? Self.name(root), branch: b, remote: remote, commits: commits)
        if let r = remote { (u.server, u.page) = place(s["remote.\(r).pushurl"] ?? s["remote.\(r).url"] ?? "") }
        u.isNew = there == nil; u.follows = s["branch.\(b).merge"] != nil
        u.behind = there.flatMap { text(root, ["rev-list", "--count", "HEAD..\($0)"]) }.flatMap(Int.init) ?? 0
        u.open = text(root, ["status", "--porcelain"])?.split(separator: "\n").count ?? 0
        return u
    }
    /// "shop/frontend" says more than "frontend".
    static func name(_ root: String) -> String {
        let n = (root as NSString).lastPathComponent
        return ["app", "web", "site", "api", "server", "client", "frontend", "backend", "mobile", "code", "src"].contains(n.lowercased()) ? ((root as NSString).deletingLastPathComponent as NSString).lastPathComponent + "/" + n : n
    }

    static func all(_ repos: [String], names: [String: String] = [:]) -> [Unpushed] {
        var l = [Unpushed?](repeating: nil, count: repos.count); let lock = NSLock()
        DispatchQueue.concurrentPerform(iterations: repos.count) { i in let u = read(repos[i], name: names[repos[i]]); lock.lock(); l[i] = u; lock.unlock() }
        return l.compactMap { $0 }.sorted { ($0.at, $1.root) > ($1.at, $0.root) }
    }
}

// MARK: Checking

/// Looks through what commits add. What it finds is only named, never shown.
enum PushCheck {
    struct Rule { let what: String, hint: String?, regex: NSRegularExpression, level: PushFinding.Level; var real = false }       // hint: without it, there is nothing to look for. real: group 1 has to look like a password
    static func rule(_ what: String, _ hint: String?, _ r: String, _ level: PushFinding.Level = .stop, real: Bool = false) -> Rule { Rule(what: what, hint: hint, regex: try! NSRegularExpression(pattern: r, options: [.anchorsMatchLines]), level: level, real: real) }

    static let rules: [Rule] = [
        rule("A private key", "PRIVATE KEY", #"-----BEGIN (?:[A-Z]+ )*PRIVATE KEY(?: BLOCK)?-----(?:\\n|\s*$|[A-Za-z0-9+/=]{20})"#),
        rule("An AWS key", "IA", #"\b((?:AKIA|ASIA)[0-9A-Z]{16})\b"#, real: true),
        rule("A GitHub token", "gh", #"\b(gh[pousr]_[A-Za-z0-9]{36,}|github_pat_[A-Za-z0-9_]{50,})"#, real: true),
        rule("A GitLab token", "glpat-", #"\b(glpat-[A-Za-z0-9_-]{20,})"#, real: true),
        rule("An AI service key", "sk-", #"(?<![A-Za-z0-9_-])(sk-(?:ant-|proj-|svcacct-|or-)?[A-Za-z0-9_-]{32,})"#, real: true),
        rule("A Google client secret", "GOCSPX-", #"(GOCSPX-[A-Za-z0-9_-]{20,})"#, real: true),
        rule("A Slack token", "xox", #"\b(xox[abprs]-[A-Za-z0-9-]{20,})"#, real: true),
        rule("A live Stripe key", "k_live_", #"\b([sr]k_live_[A-Za-z0-9]{16,})"#, real: true),
        rule("A SendGrid key", "SG.", #"\b(SG\.[A-Za-z0-9_-]{20,}\.[A-Za-z0-9_-]{30,})"#, real: true),
        rule("An npm token", "npm_", #"\b(npm_[A-Za-z0-9]{36})\b"#, real: true),
        rule("A Hugging Face token", "hf_", #"\b(hf_[A-Za-z0-9]{30,})\b"#, real: true),
        rule("A Telegram bot token", ":AA", #"\b(\d{8,10}:AA[A-Za-z0-9_-]{32,})"#, real: true),
        rule("A database address with its password", "://", #"\b(?:postgres(?:ql)?|mysql|mariadb|mongodb(?:\+srv)?|rediss?|amqps?)://[^\s:/@"'`]*:(?![^@]*(?:\$|<|\{|%s|\\\())([^\s@"'`/]{6,})@(?!localhost|127\.|0\.0\.0\.0|host\.|example\.|[a-z_-]+[:/"'`\s])[^\s"'`]+"#, real: false),
        rule("A Google API key", "AIza", #"\b(AIza[0-9A-Za-z_-]{35})"#, .look, real: true),
        rule("Something like a password", nil, #"(?i:password|passwd|secret|api_?key|access_?token|auth_?token|client_?key)[A-Za-z_]{0,12}["'\]]{0,2}\s{0,4}[:=]{1,2}\s{0,4}["'`]([^\s"'`]{12,200})["'`]"#, .look, real: true),
        rule("Something like a password", nil, #"^\+[ \t]*(?:export )?[A-Z0-9_]*(?:PASSWORD|SECRET|TOKEN|API_?KEY)[A-Z0-9_]*[ \t]*[=:][ \t]*([^\s"'`$<{]{12,200})\s*$"#, .look, real: true),
        rule("Middle dots between words", " \u{C2}\u{B7} ", " \u{C2}\u{B7} ", .style)]
    private static let credit = rule("An AI tool is named as author", nil, #"(?i)^(?:co-authored-by:.*(?:claude|codex|copilot|cursor|gemini|anthropic|openai)|.*generated with .{0,3}(?:claude|codex|cursor|copilot))"#, .style)

    /// Words that only stand for a password, and names of things, aren't one.
    static func isReal(_ v: String) -> Bool {
        let l = v.lowercased()
        guard !["example", "your", "xxx", "placeholder", "changeme", "dummy", "sample", "redacted", "process.env", "import.meta", "os.environ", "...", "${", "{{", "<", "1234567", "abcdef", "not-a-real", "fake"].contains(where: l.contains) else { return false }
        return Set(v).count >= 8 && v.contains(where: \.isNumber) && v.contains(where: \.isLetter) && !v.hasPrefix("/") && !v.hasPrefix("http") && !v.hasPrefix("@")
    }

    /// Your own details from Paperwork, compared on this Mac.
    static func own(_ details: Data? = FileManager.default.contents(atPath: home + "/Library/Application Support/Paperwork/details.json")) -> [Rule] {
        guard let d = details.flatMap({ (try? JSONSerialization.jsonObject(with: $0)) as? [String: Any] }) else { return [] }
        func text(_ k: String) -> String { (d[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        func spaced(_ digits: String) -> String { #"(?<!\d)"# + digits.map(String.init).joined(separator: #"[ .-]?"#) + #"(?!\d)"# }
        // The file is compared as single bytes, so other letters are left out.
        func plain(_ s: String) -> String { NSRegularExpression.escapedPattern(for: String(s.prefix { $0.isASCII && $0 != "\n" }.prefix(18)).trimmingCharacters(in: .whitespaces)) }
        var l: [Rule] = []
        let phone = String(text("phone").filter(\.isNumber).suffix(10)); if phone.count == 10 { l.append(rule("Your phone number", nil, spaced(phone))) }
        if text("pan").count == 10 { l.append(rule("Your PAN", nil, #"\b(?i:"# + plain(text("pan")) + #")\b"#)) }
        for m in text("bank").matches(of: #/\d{9,18}/#) { l.append(rule("Your bank account number", nil, spaced(String(m.0)))) }
        let street = plain(text("address")); if street.count >= 12 { l.append(rule("Your address", nil, "(?i:\(street))")) }
        return l
    }

    /// What each of these commits adds that matters. Nil when git couldn't tell.
    static func look(_ root: String, _ commits: [String], own: [Rule]) -> [String: [PushFinding]]? {
        var found: [String: [PushFinding]] = [:]
        for from in stride(from: 0, to: commits.count, by: 100) {
            let part = Array(commits[from..<min(from + 100, commits.count)])
            let ok: Bool = autoreleasepool {
                guard let r = PushReader.git(root, ["log", "--no-walk=unsorted", "--stdin", "-p", "-U0", "--raw", "--no-abbrev", "--no-renames", "--no-color", "--no-ext-diff", "--no-textconv", "--diff-merges=dense-combined", "--no-notes", "--no-show-signature", "--src-prefix=a/", "--dst-prefix=b/",
                                                    "--format=%x00commit %H%n%B%x00"], input: part.joined(separator: "\n") + "\n", seconds: 180), r.status == 0, !r.timedOut else { return false }
                let p = read(r.out, rules + own)
                guard p.seen == Set(part) else { return false }        // a commit that wasn't read wasn't checked
                found.merge(p.found) { $0 + $1 }
                return sizes(root, p.blobs, &found)
            }
            guard ok else { return nil }
            for c in part where found[c] == nil { found[c] = [] }
        }
        return found
    }

    /// GitHub refuses files over 100 MB, and a push of hundreds of MB fails at the end.
    private static func sizes(_ root: String, _ blobs: [String: (commit: String, file: String)], _ found: inout [String: [PushFinding]]) -> Bool {
        guard !blobs.isEmpty else { return true }
        guard let r = PushReader.git(root, ["cat-file", "--batch-check=%(objectname) %(objectsize)"], input: blobs.keys.joined(separator: "\n") + "\n", seconds: 60), r.status == 0 else { return false }
        for l in String(decoding: r.out, as: UTF8.self).split(separator: "\n") {
            let p = l.split(separator: " "); guard p.count == 2, let n = Double(p[1]), n > 50e6, let b = blobs[String(p[0])] else { continue }
            found[b.commit, default: []].append(PushFinding(what: "\(Int(n / 1e6)) MB", file: b.file, commit: b.commit, level: n > 100 * 1_048_576 ? .stop : .look))
        }
        return true
    }

    /// Goes through the output of `git log`. Every byte counts as one letter, so places in the text are places in the data.
    static func read(_ data: Data, _ rules: [Rule]) -> (found: [String: [PushFinding]], blobs: [String: (commit: String, file: String)], seen: Set<String>) {
        var found: [String: [PushFinding]] = [:], blobs: [String: (commit: String, file: String)] = [:], seen = Set<String>()
        guard let text = NSString(data: data, encoding: String.Encoding.isoLatin1.rawValue) else { return (found, blobs, seen) }
        let all = NSRange(location: 0, length: text.length), swift = text as String
        var hits: [(at: Int, rule: Rule)] = []
        for r in rules + [credit] where r.hint == nil || data.range(of: Data(r.hint!.unicodeScalars.map { UInt8($0.value) })) != nil {
            r.regex.enumerateMatches(in: swift, range: all) { m, _, _ in
                guard let m else { return }
                let g = m.numberOfRanges > 1 ? m.range(at: 1) : m.range
                if !r.real || isReal(text.substring(with: g)) { hits.append((g.location, r)) }
            }
        }
        hits.sort { $0.at < $1.at }
        data.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
            guard let base = b.baseAddress else { return }
            func has(_ at: Int, _ end: Int, _ s: StaticString) -> Bool { end - at >= s.utf8CodeUnitCount && memcmp(base + at, s.utf8Start, s.utf8CodeUnitCount) == 0 }
            func string(_ a: Int, _ z: Int) -> String { String(decoding: UnsafeRawBufferPointer(rebasing: b[a..<max(a, z)]), as: UTF8.self) }
            var at = 0, next = 0, commit = "", message = false, file = "", line = 0, marks = 0       // marks: how many signs are before each line, 0 outside of changes
            while at < b.count {
                let end = memchr(base + at, 10, b.count - at).map { base.distance(to: $0) } ?? b.count
                var counts = false, words = false
                if has(at, end, "\0commit ") { commit = string(at + 8, at + 48); seen.insert(commit); message = true; file = ""; marks = 0 }
                else if message { counts = true; words = true; if memchr(base + at, 0, end - at) != nil { message = false } }
                else if has(at, end, "@@") {
                    marks = 0; while at + marks < end, b[at + marks] == 64 { marks += 1 }; marks -= 1
                    line = Int(string(at, min(end, at + 200)).firstMatch(of: #/ \+(\d+)/#)?.1 ?? "1").map { $0 - 1 } ?? 0
                } else if marks > 0, end > at, [32, 43, 45, 92].contains(b[at]) {
                    let signs = b[at..<min(end, at + marks)]
                    if !signs.contains(45), !signs.contains(92) { line += 1; counts = signs.contains(43) }
                } else if has(at, end, "diff --") { marks = 0; file = "" }
                else if has(at, end, "+++ "), marks == 0 {
                    file = has(at, end, "+++ b/") ? string(at + 6, end).trimmingCharacters(in: .whitespaces) : ""
                    if isPrivate(file) { found[commit, default: []].append(PushFinding(what: "A private file", file: file, commit: commit)) }
                } else if has(at, end, ":"), marks == 0 {
                    let p = string(at, end).split(separator: "\t", maxSplits: 1), w = (p.first ?? "").split(separator: " "), n = (p.first ?? "").prefix { $0 == ":" }.count
                    if p.count == 2, w.count > 2 * n + 1, w[n] != "160000", !w[2 * n + 1].allSatisfy({ $0 == "0" }) { blobs[String(w[2 * n + 1])] = (commit, String(p[1])) }
                }
                while next < hits.count, hits[next].at < end || end == b.count {
                    let h = hits[next]; next += 1
                    guard counts, h.at >= at, words || h.rule.what != credit.what else { continue }
                    found[commit, default: []].append(PushFinding(what: h.rule.what, file: file, line: file.isEmpty ? nil : line, commit: commit, level: h.rule.level))
                }
                at = end + 1
            }
        }
        return (found, blobs, seen)
    }
    static func isPrivate(_ path: String) -> Bool { Changes.isPrivate(path) && ![".sample", ".template", ".dist", ".pub"].contains(where: path.lowercased().hasSuffix) }

    /// One line for the same thing in the same file, what matters most first.
    static func sum(_ commits: [String], _ known: [String: [PushFinding]]) -> [PushFinding] {
        var l: [PushFinding] = [], at: [String: Int] = [:]
        for f in commits.flatMap({ known[$0] ?? [] }) {
            let k = f.level == .style ? f.what : f.what + "\n" + f.file
            if let i = at[k] { l[i].times += 1 } else { at[k] = l.count; l.append(f) }
        }
        return l.enumerated().sorted { ($0.element.level.rawValue, $0.offset) < ($1.element.level.rawValue, $1.offset) }.map(\.element)
    }
}

// MARK: Pushing

enum Pusher {
    /// Exactly the commits that were checked, to the branch of the same name, and never over newer ones.
    static func arguments(_ u: Unpushed, dry: Bool = false) -> [String] { ["push", "--porcelain"] + (dry ? ["--dry-run", "--no-verify"] : []) + [u.remote ?? "", "\(u.head):refs/heads/\(u.branch)"] }

    /// Nil when it worked. Nobody is there to type a password, so git must not ask for one.
    static func run(_ u: Unpushed, dry: Bool = false) -> String? {
        guard u.remote != nil else { return "There is nowhere to push to" }
        let own = PushReader.settings(u.root), ssh = own["core.sshcommand"] ?? "ssh"
        let hooks = own["core.hookspath"].map { $0.hasPrefix("/") ? $0 : $0.hasPrefix("~") ? home + $0.dropFirst() : u.root + "/" + $0 } ?? u.root + "/.git/hooks"
        guard let r = PushReader.git(u.root, arguments(u, dry: dry), extra: ["GIT_TERMINAL_PROMPT": "0", "GIT_SSH_COMMAND": ssh + " -oBatchMode=yes", "GIT_ASKPASS": "/usr/bin/false", "SSH_ASKPASS": "/usr/bin/false"], seconds: 300) else { return "git couldn't be started" }
        guard r.status == 0, !r.timedOut else {
            return r.timedOut ? "It took longer than 5 minutes" : why(String(decoding: r.out, as: UTF8.self) + "\n" + String(decoding: r.err, as: UTF8.self), u.server, hook: FileManager.default.isExecutableFile(atPath: hooks + "/pre-push"))
        }
        if !dry, !u.follows { _ = PushReader.git(u.root, ["branch", "--set-upstream-to=\(u.remote!)/\(u.branch)", u.branch]) }
        return nil
    }

    static func why(_ text: String, _ server: String, hook: Bool = false) -> String {
        func has(_ l: String...) -> Bool { l.contains { text.range(of: $0, options: .caseInsensitive) != nil } }
        if has("GH013", "push protection", "secret scanning") { return "\(server) found a key or password in the commits" }
        if has("GH001", "file size limit", "larger than") { return "A file is too large for \(server)" }
        if has("GH006", "protected branch") { return "This branch is protected on \(server)" }
        if has("fetch first", "non-fast-forward", "stale info") { return "\(server) has newer commits, pull them first" }
        if has("Could not resolve host", "Could not resolve hostname", "Connection timed out", "Operation timed out", "Network is unreachable", "Failed to connect", "Connection refused", "Connection reset") { return "No connection to \(server)" }
        if has("Repository not found", "does not appear to be a git repository", "ERROR: Repository") { return "\(server) doesn't have this repository, or your login can't see it" }
        if has("Permission denied", "could not read Username", "Authentication failed", "terminal prompts disabled", "returned error: 403", "returned error: 401", "Host key verification failed") { return "\(server) didn't accept the login" }
        return hook ? "The project's own check before a push failed" : "The push didn't work, try it in Terminal"
    }
}

// MARK: On the Summary page

struct PushPlan {
    static let most = 5, lines = 6, line: CGFloat = 23, more = "g:more"
    let rows: [Unpushed], folded: Int, pushed: [Pushed], states: [String: PushState], failed: [String: String], opened: Set<String>, all: Bool

    init(_ list: [Unpushed], pushed: [Pushed], states: [String: PushState], failed: [String: String] = [:], opened: Set<String>, now: Date = Date()) {
        // What nobody has touched for a month waits behind one line.
        let new = Array(list.filter { now.timeIntervalSince($0.at) < 30 * 86400 }.prefix(Self.most)), rest = list.filter { u in !new.contains { $0.id == u.id } }
        all = opened.contains(Self.more)
        rows = all ? new + rest : new; folded = rest.count
        self.pushed = pushed.filter { p in !list.contains { $0.id == p.id } }; self.states = states; self.failed = failed; self.opened = opened
    }
    var isEmpty: Bool { rows.isEmpty && folded == 0 && pushed.isEmpty }
    static func id(_ u: Unpushed) -> String { "g:" + u.root }
    func isOpen(_ u: Unpushed) -> Bool { opened.contains(Self.id(u)) }
    func findings(_ u: Unpushed) -> [PushFinding] { if case .ready(let l)? = states[u.root] { return l }; return [] }
    func stops(_ u: Unpushed) -> [PushFinding] { findings(u).filter { $0.level == .stop } }
    private func count(_ n: Int) -> Int { min(n, Self.lines) + (n > Self.lines ? 1 : 0) }
    func height(_ u: Unpushed) -> CGFloat {
        guard isOpen(u) else { return Metrics.row }
        return Metrics.row + CGFloat(count(findings(u).count) + count(u.commits.count) + (u.open > 0 ? 1 : 0) + (stops(u).isEmpty || u.behind > 0 ? 0 : 1)) * Self.line + 8
    }
    var height: CGFloat { isEmpty ? 0 : Metrics.header + rows.map(height).reduce(0, +) + CGFloat(pushed.count + (folded > 0 ? 1 : 0)) * Metrics.oneLine }
}

struct PushView: View {
    let plan: PushPlan, selected: String?
    @ObservedObject var model: BoardModel

    var body: some View {
        Header(text: "Not pushed yet").help("Commits that are only on this Mac. They are checked here for keys, passwords and your own details before you push them.")
        card {
            ForEach(Array(plan.rows.enumerated()), id: \.element.id) { i, u in row(u).overlay(alignment: .top) { if i > 0 { divider } }.id(PushPlan.id(u)) }
            if plan.folded > 0 {
                Hover(picked: selected == PushPlan.more, action: { model.toggle(PushPlan.more) }) {
                    HStack(spacing: Metrics.iconGap) { chevron(plan.all); Text(plan.all ? "Show fewer" : "\(plan.folded) more\(plan.rows.isEmpty ? ", untouched for a month" : "")"); Spacer() }
                        .font(.system(size: 12)).foregroundStyle(Ink.quiet).padding(.horizontal, 12).frame(height: Metrics.oneLine)
                }
                .overlay(alignment: .top) { if !plan.rows.isEmpty { divider } }.id(PushPlan.more)
            }
            ForEach(Array(plan.pushed.enumerated()), id: \.element.id) { i, p in
                HStack(spacing: Metrics.iconGap) {
                    Image(systemName: "checkmark").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Ink.good).frame(width: 16)
                    Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                    Text("Pushed \(plural(p.count, "commit"))").font(.system(size: 12)).foregroundStyle(Ink.normal)
                    Spacer(minLength: 8)
                    if let u = p.page { LineButton(name: "Open \(p.server)", key: "", help: u.absoluteString, picked: false) { model.openPage(u) } }
                }
                .lineLimit(1).padding(.leading, 12).padding(.trailing, 7).frame(height: Metrics.oneLine).overlay(alignment: .top) { if i > 0 || !plan.rows.isEmpty || plan.folded > 0 { divider } }
            }
        }
    }

    private func row(_ u: Unpushed) -> some View {
        let open = plan.isOpen(u), id = PushPlan.id(u), stops = plan.stops(u), n = u.commits.count
        var second = u.commits[0].title, color = Ink.quiet
        if let why = plan.failed[u.root] { second = why; color = SessionState.needsYou.color } else if let f = stops.first { second = f.text + (stops.count > 1 ? ", and \(stops.count - 1) more" : ""); color = SessionState.needsYou.color }
        return VStack(spacing: 0) {
            Hover(picked: selected == id, action: { model.toggle(id) }) {
                HStack(spacing: Metrics.iconGap) {
                    chevron(open)
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(u.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong).layoutPriority(1)
                            Text(u.isNew && u.remote != nil ? "\(u.branch), a new branch" : u.branch).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                        }
                        Text(second).font(.system(size: 12)).foregroundStyle(color)
                    }
                    Spacer(minLength: 12)
                    VStack(alignment: .trailing, spacing: 2.5) {
                        Text(plural(n, "commit")).font(.system(size: 11.5)).foregroundStyle(Ink.normal)
                        Text(shortTime(Date().timeIntervalSince(u.at))).font(.system(size: 11)).foregroundStyle(Ink.quiet)
                    }
                    .fixedSize()
                    Color.clear.frame(width: 118)
                }
                .lineLimit(1).monospacedDigit().padding(.leading, 12).frame(height: Metrics.row)
            }
            .help(second).accessibilityLabel("\(u.name), \(plural(n, "commit")) not pushed. \(second)")
            .overlay(alignment: .trailing) { button(u, stops: stops, picked: selected == id).padding(.trailing, 7) }
            if open { details(u, stops: stops) }
        }
    }

    @ViewBuilder private func button(_ u: Unpushed, stops: [PushFinding], picked: Bool) -> some View {
        if u.remote == nil { quiet("Only on this Mac") }
        else if plan.states[u.root] == .pushing { quiet("Pushing") }
        else if u.behind > 0 { quiet("\(u.server) has \(u.behind) newer") }
        else if plan.states[u.root] == nil || plan.states[u.root] == .checking { quiet("Checking") }
        else if !stops.isEmpty { if !plan.isOpen(u) { LineButton(name: "Look first", key: "P", help: "Something in these commits should stay on this Mac", picked: picked) { model.toggle(PushPlan.id(u)) } } }
        else { ask(u, plan.failed[u.root] == nil ? "Push" : "Try again", picked) }
    }
    private func quiet(_ t: String) -> some View { Text(t).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).padding(.trailing, 5).allowsHitTesting(false) }
    private func ask(_ u: Unpushed, _ name: String, _ picked: Bool) -> some View {
        let asks = model.askStop == PushPlan.id(u)
        return LineButton(name: asks ? "Push \(plural(u.commits.count, "commit"))?" : name, key: "P", help: "To \(u.branch) on \(u.server)", picked: picked) { model.push(u) }
    }

    @ViewBuilder private func details(_ u: Unpushed, stops: [PushFinding]) -> some View {
        let found = plan.findings(u)
        ForEach(Array(found.prefix(PushPlan.lines).enumerated()), id: \.offset) { _, f in
            let stop = f.level == .stop
            Button { if !f.file.isEmpty { model.openLine(u.root + "/" + f.file, f.line) } } label: {
                HStack(spacing: 6) {
                    Image(systemName: stop ? "exclamationmark.triangle.fill" : "info.circle").font(.system(size: 9.5)).foregroundStyle(stop ? SessionState.needsYou.color : Ink.quiet).frame(width: 13)
                    Text(f.text).foregroundStyle(stop ? SessionState.needsYou.color : Ink.normal)
                    Spacer(minLength: 12)
                    if f.level != .style { Text("commit " + f.commit.prefix(7)).font(.system(size: 11)).foregroundStyle(Ink.quiet) }
                }
                .contentShape(Rectangle()).line()
            }
            .buttonStyle(.plain).help(f.file.isEmpty ? f.text : "\(f.file), added in commit \(f.commit.prefix(7)). It may be gone from the file by now, but it is still in the commit.")
        }
        if found.count > PushPlan.lines { Text("\(found.count - PushPlan.lines) more to look at").foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).line() }
        ForEach(Array(u.commits.prefix(PushPlan.lines)), id: \.hash) { c in
            HStack(spacing: 12) { Text(c.title).foregroundStyle(Ink.normal); Spacer(minLength: 0); Text(shortTime(Date().timeIntervalSince(c.at))).font(.system(size: 11)).foregroundStyle(Ink.quiet).monospacedDigit() }.line()
        }
        if u.commits.count > PushPlan.lines { Text("\(u.commits.count - PushPlan.lines) older").foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).line() }
        if u.open > 0 { Text("\(plural(u.open, "file")) changed and not committed").foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).line() }
        if !stops.isEmpty, u.behind == 0 { HStack { Spacer(); ask(u, "Push anyway", false) }.padding(.trailing, 7).frame(height: PushPlan.line) }
        Color.clear.frame(height: 8)
    }
}

private extension View {
    /// A line under an open row.
    func line() -> some View { font(.system(size: 12)).lineLimit(1).padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: PushPlan.line) }
}
