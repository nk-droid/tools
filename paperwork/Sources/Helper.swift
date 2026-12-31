import Foundation

/// The other end of the Chrome extension. Chrome starts this program and passes messages to it, so no port is open and no other page or extension can ask.
enum Helper {
    static let name = "local.paperwork", id = "hllcladmnjffkifikngngflldgdgjmlp"
    static var chrome: String { ProcessInfo.processInfo.environment["PAPERWORK_CHROME"] ?? home + "/Library/Application Support/Google/Chrome" }
    static var manifest: String { chrome + "/NativeMessagingHosts/\(name).json" }
    static var extensionFolder: URL { Files.url("Chrome helper") }

    // MARK: Setting it up

    static var isConnected: Bool {
        guard let d = FileManager.default.contents(atPath: manifest), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let p = j["path"] as? String else { return false }
        return FileManager.default.isExecutableFile(atPath: p)
    }
    /// Copies the extension to a place where it stays, and tells Chrome which program to start.
    @discardableResult static func connect(program: String, from: URL) -> Bool {
        guard copy(from), let d = try? JSONSerialization.data(withJSONObject: ["name": name, "description": "Fills in job applications with what is in Paperwork", "path": program, "type": "stdio", "allowed_origins": ["chrome-extension://\(id)/"]], options: [.prettyPrinted, .withoutEscapingSlashes]) else { return false }
        try? FileManager.default.createDirectory(atPath: (manifest as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        return (try? d.write(to: URL(fileURLWithPath: manifest), options: .atomic)) != nil
    }
    static func disconnect() { try? FileManager.default.removeItem(atPath: manifest) }
    /// Also after an update of the app.
    @discardableResult static func copy(_ from: URL) -> Bool {
        let fm = FileManager.default
        guard let l = try? fm.contentsOfDirectory(atPath: from.path), l.contains("manifest.json") else { return false }
        for n in l { guard let d = fm.contents(atPath: from.appendingPathComponent(n).path) else { return false }; if fm.contents(atPath: extensionFolder.appendingPathComponent(n).path) != d, !Files.write("Chrome helper/" + n, data: d) { return false } }
        return true
    }
    /// The people Chrome is used by, with the folders of their profiles.
    static func profiles() -> [(folder: String, name: String)] {
        guard let d = FileManager.default.contents(atPath: chrome + "/Local State"), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any], let c = (j["profile"] as? [String: Any])?["info_cache"] as? [String: [String: Any]] else { return [] }
        return c.map { k, v in let n = v["name"] as? String ?? k, m = v["user_name"] as? String ?? ""; return (k, m.isEmpty ? n : "\(n) (\(m))") }.sorted { $0.1.lowercased() < $1.1.lowercased() }
    }

    // MARK: What it tells the app

    struct Event: Codable, Equatable { var kind: String, job: String, url = "", questions: [Question] = [] }
    static let changed = Notification.Name("local.paperwork.jobs")
    static func leave(_ e: Event) { Files.write("jobs/events/\(Int(Date().timeIntervalSince1970 * 1000)) \(UUID().uuidString.prefix(8)).json", e); DistributedNotificationCenter.default().postNotificationName(changed, object: nil, deliverImmediately: true) }
    static func events() -> [Event] {
        let f = Files.url("jobs/events"), fm = FileManager.default
        return ((try? fm.contentsOfDirectory(atPath: f.path)) ?? []).filter { $0.hasSuffix(".json") }.sorted().compactMap { n in
            defer { try? fm.removeItem(at: f.appendingPathComponent(n)) }
            return fm.contents(atPath: f.appendingPathComponent(n).path).flatMap { try? Files.decoder.decode(Event.self, from: $0) }
        }
    }

    // MARK: Messages

    struct Field: Codable { var key: String, label: String, kind: Question.Kind, options: [String]?, required: Bool? }
    struct Asks: Codable { var type: String, url: String?, title: String?, job: String?, fields: [Field]? }
    struct Reply: Codable {
        struct Item: Codable, Equatable { var id: String, company: String, title: String }
        struct Value: Codable, Equatable { var key: String, value: String }
        struct File: Codable { var key: String, name: String, data: String }
        struct Left: Codable, Equatable { var key: String, label: String, why: String }
        var ok = true, problem: String?, jobs: [Item]?, job: String?, values: [Value]?, files: [File]?, left: [Left]?
    }

    static func answer(_ m: Asks, now: Date = Date()) -> Reply {
        let tracks = Files.read("jobs/tracks.json", [String: Track].self) ?? [:]
        let ready = tracks.compactMap { id, t in t.application != nil && t.stage == .open ? t.job.map { (id, $0, t) } : nil }.sorted { ($0.1.company, $0.0) < ($1.1.company, $1.0) }
        switch m.type {
        case "hello": return Reply(jobs: ready.map { .init(id: $0.0, company: $0.1.company, title: $0.1.title) }, job: match(m.url ?? "", m.title ?? "", ready, now: now) ?? "")
        case "sent":
            guard let id = m.job, tracks[id]?.application != nil else { return Reply(ok: false, problem: "That job isn't in Paperwork any more") }
            leave(Event(kind: "sent", job: id)); return Reply()
        case "fill":
            guard let id = m.job, let t = tracks[id], let a = t.application, let j = t.job else { return Reply(ok: false, problem: "That job isn't in Paperwork any more") }
            guard !Link.isByHand(m.url ?? "") else { return Reply(ok: false, problem: "This site doesn't allow helpers. Copy the answers from Paperwork") }
            return fill(m, id, a, j, Files.read("jobs/about.json", About.self) ?? About())
        default: return Reply(ok: false, problem: "Reload the Paperwork extension in Chrome")
        }
    }
    /// The job this form is for: by its number, by the company in the address, or the one that was opened just now.
    private static func match(_ url: String, _ title: String, _ l: [(String, Job, Track)], now: Date) -> String? {
        if let x = l.first(where: { Link.same(url, $0.1, form: $0.2.application?.form ?? "") }) { return x.0 }
        let o = Files.read("jobs/opened.json", [String: String].self), at = o?["at"].flatMap(Double.init) ?? 0, last = now.timeIntervalSince1970 - at < 3 * 3600 ? o?["job"] : nil
        let page = plain(url.components(separatedBy: "?")[0] + " " + title), named = l.filter { let c = plain($0.1.company); return c.count > 2 && page.contains(c) }
        if named.count == 1 { return named[0].0 }
        if let last, named.isEmpty || named.contains(where: { $0.0 == last }), l.contains(where: { $0.0 == last }) { return last }
        return nil
    }
    private static func fill(_ m: Asks, _ id: String, _ a: Application, _ j: Job, _ me: About) -> Reply {
        var r = Reply(values: [], files: [], left: []), new: [Question] = []
        for f in m.fields ?? [] {
            let q = Question(f.label, f.kind, options: f.options ?? [], required: f.required ?? false), found = Answers.find(q, me, a)
            switch found {
            case .value("resume", "file"):
                if let d = try? Data(contentsOf: JobWriter.url(a, a.pdf)), d.count < 600_000 { r.files!.append(.init(key: f.key, name: a.pdf, data: d.base64EncodedString())) } else { r.left!.append(.init(key: f.key, label: f.label, why: "Add your resume yourself")) }
            case .value("letter", "file"): r.files!.append(.init(key: f.key, name: JobWriter.fileName(me, j) + "_Letter.pdf", data: LetterPage.pdf(JobWriter.letter(a, j, me), me).base64EncodedString()))
            case .value(let v, let from):
                r.values!.append(.init(key: f.key, value: from == "the letter" ? JobWriter.letter(a, j, me) : v))
                if !["your details", "the letter"].contains(from) { new.append(q) }
            case .you(let why): r.left!.append(.init(key: f.key, label: f.label, why: why)); if !Answers.isSensitive(f.label), !Answers.isConsent(f.label) { new.append(q) }
            case .new: r.left!.append(.init(key: f.key, label: f.label, why: q.required ? "Needs an answer" : "Not needed")); if q.kind != .file { new.append(q) }
            }
        }
        leave(Event(kind: "questions", job: id, url: m.url ?? "", questions: new))
        return r
    }

    /// Chrome sends the length in 4 bytes, and then the message.
    static func run(_ input: FileHandle = .standardInput, _ output: FileHandle = .standardOutput) {
        func take(_ n: Int) -> Data? { var d = Data(); while d.count < n { guard let x = try? input.read(upToCount: n - d.count), !x.isEmpty else { return nil }; d += x }; return d }
        while let h = take(4) {
            let n = Int(h.enumerated().reduce(UInt32(0)) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) })
            guard n < 4_000_000, let d = take(n) else { return }
            let r = (try? JSONDecoder().decode(Asks.self, from: d)).map { answer($0) } ?? Reply(ok: false, problem: "Reload the Paperwork extension in Chrome")
            guard let out = try? JSONEncoder().encode(r) else { return }
            var size = UInt32(out.count).littleEndian
            try? output.write(contentsOf: Data(bytes: &size, count: 4) + out)
        }
    }
}
