import AppKit
import SwiftUI

/// Everything about the profile: what is where, what doesn't agree, and what is being written.
@MainActor final class ProfileModel: ObservableObject {
    struct Saved: Codable, Equatable {
        var paths = ProfilePaths(), leftOut: [String] = [], fine: [String] = [], drafts: [WriteUp] = []
        var unpublished: [String: Changed] = [:]        // by repository
        var gone: [String]?                             // removed here, and still to be removed on LinkedIn by hand
        var right: [String: Date]?                      // when the words about a project were fine, by its name
        var told: [String: Told]?                       // how much of a change you have seen
    }
    struct Told: Codable, Equatable { var since: Date, commits: Int }
    /// What was changed from here in a repository, and in which files. Other changes in it are left alone.
    struct Changed: Codable, Equatable { var what: [String] = [], files: Set<String> = [] }
    struct Publish: Identifiable, Equatable { var repo: String, name: String, files: [String], message: String, behind: Bool, ahead: Int, others = 0; var id: String { repo } }
    enum Pick: Equatable { case draft(UUID), mismatch(String), remove(String), removed(String) }
    /// What removing a project does beyond the lists: the repositories on GitHub it changes, by path, and files that still name it.
    struct Reach: Equatable { var repos: [String: String] = [:], mentions: [String] = [] }

    @Published var saved = Saved() { didSet { if saved != oldValue, !isSample { Files.write("profile.json", saved) } } }
    @Published var places: [Place] = []
    @Published var allMismatches: [Mismatch] = []
    @Published var allFresh: [Places.Repo] = []
    @Published var allOutdated: [Outdated] = []
    @Published var publish: [Publish] = []
    @Published var pick: Pick? { didSet { if pick != oldValue { showsBefore = false } } }
    @Published var shownPlace: String? { didSet { if preview != nil, let p = places.first(where: { $0.id == shownPlace }), Self.canPreview(p), preview != p.id { preview = p.id } } }
    @Published var preview: String?                     // the place that is shown as it looks, instead of the lists
    var keep: (String) -> Void = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }
    @Published var showsBefore = false                  // without the change that is open
    @Published var writing: [String: Date] = [:]        // by repository
    @Published var working = ""                         // what is being done to files
    @Published var note: Note?
    @Published var canUndo = false
    @Published var asksPublish: Publish?
    @Published var removeFrom: Set<String> = []         // the places that are chosen
    @Published var reach: Reach?
    var isSample = false, isSeen: () -> Bool = { false }        // the page is in front of someone
    private var l0: [Place] = []
    private var running: [String: Process] = [:], backup: [(path: String, old: Data?, new: Data?)] = [], kept: Saved?, noteTimer: Timer?, looks = false, again = false, freshAt = Date.distantPast, freshFor: Saved?

    var mismatches: [Mismatch] { allMismatches.filter { !saved.fine.contains($0.id) } }
    var drafts: [WriteUp] { saved.drafts.filter { $0.applied == nil } }
    var toPaste: [WriteUp] { saved.drafts.filter { $0.applied != nil && $0.toPaste } }
    var fresh: [Places.Repo] { let d = Set(saved.drafts.map(\.repo)); return allFresh.filter { !saved.leftOut.contains($0.path) && !d.contains($0.path) } }
    /// On the profile, and changed a lot since.
    var outdated: [Outdated] { allOutdated.filter { o in (saved.right?[bare(o.name)]).map { $0 <= o.since } ?? true && !drafts.contains { $0.repo == o.id } } }
    var gone: [String] { saved.gone ?? [] }
    /// Next to Profile in the side bar.
    var waiting: Int { mismatches.count + drafts.count + toPaste.count + gone.count + publish.count + outdated.count }
    var needs: [Model.Need] {
        var l: [Model.Need] = []
        if !toPaste.isEmpty { l.append(.init(text: "\(toPaste.count == 1 ? toPaste[0].name + " is" : "\(toPaste.count) texts are") ready to paste on LinkedIn", page: "profile", from: .today)) }
        if !gone.isEmpty { l.append(.init(text: "\(gone.count == 1 ? gone[0] + " has" : "\(gone.count) projects have") to be removed on LinkedIn", page: "profile", from: .today)) }
        for p in publish { l.append(.init(text: "\(p.name) changes aren't published", page: "profile", from: .today)) }
        // Once, and again when it is twice as much.
        let o = outdated.filter { o in saved.told?[bare(o.name)].map { $0.since != o.since || o.commits >= $0.commits * 2 } ?? true }
        if let a = o.first { l.append(.init(text: "\(o.count == 1 ? a.name + " has" : "\(o.count) projects have") changed a lot since you wrote about \(o.count == 1 ? "it" : "them")", page: "profile", from: .today, title: "\(o.count == 1 ? a.name + " has" : "\(o.count) projects have") changed a lot", detail: o.count == 1 ? a.about : o.map(\.name).joined(separator: ", "))) }
        return l
    }
    /// Seeing the page is enough.
    func looked() {
        guard !isSample else { return }
        var t = saved.told ?? [:]
        for o in outdated where t[bare(o.name)].map({ $0.since != o.since || o.commits >= $0.commits * 2 }) ?? true { t[bare(o.name)] = .init(since: o.since, commits: o.commits) }
        if t != saved.told ?? [:] { saved.told = t }
    }

    func load() { saved = Files.read("profile.json", Saved.self) ?? Saved() }

    /// Looks at every place again.
    func look() {
        guard !isSample else { return }
        if looks { again = true; return }
        looks = true
        let p = saved.paths, right = saved.right, waiting = saved.unpublished, key = Saved(paths: p, right: right), known = Date().timeIntervalSince(freshAt) < 600 && freshFor == key && l0 == places ? (allFresh, allOutdated) : nil     // asking every repository takes a while
        DispatchQueue.global(qos: .userInitiated).async {
            let l = Places.read(p), m = Places.mismatches(l, p), (f, o) = known ?? (Places.fresh(p, places: l), Outdated.all(p, places: l, right: right ?? [:])), u = waiting.compactMap { Self.state($0.key, $0.value) }.sorted { $0.name < $1.name }
            DispatchQueue.main.async { [self] in
                looks = false; if known == nil { freshAt = Date(); freshFor = key }
                l0 = l; if places != l { places = l }; if allMismatches != m { allMismatches = m }; if allFresh != f { allFresh = f }; if allOutdated != o { allOutdated = o }; if publish != u { publish = u }
                if isSeen() { looked() }
                for r in waiting.keys where !u.contains(where: { $0.repo == r }) { saved.unpublished[r] = nil }     // it was published in another way
                if again { again = false; look() }
            }
        }
    }

    // MARK: Writing

    var icons: [String] {
        let t = (try? String(contentsOfFile: full(saved.paths.portfolio) + "/src/components/Icon.jsx", encoding: .utf8)) ?? ""
        let l = t.matches(of: #/(?m)^  (\w+):\s*(?:\n\s*)?'/#).map { String($0.1) }.filter { !["github", "linkedin", "email", "download", "arrowDown", "arrowLeft", "arrowUpRight", "mapPin", "send", "phone", "hashnode", "heart"].contains($0) }
        return l.isEmpty ? ["package"] : l
    }
    func write(_ r: Places.Repo) { let l = places, icons = icons; write(r.path) { Writer.write(r, places: l, icons: icons, started: $0) } }
    func update(_ o: Outdated) { let l = places; write(o.id) { Writer.update(o, places: l, started: $0) } }
    private func write(_ path: String, _ ask: @escaping (@escaping (Process) -> Void) -> Writer.Answer) {
        guard writing[path] == nil, !isSample else { return }
        writing[path] = Date()
        DispatchQueue.global(qos: .userInitiated).async {
            let a = ask { p in DispatchQueue.main.async { self.running[path] = p; if self.writing[path] == nil { p.terminate() } } }
            DispatchQueue.main.async { [self] in
                let stopped = writing[path] == nil
                writing[path] = nil; running[path] = nil
                if stopped { return }
                switch a {
                case .done(let w): saved.drafts.append(w); pick = .draft(w.id); shownPlace = nil; if !w.unproven.isEmpty { tell("Check \(w.unproven.joined(separator: ", ")): not in the project's own files", problem: true) }
                case .failed(let why): tell(why, problem: true)
                }
            }
        }
    }
    func stop(_ repo: String) { writing[repo] = nil; running[repo]?.terminate() }
    func leaveOut(_ repo: String) { saved.leftOut.append(repo) }
    /// Its words are fine. It comes back when it has changed a lot again.
    func isRight(_ name: String, at: Date = .whole) { saved.right = (saved.right ?? [:]).merging([bare(name): at]) { max($0, $1) } }
    func edit(_ id: UUID, _ f: (inout WriteUp) -> Void) { if let i = saved.drafts.firstIndex(where: { $0.id == id }) { f(&saved.drafts[i]) } }
    func discard(_ id: UUID) { saved.drafts.removeAll { $0.id == id }; if pick == .draft(id) { pick = nil } }
    /// A project that is in one place already, found again by its name.
    func repo(named n: String) -> Places.Repo? {
        guard let r = Places.folder(n, places: places, repos: Places.repos(saved.paths)) else { return nil }
        let t = Git.line(r, ["log", "--all", "--no-merges", "--format=%at"]).split(separator: "\n").compactMap { Double($0) }
        guard let a = t.min(), let b = t.max() else { return nil }
        return .init(path: r, name: n, commits: t.count, first: Day(Date(timeIntervalSince1970: a)), last: Day(Date(timeIntervalSince1970: b)), about: Places.about(r))
    }

    // MARK: What doesn't agree

    /// What to put where, for a project that is missing in one place. Made from the portfolio, so nothing new is claimed.
    func fromPortfolio(_ project: String, to place: Place) -> (WriteUp, String)? {
        guard let m = places.first(where: { $0.kind == .portfolio }), let j = (try? JSONSerialization.jsonObject(with: Data(m.text.utf8))) as? [String: Any],
              let i = (j["items"] as? [[String: Any]])?.first(where: { same($0["title"] as? String ?? "", project) }) else { return nil }
        var w = WriteUp(); w.name = i["title"] as? String ?? project; w.kicker = i["kicker"] as? String ?? ""; w.about = i["description"] as? String ?? ""
        w.points = i["points"] as? [String] ?? []; w.stack = i["stack"] as? [String] ?? []; w.link = i["repository"] as? String ?? ""; w.showsLink = !w.link.isEmpty
        w.line = w.about; w.post = w.about + "\n\n" + w.points.map { "• " + $0 }.joined(separator: "\n"); w.skills = w.stack
        w.dates = repo(named: w.name).map { $0.first.month == $0.last.month ? $0.last.month : "\($0.first.month) – \($0.last.month)" } ?? ""
        return Insert.new(w, place).map { (w, $0) }
    }
    func fix(_ m: Mismatch) {
        switch m.fix {
        case .addTo(let id, let project):
            guard let p = places.first(where: { $0.id == id }), let (w, t) = fromPortfolio(project, to: p) else { return tell("That place has changed. Look again", problem: true) }
            apply([(p, t)], done: "Added \(w.name) to \(p.name)", what: "added \(w.name.lowercased())") { [self] in
                if p.kind == .linkedin { var w = w; w.applied = .whole; w.toPaste = true; saved.drafts.append(w) }
            }
        case .writeUp(let name):
            if let d = drafts.first(where: { same($0.name, name) }) { pick = .draft(d.id); return }
            guard let r = repo(named: name) else { return tell("There is no project folder called \(name)", problem: true) }
            write(r)
        case .rebuild(let id): if let p = places.first(where: { $0.id == id }) { apply([(p, p.text)], done: "Made the PDF of your \(p.name) resume", what: "updated \(p.name.lowercased()) resume") }
        case .none: break
        }
        pick = nil
    }
    func isFine(_ m: Mismatch) { saved.fine.append(m.id); if pick == .mismatch(m.id) { pick = nil } }

    // MARK: Changing files

    func approve(_ id: UUID) {
        guard let w = saved.drafts.first(where: { $0.id == id }) else { return }
        let l = places.filter { w.places.contains($0.id) }
        guard !l.isEmpty else { return tell("Choose where it goes first", problem: true) }
        for p in l { if let why = w.problem(p.kind, at: p.id) { shownPlace = p.id; return tell("\(p.name): \(why.lowercased())", problem: true) } }
        let new = l.compactMap { p in Insert.new(w, p).map { (p, $0) } }
        guard new.count == l.count else { let bad = l.first { p in !new.contains { $0.0.id == p.id } }!; shownPlace = bad.id; return tell(w.update == nil ? "Couldn't find the projects in \(bad.name)" : "Couldn't change \(w.name) in \(bad.name). Change that file by hand", problem: true) }
        let places = l.count == 1 ? l[0].name : count(l.count, "place")
        apply(new, done: w.update == nil ? "Added \(w.name) to \(places)" : "Updated \(w.name) in \(places)", what: "\(w.update == nil ? "added" : "updated") \(w.name.lowercased())", longer: w.update == nil ? "Choose a project it replaces" : "Make its points shorter") { [self] in
            let paste = l.contains { $0.kind == .linkedin && (w.update == nil || $0.shows(w.name) == true) }
            if paste { for i in saved.drafts.indices where same(saved.drafts[i].name, w.name) { saved.drafts[i].toPaste = false } }      // only the newest words
            edit(id) { $0.applied = .whole; $0.toPaste = paste }; pick = nil
            if let u = w.update { isRight(w.name, at: u.at) }
        }
    }

    /// Writes the files. Resumes are built first, and nothing is changed when one of them doesn't work out.
    private func apply(_ new: [(Place, String)], done: String, what: String, publish out: Bool = false, longer: String = "Choose a project it replaces", then: @escaping () -> Void = {}) {
        guard working.isEmpty else { return }
        working = new.contains { $0.0.kind == .resume } ? "Building your resume" : "Saving"
        let paths = saved.paths
        DispatchQueue.global(qos: .userInitiated).async {
            var files: [(String, Data)] = [], problem: String?
            for (p, t) in new {
                // Someone else may have changed it since it was read.
                guard (try? String(contentsOfFile: p.path, encoding: .utf8)) == p.text else { problem = "\(p.name) was changed just now. Try again"; break }
                if t != p.text { files.append((p.path, Data(t.utf8))) }
                guard p.kind == .resume else { continue }
                let pdf = String(p.path.dropLast(4)) + ".pdf"
                switch Resume.build(t, name: (p.path as NSString).lastPathComponent) {
                case .failure(let e): problem = "\(p.name) resume: \(e.text)"
                case .success(let d):
                    if let old = Resume.pages(at: pdf), let n = Resume.pages(d), n > old { problem = "That makes your \(p.name) resume \(n) pages long. \(longer)"; break }
                    files += [(pdf, d)] + Places.copies(of: pdf, paths).map { ($0, d) }
                }
                if problem != nil { break }
            }
            if problem == nil { problem = Self.write(files) { b in DispatchQueue.main.async { self.backup = b } } }
            let repos = Dictionary(grouping: files.map(\.0)) { Git.root($0) ?? "" }.filter { !$0.key.isEmpty && Git.link($0.key) != nil }
            DispatchQueue.main.async { [self] in
                working = ""
                if let problem { look(); return tell(problem, problem: true) }
                let earlier = Set(saved.unpublished.keys); kept = saved; then()
                for (r, l) in repos {
                    if what.hasPrefix("removed "), let i = saved.unpublished[r]?.what.firstIndex(of: "added " + what.dropFirst(8)) { saved.unpublished[r]!.what.remove(at: i) }       // nobody saw it
                    else if saved.unpublished[r]?.what.contains(what) != true { saved.unpublished[r, default: .init()].what.append(what) }
                    saved.unpublished[r, default: .init()].files.formUnion(l.map { String($0.dropFirst(r.count + 1)) })
                }
                if out, !repos.isEmpty { return send(repos.keys.sorted(), earlier, done) }
                canUndo = true; tell(done, undo: true); look()
            }
        }
    }
    // MARK: Removing

    /// Shows what goes when a project is removed from one place, or from all of them. Nothing changes yet.
    func askRemove(_ name: String, from id: String? = nil) {
        removeFrom = id.map { [$0] } ?? Set(places.filter { $0.shows(name) != nil && !Remove.isOnly(name, $0) }.map(\.id))
        shownPlace = id; pick = .remove(name); findReach()
    }
    func toggleRemove(_ id: String) { if removeFrom.remove(id) == nil { removeFrom.insert(id) }; shownPlace = id; findReach() }
    private func findReach() {
        guard !isSample, case .remove(let name) = pick else { return }
        let ids = removeFrom, l = places.filter { ids.contains($0.id) && $0.shows(name) != nil }, p = saved.paths
        reach = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let files = l.flatMap { x in [x.path] + (x.kind == .resume ? [String(x.path.dropLast(4)) + ".pdf"].flatMap { [$0] + Places.copies(of: $0, p) } : []) }
            let repos = Set(files.compactMap(Git.root)).compactMap { r in Git.link(r).map { (r, Self.name(r, $0)) } }, r = Reach(repos: Dictionary(uniqueKeysWithValues: repos), mentions: Remove.mentions(name, l, p))
            DispatchQueue.main.async { [self] in if pick == .remove(name), removeFrom == ids { reach = r } }
        }
    }
    /// Takes it out of the chosen places. With `publish` it also goes to GitHub, after what is newer there was fetched.
    func remove(publish out: Bool) {
        guard case .remove(let name) = pick, working.isEmpty, let reach else { return }
        let l = places.filter { removeFrom.contains($0.id) && $0.shows(name) != nil }
        guard !l.isEmpty else { return tell("Choose where to remove it first", problem: true) }
        if let p = l.first(where: { Remove.isOnly(name, $0) }) { shownPlace = p.id; return tell("\(p.name): it's the only project there", problem: true) }
        let new = l.compactMap { p in Remove.new(name, p).map { (p, $0) } }
        guard new.count == l.count else { let bad = l.first { p in !new.contains { $0.0.id == p.id } }!; shownPlace = bad.id; return tell("Couldn't find where \(name) ends in \(bad.name). Change that file by hand", problem: true) }
        let go = { [self] in
            apply(new, done: "Removed \(name) from \(l.count == 1 ? l[0].name : count(l.count, "place"))", what: "removed \(name.lowercased())", publish: out) { [self] in
                if l.contains(where: { $0.kind == .linkedin && $0.shows(name) == true }) {
                    if let i = saved.drafts.firstIndex(where: { $0.toPaste && same($0.name, name) }) { saved.drafts[i].toPaste = false } else if !gone.contains(name) { saved.gone = gone + [name] }     // it may never have been pasted
                }
                // It was on purpose, so it isn't something that doesn't agree.
                let main = l.contains { $0.kind == .portfolio }
                let fine = main ? places.filter { $0.shows(name) == true && !l.contains($0) }.map { "extra|\($0.id)|" } : l.filter { [.linkedin, .github].contains($0.kind) }.map { "missing|\($0.id)|" }
                saved.fine += fine.map { $0 + bare(name) }.filter { !saved.fine.contains($0) }
                pick = reach.mentions.isEmpty ? nil : .removed(name)
            }
        }
        guard out, !reach.repos.isEmpty else { return go() }
        working = "Checking GitHub"
        DispatchQueue.global(qos: .userInitiated).async {
            let why = reach.repos.keys.sorted().lazy.compactMap(Self.catchUp).first
            DispatchQueue.main.async { [self] in working = ""; if let why { tell(why, problem: true); look() } else { go() } }
        }
    }
    /// Takes in what is newer on GitHub, when that is possible without touching anything of yours.
    nonisolated private static func catchUp(_ repo: String) -> String? {
        guard Git.run(repo, ["fetch", "--quiet"], seconds: 60).ok else { return "Couldn't reach GitHub, so nothing was changed" }
        guard (Int(Git.line(repo, ["rev-list", "--count", "HEAD..@{u}"])) ?? 0) > 0 else { return nil }
        return Git.run(repo, ["merge", "--ff-only", "--quiet", "@{u}"]).ok ? nil : "GitHub has newer changes that don't go together with yours. Pull them first"
    }
    /// Publishes what was just changed. A repository with more in it than that is asked about first.
    private func send(_ repos: [String], _ earlier: Set<String>, _ done: String) {
        working = "Publishing"
        let changed = saved.unpublished
        DispatchQueue.global(qos: .userInitiated).async {
            var sent: [String] = [], ask: Publish?, why: String?
            for r in repos {
                guard let p = Self.state(r, changed[r] ?? .init()) else { continue }
                if p.ahead > 0 || earlier.contains(r) { ask = ask ?? p } else if let w = Self.push(p) { why = "\(done). \(p.name): \(w.prefix(1).lowercased() + w.dropFirst())" } else { sent.append(r) }
            }
            DispatchQueue.main.async { [self] in
                working = ""; for r in sent { saved.unpublished[r] = nil }
                if sent.isEmpty { canUndo = true } else { backup = []; canUndo = false }
                if let why { tell(why, problem: true) } else { tell(sent.isEmpty ? done : done + " and published it", undo: sent.isEmpty) }
                asksPublish = ask; look()
            }
        }
    }
    func removedThere(_ name: String) { saved.gone = gone.filter { $0 != name } }
    /// The list of projects of the person on LinkedIn, found in the other places.
    var linkedInPage: URL {
        let who = places.lazy.compactMap { $0.text.firstMatch(of: #/linkedin\.com/in/([\w%-]+)/#) }.first.map { String($0.1) } ?? "me"
        return URL(string: "https://www.linkedin.com/in/\(who)/details/projects/")!
    }

    /// All of them or none.
    nonisolated private static func write(_ files: [(String, Data)], _ kept: ([(path: String, old: Data?, new: Data?)]) -> Void) -> String? {
        let fm = FileManager.default, stamp = "\(Day.today) \(Int(Date().timeIntervalSince1970))"
        var done: [(path: String, old: Data?, new: Data?)] = []
        for (i, (path, d)) in files.enumerated() {
            let old = fm.contents(atPath: path)
            if let old { Files.write("backups/\(stamp)/\(i) \((path as NSString).lastPathComponent)", data: old) }
            guard (try? d.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else {
                for f in done { if let o = f.old { try? o.write(to: URL(fileURLWithPath: f.path), options: .atomic) } else { try? fm.removeItem(atPath: f.path) } }
                return "Couldn't write \((path as NSString).lastPathComponent)"
            }
            done.append((path, old, d))
        }
        kept(done)
        return nil
    }
    func undo() {
        let fm = FileManager.default
        guard backup.allSatisfy({ fm.contents(atPath: $0.path) == $0.new }) else { backup = []; canUndo = false; return tell("Those files were changed since. The old ones are in Paperwork's backups", problem: true) }
        for b in backup { if let o = b.old { try? o.write(to: URL(fileURLWithPath: b.path), options: .atomic) } else { try? fm.removeItem(atPath: b.path) } }
        if let k = kept {
            if let d = k.drafts.first(where: { d in d.applied == nil && saved.drafts.first { $0.id == d.id }?.applied != nil }) { pick = .draft(d.id) }
            saved = k
        }
        if case .removed = pick { pick = nil }
        backup = []; canUndo = false; kept = nil; tell("Put everything back"); look()
    }

    // MARK: LinkedIn

    func copy(_ s: String, _ what: String) { keep(s); tell("Copied the \(what)") }
    func pasted(_ id: UUID) { edit(id) { $0.toPaste = false } }

    // MARK: Publishing

    /// Nil when there is nothing to publish.
    nonisolated static func state(_ repo: String, _ c: Changed) -> Publish? {
        guard let link = Git.link(repo) else { return nil }
        let what = c.what, all = Git.run(repo, ["status", "--porcelain", "--untracked-files=no"]).out.split(separator: "\n").map { String($0.dropFirst(3)).trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
        let files = all.filter(c.files.contains), ahead = Int(Git.line(repo, ["rev-list", "--count", "@{u}..HEAD"])) ?? 0, behind = Int(Git.line(repo, ["rev-list", "--count", "HEAD..@{u}"])) ?? 0
        guard !files.isEmpty || ahead > 0 else { return nil }
        // "added a, b and removed c"
        let short = what.enumerated().map { i, w in i > 0 && w.prefix { $0 != " " } == what[i - 1].prefix { $0 != " " } ? String(w.drop { $0 != " " }.dropFirst()) : w }
        let many = short.count > 1 ? short.dropLast().joined(separator: ", ") + " and " + short.last! : short.first ?? "updated profile"
        return .init(repo: repo, name: name(repo, link), files: files, message: many, behind: behind > 0, ahead: ahead, others: all.count - files.count)
    }
    nonisolated private static func name(_ repo: String, _ link: String) -> String { (repo as NSString).lastPathComponent == (link as NSString).pathComponents.dropLast().last ? "GitHub profile" : (repo as NSString).lastPathComponent.capitalized }
    /// Commits and pushes. A site is built first, so a broken one never goes out.
    func publish(_ p: Publish) {
        guard working.isEmpty else { return }
        working = "Publishing \(p.name)"
        DispatchQueue.global(qos: .userInitiated).async {
            let why = Self.push(p)
            DispatchQueue.main.async { [self] in
                working = ""
                if let why { tell(why, problem: true) } else { saved.unpublished[p.repo] = nil; backup = []; canUndo = false; tell("Published \(p.name)") }
                look()
            }
        }
    }
    nonisolated static func push(_ p: Publish) -> String? {
        let fm = FileManager.default
        guard Git.run(p.repo, ["fetch", "--quiet"], seconds: 60).ok else { return "Couldn't reach GitHub" }
        if (Int(Git.line(p.repo, ["rev-list", "--count", "HEAD..@{u}"])) ?? 0) > 0 { return "GitHub has newer changes. Pull them first" }
        if fm.fileExists(atPath: p.repo + "/package.json"), fm.fileExists(atPath: p.repo + "/node_modules"), let npm = Tool.path("npm") {
            guard let r = Tool.run(npm, ["run", "build", "--if-present"], folder: p.repo, seconds: 240), r.status == 0 else { return "The site doesn't build, so nothing was published" }
        }
        if !p.files.isEmpty {
            guard Git.run(p.repo, ["add", "--"] + p.files).ok, Git.run(p.repo, ["commit", "-m", p.message, "--"] + p.files).ok else { return "Couldn't commit the changes" }
        }
        return Git.run(p.repo, ["push"], seconds: 120).ok ? nil : "Couldn't push. The commit is made, so you can try again"
    }

    // MARK: Notes

    func tell(_ s: String, problem: Bool = false, undo: Bool = false) {
        note = Note(text: s, canUndo: undo, isProblem: problem); noteTimer?.invalidate()
        noteTimer = .scheduledTimer(withTimeInterval: undo ? 14 : 7, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.note = nil } }
    }
}

/// Makes a PDF from a resume in LaTeX.
enum Resume {
    struct Problem: Error { var text: String }
    static func pages(_ d: Data) -> Int? { CGDataProvider(data: d as CFData).flatMap(CGPDFDocument.init)?.numberOfPages }
    static func pages(at path: String) -> Int? { FileManager.default.contents(atPath: path).flatMap(pages) }

    static func build(_ text: String, name: String) -> Result<Data, Problem> {
        guard let t = Tool.path("tectonic") else { return .failure(.init(text: "needs tectonic (brew install tectonic)")) }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("paperwork-resume-" + UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: dir) }
        guard (try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)) != nil, (try? text.write(to: dir.appendingPathComponent(name), atomically: true, encoding: .utf8)) != nil,
              let r = Tool.run(t, ["--untrusted", "--chatter", "minimal", name], folder: dir.path, seconds: 180) else { return .failure(.init(text: "couldn't be built")) }
        let pdf = dir.appendingPathComponent((name as NSString).deletingPathExtension + ".pdf")
        guard r.status == 0, let d = try? Data(contentsOf: pdf) else {
            let l = String(decoding: r.err, as: UTF8.self).split(separator: "\n").first { $0.hasPrefix("error:") }
            return .failure(.init(text: l.map { String($0.dropFirst(7)).trimmingCharacters(in: .whitespaces) } ?? "couldn't be built"))
        }
        return .success(d)
    }
}
