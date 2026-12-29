import Foundation

/// Old copies of a project, or build folders that can be made again.
struct Leftover: Codable, Identifiable {
    enum Kind: String, Codable { case copies, builds }
    var kind: Kind, project: String, paths: [String]
    var bytes: Double          // what deleting it would really free
    var lastUsed: Date
    var id: String { "l:\(kind.rawValue):\(project):\(paths[0])" }
    var detail: String {
        let n = paths.count, names = Set(paths.map { ($0 as NSString).lastPathComponent }).sorted()
        return kind == .copies ? "\(n) old \(n == 1 ? "copy" : "copies")" : names.count < 4 ? names.joined(separator: ", ") : "\(n) build folders"
    }
}
/// Something that looked old but holds work that exists nowhere else.
struct Kept: Codable { var project: String, path: String, why: String }

struct Moved: Codable {
    var project: String, bytes: Double, at: Date, items: [Pair]
    struct Pair: Codable { var from: String, to: String }
}

/// Folders that a tool makes again, and the file it makes them from. Without that file beside it, a folder is left alone.
let rebuilt: [String: [String]] = [
    "node_modules": ["package.json"], ".next": ["package.json"], ".nuxt": ["package.json"], ".turbo": ["package.json"], ".parcel-cache": ["package.json"],
    ".venv": ["pyproject.toml", "requirements.txt", "uv.lock", "Pipfile"], "venv": ["pyproject.toml", "requirements.txt", "Pipfile"],
    "target": ["Cargo.toml", "pom.xml"], "Pods": ["Podfile"], "build": ["build.gradle", "build.gradle.kts"],
    ".gradle": ["settings.gradle", "settings.gradle.kts"], ".dart_tool": ["pubspec.yaml"]]

/// Files git ignores that nobody would miss. Anything else that git ignores is compared with the main copy.
func isGenerated(_ path: String) -> Bool {
    let n = (path as NSString).lastPathComponent
    return rebuilt[n] != nil || ["dist", "out", "coverage", "__pycache__", ".cache", ".pytest_cache", ".mypy_cache", ".ruff_cache", ".hypothesis", ".wrangler", ".vite", ".svelte-kit",
                                 ".DS_Store", ".eslintcache", "test-results", "playwright-report", "next-env.d.ts"].contains(n)
        || [".tsbuildinfo", ".pyc", ".log", ".egg-info"].contains { n.hasSuffix($0) }
}

enum Cleaner {
    static let copyDays = 3.0, buildDays = 14.0
    static var timed: ((String, Double) -> Void)?        // for --dump
    private static func time<T>(_ what: @autoclosure () -> String, _ work: () -> T) -> T {
        guard let timed else { return work() }
        let t = Date(), r = work(); timed(what(), Date().timeIntervalSince(t)); return r
    }

    /// Runs git without changing anything. Nil when it fails, so that a failure never looks like "no changes".
    static func git(_ dir: String, _ args: [String]) -> String? {
        let p = Process(), out = Pipe()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/git"); p.arguments = ["-C", dir, "--no-optional-locks"] + args
        p.standardInput = FileHandle.nullDevice; p.standardOutput = out; p.standardError = FileHandle.nullDevice
        guard (try? p.run()) != nil else { return nil }
        let stop = DispatchWorkItem { if p.isRunning { p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + 60, execute: stop)
        let data = (try? out.fileHandleForReading.readToEnd()) ?? Data()
        p.waitUntilExit(); stop.cancel()
        return p.terminationReason == .exit && p.terminationStatus == 0 ? String(decoding: data, as: UTF8.self) : nil
    }

    static func changed(_ path: String) -> Double { var s = stat(); return lstat(path, &s) == 0 ? Double(s.st_mtimespec.tv_sec) : 0 }
    static func isLink(_ path: String) -> Bool { var s = stat(); return lstat(path, &s) == 0 && s.st_mode & S_IFMT == S_IFLNK }

    /// Whether `path` is in use: a session or a running program works in it, or runs from it.
    static func inUse(_ path: String, _ busy: [String]) -> Bool { busy.contains { $0 == path || $0.hasPrefix(path + "/") } }

    enum Verdict { case fine(project: String, lastUsed: Date), keep(project: String, why: String), notACopy }

    /// Whether an extra working copy that git made can go. Its commits stay in the main copy, so only what isn't committed counts.
    static func judge(copy path: String, busy: [String], now: Date = Date()) -> Verdict {
        // The copy points at its record in the main copy, and the record points back.
        func line(_ file: String) -> String? { (try? String(contentsOfFile: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) }
        func full(_ p: String, in dir: String) -> String { URL(fileURLWithPath: p, relativeTo: URL(fileURLWithPath: dir, isDirectory: true)).standardizedFileURL.path }
        guard let link = line(path + "/.git"), link.hasPrefix("gitdir: ") else { return .notACopy }
        let admin = full(String(link.dropFirst(8)), in: path)
        guard admin.contains("/worktrees/"), let back = line(admin + "/gitdir"), let up = line(admin + "/commondir"),
              full(back, in: admin) == full(path + "/.git", in: "/") else { return .notACopy }
        let common = full(up, in: admin)
        let main = (common as NSString).deletingLastPathComponent, project = (main as NSString).lastPathComponent, fm = FileManager.default
        func keep(_ why: String) -> Verdict { .keep(project: project, why: why) }
        if inUse(path, busy) { return keep("in use") }
        let used = max(changed(admin + "/logs/HEAD"), changed(admin + "/HEAD"))
        if now.timeIntervalSince1970 - used < copyDays * 86400 { return keep("used in the last \(Int(copyDays)) days") }
        if fm.fileExists(atPath: admin + "/locked") { return keep("locked in git") }
        if ["MERGE_HEAD", "rebase-merge", "rebase-apply", "CHERRY_PICK_HEAD", "REVERT_HEAD", "BISECT_LOG", "modules"].contains(where: { fm.fileExists(atPath: "\(admin)/\($0)") }) { return keep("git is in the middle of something") }
        guard let refs = git(path, ["for-each-ref", "--contains", "HEAD", "--count=1"]) else { return keep("git can't read it") }
        if refs.isEmpty { return keep("has commits that are on no branch") }
        guard let status = git(path, ["status", "--porcelain", "-z", "--ignored", "--untracked-files=normal"]) else { return keep("git can't read it") }
        let lines = status.split(separator: "\0").map(String.init)
        if lines.contains(where: { !$0.hasPrefix("!! ") }) { return keep("has changes that aren't committed") }
        for l in lines {
            let rel = String(l.dropFirst(3)), name = rel.hasSuffix("/") ? String(rel.dropLast()) : rel
            if isGenerated(name) || isLink("\(path)/\(name)") || same("\(path)/\(name)", "\(main)/\(name)") { continue }
            return keep("\(name) isn't in git or in the main copy")
        }
        return .fine(project: project, lastUsed: Date(timeIntervalSince1970: used))
    }

    /// Whether everything in `a` is in `b` too, with the same content.
    static func same(_ a: String, _ b: String) -> Bool {
        let fm = FileManager.default
        var dir: ObjCBool = false
        guard fm.fileExists(atPath: a, isDirectory: &dir) else { return false }
        if !dir.boolValue { return fm.contentsEqual(atPath: a, andPath: b) }
        guard let e = fm.enumerator(atPath: a) else { return false }
        var n = 0
        while let f = e.nextObject() as? String {
            if isGenerated(f) { e.skipDescendants(); continue }
            guard e.fileAttributes?[.type] as? FileAttributeType != .typeDirectory else { continue }
            n += 1
            if n > 5000 || !fm.contentsEqual(atPath: "\(a)/\(f)", andPath: "\(b)/\(f)") { return false }
        }
        return true
    }

    /// Whether a build folder can go: it can be made again, git doesn't track anything in it, and its project has been quiet.
    static func judge(build path: String, project root: String, newest: Double, busy: [String], now: Date = Date()) -> Bool {
        let parent = (path as NSString).deletingLastPathComponent, name = (path as NSString).lastPathComponent, fm = FileManager.default
        guard let from = rebuilt[name], !isLink(path), from.contains(where: { fm.fileExists(atPath: "\(parent)/\($0)") }),
              now.timeIntervalSince1970 - newest >= buildDays * 86400, !inUse(root, busy) else { return false }
        guard fm.fileExists(atPath: root + "/.git") else { return true }
        return git(parent, ["ls-files", "--", name])?.isEmpty == true
    }

    private static func skipped(_ name: String) -> Bool { rebuilt[name] != nil || name == ".git" || name == "__pycache__" }

    /// The project a folder belongs to: its git folder, or without git, the first folder up that isn't just "frontend" or "backend".
    static func project(of dir: String) -> String {
        let r = SessionStore.root(dir)
        guard r == dir, !FileManager.default.fileExists(atPath: r + "/.git") else { return r }
        var d = dir
        while ["frontend", "backend", "client", "server", "web", "app", "apps", "api", "packages", "src"].contains((d as NSString).lastPathComponent.lowercased()) {
            let up = (d as NSString).deletingLastPathComponent
            if up == home || (up as NSString).deletingLastPathComponent == home { break }      // that one holds all projects
            d = up
        }
        return d
    }

    /// The newest file in a project, leaving out what tools write. Stops at the first one after `recent`.
    static func newest(_ root: String, recent: Double = .infinity) -> Double {
        var out = changed(root + "/.git/logs/HEAD")
        var paths: [UnsafeMutablePointer<CChar>?] = [strdup(root), nil]
        defer { free(paths[0]) }
        guard out <= recent, let f = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return out }
        defer { fts_close(f) }
        while out <= recent, let e = fts_read(f) {
            let kind = Int32(e.pointee.fts_info)
            guard e.pointee.fts_level > 0, kind == FTS_D || kind == FTS_F, let path = e.pointee.fts_path else { continue }
            let name = path + (Int(e.pointee.fts_pathlen) - Int(e.pointee.fts_namelen))
            if kind == FTS_D { if skipped(String(cString: name)) { fts_set(f, e, FTS_SKIP) } }
            else if let s = e.pointee.fts_statp, strcmp(name, ".DS_Store") != 0 { out = max(out, Double(s.pointee.st_mtimespec.tv_sec)) }
        }
        return out
    }

    /// Finds extra working copies and build folders by name alone, without following links.
    /// Projects are near the top, and a folder with more than 100 folders in it holds data, so it goes 8 levels deep and takes the first 100.
    static func search(_ top: String) -> (copies: [String], builds: [String]) {
        var todo = [(top, 0)], copies: [String] = [], builds: [String] = []
        while let (dir, depth) = todo.popLast() {
            guard let d = opendir(dir) else { continue }
            defer { closedir(d) }
            var inside = 0
            while inside < 100, let e = readdir(d) {
                let isDir = e.pointee.d_type == DT_DIR
                guard isDir || e.pointee.d_type == DT_REG else { continue }
                let named = { withUnsafePointer(to: &e.pointee.d_name) { $0.withMemoryRebound(to: CChar.self, capacity: 1024) { String(cString: $0) } } }
                if !isDir { if e.pointee.d_namlen == 4, named() == ".git" { copies.append(dir) }; continue }
                let name = named()
                if name == "." || name == ".." { continue }
                inside += 1
                if !skipped(name) { if depth < 8, !isGenerated(name) { todo.append(("\(dir)/\(name)", depth + 1)) } }
                else if let from = rebuilt[name], from.contains(where: { FileManager.default.fileExists(atPath: "\(dir)/\($0)") }) { builds.append("\(dir)/\(name)") }
            }
        }
        return (copies.sorted(), builds.sorted())
    }

    /// What deleting a folder would free. Package tools share files between copies, and a shared file frees nothing.
    static func frees(_ path: String) -> Double {
        var paths: [UnsafeMutablePointer<CChar>?] = [strdup(path), nil], sum = 0.0
        defer { free(paths[0]) }
        guard let f = fts_open(&paths, FTS_PHYSICAL | FTS_NOCHDIR | FTS_XDEV, nil) else { return 0 }
        defer { fts_close(f) }
        var list = attrlist(bitmapcount: UInt16(ATTR_BIT_MAP_COUNT), reserved: 0, commonattr: 0, volattr: 0, dirattr: 0, fileattr: 0, forkattr: UInt32(ATTR_CMNEXT_PRIVATESIZE))
        var out = [UInt8](repeating: 0, count: 32)
        while let e = fts_read(f) {
            guard Int32(e.pointee.fts_info) == FTS_F, let s = e.pointee.fts_statp, s.pointee.st_nlink == 1 else { continue }
            if getattrlist(e.pointee.fts_accpath, &list, &out, out.count, UInt32(FSOPT_ATTR_CMN_EXTENDED | FSOPT_NOFOLLOW)) == 0 {
                sum += Double(out.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 4, as: Int64.self) })
            } else { sum += Double(s.pointee.st_blocks) * 512 }
        }
        return sum
    }

    /// Looks through the folders projects live in. Changes nothing.
    static func look(in tops: [String], busy: [String], now: Date = Date()) -> (found: [Leftover], kept: [Kept]) {
        let all = tops.map { t in time("search \(t)") { search(t) } }, copies = all.flatMap(\.copies), builds = all.flatMap(\.builds)
        var found: [String: Leftover] = [:], kept: [Kept] = []
        func add(_ kind: Leftover.Kind, _ project: String, _ root: String, _ path: String, _ used: Date) {
            let b = time("size \(path)") { frees(path) }, key = "\(kind)\(root)"
            var l = found[key] ?? Leftover(kind: kind, project: project, paths: [], bytes: 0, lastUsed: used)
            l.paths.append(path); l.bytes += b; l.lastUsed = max(l.lastUsed, used)
            found[key] = l
        }
        for c in copies {
            switch time("copy \(c)", { judge(copy: c, busy: busy, now: now) }) {
            case .fine(let project, let used): add(.copies, project, project, c, used)
            case .keep(let project, let why): kept.append(Kept(project: project, path: c, why: why))
            case .notACopy: break
            }
        }
        var roots: [String: Double] = [:]
        for b in builds where !copies.contains(where: { b.hasPrefix($0 + "/") }) {
            let root = project(of: (b as NSString).deletingLastPathComponent)
            let last = roots[root] ?? time("newest \(root)") { newest(root, recent: now.timeIntervalSince1970 - buildDays * 86400) }
            roots[root] = last
            if judge(build: b, project: root, newest: last, busy: busy, now: now) { add(.builds, (root as NSString).lastPathComponent, root, b, Date(timeIntervalSince1970: last)) }
        }
        return (found.values.filter { $0.bytes >= 2e7 }.sorted { $0.bytes > $1.bytes }, kept)
    }

    /// Moves a group to the Trash. Each folder is checked again first, because the list can be hours old.
    static func trash(_ l: Leftover, busy: [String], now: Date = Date()) -> (moved: Moved, left: Int) {
        var m = Moved(project: l.project, bytes: 0, at: now, items: [])
        var last: [String: Double] = [:]
        for p in l.paths where FileManager.default.fileExists(atPath: p) {
            if l.kind == .copies { guard case .fine = judge(copy: p, busy: busy, now: now) else { continue } }
            else {
                let root = project(of: (p as NSString).deletingLastPathComponent)
                let t = last[root] ?? newest(root, recent: now.timeIntervalSince1970 - buildDays * 86400); last[root] = t
                guard judge(build: p, project: root, newest: t, busy: busy, now: now) else { continue }
            }
            let b = frees(p)
            var to: NSURL?
            guard (try? FileManager.default.trashItem(at: URL(fileURLWithPath: p), resultingItemURL: &to)) != nil, let to = to?.path else { continue }
            m.items.append(.init(from: p, to: to)); m.bytes += b
        }
        return (m, l.paths.count - m.items.count)
    }

    /// Puts folders back where they were. Returns the ones that couldn't be: not in the Trash any more, or something new is in their place.
    static func putBack(_ m: Moved) -> [Moved.Pair] {
        m.items.filter { i in
            guard !FileManager.default.fileExists(atPath: i.from) else { return true }
            return (try? FileManager.default.moveItem(atPath: i.to, toPath: i.from)) == nil
        }
    }
}
