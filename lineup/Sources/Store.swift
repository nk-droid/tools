import Foundation

/// A task as it was handed over. It never changes, so a task can be put together again from it.
struct Request: Codable {
    var id: String
    var title: String
    var text: String
    var folder: String
    var provider: Provider
    var added: Date
    var attached = false
    var permission: Permission?
    var tonight: Bool?
}

/// The data folder. Every task has a folder of its own in `tasks`. The command line only
/// ever adds a finished folder to `inbox`, and only the app writes everywhere else, so the
/// two can't get in each other's way.
struct Place {
    let root: String
    /// Somewhere else for tests, so they never touch the real list.
    static let override = ProcessInfo.processInfo.environment["LINEUP_HOME"].flatMap { $0.isEmpty ? nil : $0 }
    static var standard: Place { Place(root: override ?? home + "/Library/Application Support/Lineup") }

    var tasks: String { root + "/tasks" }
    var inbox: String { root + "/inbox" }
    var damaged: String { root + "/damaged" }
    var settings: String { root + "/settings.json" }
    var commandPath: String { root + "/command-path" }
    func folder(_ id: String) -> String { tasks + "/" + id }
    func file(_ id: String, _ name: String) -> String { folder(id) + "/" + name }
    func attachments(_ id: String) -> String { file(id, "files") }
    func output(_ j: Job) -> String { file(j.id, "run-\(j.runs).jsonl") }
    func errors(_ j: Job) -> String { file(j.id, "run-\(j.runs).err") }
    func pid(_ j: Job) -> String { file(j.id, "run-\(j.runs).pid") }

    func create() throws {
        for d in [root, tasks, inbox] { try fm.createDirectory(atPath: d, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]) }
    }

    /// One app at a time for each data folder. The lock goes away with the process, however it ends.
    func lock() -> FileHandle? {
        let fd = open(root + "/lock", O_RDWR | O_CREAT | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return nil }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        return flock(fd, LOCK_EX | LOCK_NB) == 0 ? h : nil
    }

    // MARK: Saving

    /// Either the old file or the whole new one is there, even if the power goes off halfway.
    static func write(_ data: Data, to path: String) throws {
        let temp = (path as NSString).deletingLastPathComponent + "/.\((path as NSString).lastPathComponent).\(getpid()).\(UInt32.random(in: 0 ... .max))"
        let fd = open(temp, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o600)
        guard fd >= 0 else { throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: path]) }
        let h = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
        do { try h.write(contentsOf: data); fsync(fd); try h.close() } catch { unlink(temp); throw error }
        guard rename(temp, path) == 0 else { unlink(temp); throw CocoaError(.fileWriteUnknown, userInfo: [NSFilePathErrorKey: path]) }
    }
    private static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; e.dateEncodingStrategy = .millisecondsSince1970; return e }()
    private static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .millisecondsSince1970; return d }()
    static func save<T: Encodable>(_ x: T, _ path: String) throws { try write(encoder.encode(x), to: path) }
    static func load<T: Decodable>(_ t: T.Type, _ path: String) -> T? { fm.contents(atPath: path).flatMap { try? decoder.decode(t, from: $0) } }

    func save(_ j: Job) throws { try Self.save(j, file(j.id, "task.json")) }
    func save(_ s: Settings) throws { try Self.save(s, settings) }

    // MARK: Loading

    struct Loaded { var jobs: [Job] = [], settings = Settings(), damaged = 0 }

    /// Reads everything. A file that can't be read is copied away, and the rest is kept.
    func load(copyDamaged: Bool = true) -> Loaded {
        var out = Loaded()
        if fm.fileExists(atPath: settings) {
            if let s = Self.load(Settings.self, settings) { out.settings = s } else { if copyDamaged { keepCopy(settings, as: "settings") }; out.damaged += 1 }
        }
        for id in names(tasks) {
            let task = file(id, "task.json")
            if let j = Self.load(Job.self, task), j.id == id { out.jobs.append(j); continue }
            let broken = fm.fileExists(atPath: task)
            if broken { if copyDamaged { keepCopy(task, as: id) }; out.damaged += 1 }
            guard let r = Self.load(Request.self, file(id, "request.json")), r.id == id else {
                if copyDamaged, !broken, names(folder(id)).isEmpty { try? fm.removeItem(atPath: folder(id)) }
                continue
            }
            var j = Self.job(r)
            if broken { j.state = .needsYou; j.problem = .interrupted; j.note = "Lineup's file for this task was damaged, so it doesn't know how far it got" }
            out.jobs.append(j)
        }
        // Tasks that were just taken in have no place yet.
        var last = out.jobs.map(\.order).max() ?? 0
        for i in out.jobs.indices.sorted(by: { out.jobs[$0].added < out.jobs[$1].added }) where out.jobs[i].order == 0 { last += 1; out.jobs[i].order = last }
        return out
    }

    /// Clears away what a crash left behind. Only for the app that holds the lock.
    func tidy(_ jobs: [Job], now: Date = Date()) {
        func hidden(_ dir: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasPrefix(".") }.map { "\(dir)/\($0)" } }
        func age(_ p: String) -> Double { now.timeIntervalSince((try? fm.attributesOfItem(atPath: p))?[.modificationDate] as? Date ?? now) }
        for p in hidden(tasks) + hidden(inbox).filter({ age($0) > 3600 }) + names(tasks).flatMap({ hidden(folder($0)) }) { try? fm.removeItem(atPath: p) }
        // The programs keep their own history, so the raw output of finished tasks isn't needed for long.
        for j in jobs where j.state == .done && now.timeIntervalSince(j.finished ?? now) > 86400 {
            for n in names(folder(j.id)) where n.hasPrefix("run-") { try? fm.removeItem(atPath: file(j.id, n)) }
        }
    }
    func remove(_ id: String) {
        let gone = "\(tasks)/.gone-\(id)"
        rename(folder(id), gone); try? fm.removeItem(atPath: gone)
    }

    private func keepCopy(_ path: String, as name: String) {
        try? fm.createDirectory(atPath: damaged, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let to = "\(damaged)/\(name)-\(Int(Date().timeIntervalSince1970)).json"
        try? fm.copyItem(atPath: path, toPath: to)
    }
    /// The names in a folder, without hidden ones, which are still being written.
    func names(_ dir: String) -> [String] { ((try? fm.contentsOfDirectory(atPath: dir)) ?? []).filter { !$0.hasPrefix(".") }.sorted() }

    static func job(_ r: Request) -> Job {
        var j = Job(id: r.id, title: r.title, text: r.text, folder: r.folder)
        j.provider = r.provider; j.added = r.added; j.attached = r.attached; j.permission = r.permission ?? .careful; j.tonight = r.tonight ?? false
        return j
    }

    // MARK: Adding

    static func newID() -> String { UUID().uuidString.lowercased() }

    /// Puts a new task into `inbox` or `tasks`. It shows up there all at once or not at all.
    func drop(_ r: Request, attach: String? = nil, in dir: String) throws {
        try create()
        let temp = "\(dir)/.\(r.id)"
        do {
            try fm.createDirectory(atPath: temp, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            if let attach { try Self.copy(attach, to: temp + "/files") }
            try Self.save(r, temp + "/request.json")
            guard rename(temp, "\(dir)/\(r.id)") == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch { try? fm.removeItem(atPath: temp); throw error }
    }

    /// Moves what the command line dropped into the list.
    func takeInbox() -> [Job] {
        names(inbox).compactMap { id -> Job? in
            guard UUID(uuidString: id) != nil, let r = Self.load(Request.self, "\(inbox)/\(id)/request.json"), r.id == id else {
                // Not something the command line wrote. Out of the way, but not thrown away.
                try? fm.createDirectory(atPath: damaged, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
                rename("\(inbox)/\(id)", "\(damaged)/inbox-\(Int(Date().timeIntervalSince1970))-\(id)")
                return nil
            }
            guard rename("\(inbox)/\(id)", folder(id)) == 0 else { return nil }
            return Self.job(r)
        }.sorted { ($0.added, $0.id) < ($1.added, $1.id) }
    }

    struct TooMuch: LocalizedError { var errorDescription: String? { "The attached folder is too big. Lineup takes up to 200 MB and 2,000 files." } }

    /// Copies files and folders. Links are left out, because they could lead anywhere.
    static func copy(_ from: String, to: String) throws {
        var bytes = 0, count = 0
        func go(_ a: String, _ b: String) throws {
            try fm.createDirectory(atPath: b, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
            for n in try fm.contentsOfDirectory(atPath: a) {
                let at = try fm.attributesOfItem(atPath: "\(a)/\(n)")
                switch at[.type] as? FileAttributeType {
                case .typeDirectory?: try go("\(a)/\(n)", "\(b)/\(n)")
                case .typeRegular?:
                    bytes += (at[.size] as? NSNumber)?.intValue ?? 0; count += 1
                    guard bytes <= 200 << 20, count <= 2000 else { throw TooMuch() }
                    try fm.copyItem(atPath: "\(a)/\(n)", toPath: "\(b)/\(n)")
                default: break
                }
            }
        }
        try go(from, to)
    }

    /// Every mention of the attached folder, with the path of the copy instead. A longer name that only starts the same is left alone.
    static func replace(_ path: String, with new: String, in text: String) -> String {
        guard path.count > 1 else { return text }
        let p = NSRegularExpression.escapedPattern(for: path) + #"(?![A-Za-z0-9_-]|\.[A-Za-z0-9])"#
        return text.replacingOccurrences(of: p, with: NSRegularExpression.escapedTemplate(for: new), options: .regularExpression)
    }
}

let fm = FileManager.default
