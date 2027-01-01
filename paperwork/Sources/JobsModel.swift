import AppKit
import SwiftUI

/// Jobs that were found, what became of them, and what is being written.
@MainActor final class JobsModel: ObservableObject {
    struct Last: Codable, Equatable { var searched: Date?, new = 0, read = 0, problems: [String] = [], prepared: [String: Int] = [:], auto: Set<String> = [], fresh: Set<String>?, alone: Date?, told: Date?, sort: [String: String]?, only: Int?, within: [String: Int]? }
    enum Work: Equatable { case search, read(Int), add }

    @Published var rules = JobRules() { didSet { if rules != oldValue { save("rules.json", rules) } } }
    @Published var about = About() { didSet { if about != oldValue { save("about.json", about) } } }
    @Published var tracks: [String: Track] = [:] { didSet { if tracks != oldValue { save("tracks.json", tracks); arrange() } } }
    @Published var last = Last() { didSet { if last != oldValue { save("last.json", last) } } }
    @Published private(set) var inbox: [Job] = []
    @Published private(set) var shelves: [Shelf: [Job]] = [:]
    @Published var shelf = Shelf.new
    @Published var pick: String?
    @Published var part = "post"                    // what is shown of the picked job
    @Published var work: Work?
    @Published var since = Date()
    @Published var queue: [String] = []             // to be written, the first one is on its way
    @Published var startedAt = Date()
    @Published var building: Set<String> = []
    @Published var answering: Set<String> = []
    @Published var trouble = ""                     // why reading or writing stopped
    @Published var note: Note?
    @Published var adds = false
    @Published var helperOn = false
    var isSample = false
    var resumeFolder: () -> String = { "" }
    var isSeen: () -> Bool = { false }              // the page is in front of someone
    /// Asks where a file goes. The panel starts where the last one went, and asks before it replaces one.
    var place: (String) -> URL? = { name in
        let p = NSSavePanel(), last = UserDefaults.standard.string(forKey: "letters"); p.allowedContentTypes = [.pdf]; p.nameFieldStringValue = name; p.canCreateDirectories = true
        p.directoryURL = last.map { URL(fileURLWithPath: $0) } ?? FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        guard p.runModal() == .OK, let u = p.url else { return nil }
        UserDefaults.standard.set(u.deletingLastPathComponent().path, forKey: "letters"); return u
    }
    private var running: Process?, reader: Process?, noteTimer: Timer?, before: (String, Track?)?, builds: [String: Timer] = [:], tried = Date.distantPast, telling = false

    // MARK: Files

    static let folder = "jobs/"
    private func save<T: Encodable>(_ n: String, _ v: T) { if !isSample, !Files.write(Self.folder + n, v) { tell("Couldn't save. Is the disk full?", problem: true) } }
    func load() {
        rules = Files.read(Self.folder + "rules.json", JobRules.self) ?? JobRules(); about = Files.read(Self.folder + "about.json", About.self) ?? About()
        last = Files.read(Self.folder + "last.json", Last.self) ?? Last(); tracks = Files.read(Self.folder + "tracks.json", [String: Track].self) ?? [:]
        helperOn = Helper.isConnected; readInbox(); takeEvents()
    }
    private func readInbox() { inbox = Files.read(Self.folder + "inbox.json", [Job].self) ?? []; arrange() }
    func fill(_ l: [Job]) { inbox = l; arrange() }

    // MARK: Lists

    func job(_ id: String) -> Job? { tracks[id]?.job ?? inbox.first { $0.id == id } }
    var picked: Job? { pick.flatMap(job) }
    func track(_ id: String) -> Track { tracks[id] ?? Track() }
    static func shelf(_ t: Track) -> Shelf {
        switch t.stage { case .open: return t.application == nil ? .new : .ready; case .applied: return .applied; case .interview, .offer: return .talks; case .skipped, .rejected, .silent: return .past }
    }
    private func arrange() {
        var all: [String: Job] = [:]
        for j in inbox where !rules.avoids(j.company) { all[j.id] = j }
        for (id, t) in tracks { if let j = t.job { all[id] = j } }
        var out: [Shelf: [Job]] = [:]
        for j in all.values { out[Self.shelf(track(j.id)), default: []].append(j) }
        let tiers = Dictionary(all.values.map { ($0.company, rules.tier($0.company)) }) { a, _ in a }
        for (s, l) in out {
            out[s] = l.sorted { a, b in
                let x = track(a.id), y = track(b.id)
                if s == .new || s == .ready { let p = [x.star == true ? 0 : 1, x.closed ? 1 : 0] + a.order(tier: tiers[a.company] ?? nil), q = [y.star == true ? 0 : 1, y.closed ? 1 : 0] + b.order(tier: tiers[b.company] ?? nil); return p == q ? a.id < b.id : p.lexicographicallyPrecedes(q) }
                let p = x.changed ?? x.applied, q = y.changed ?? y.applied
                return p == q ? a.id < b.id : (p?.text ?? "") > (q?.text ?? "")
            }
        }
        if out != shelves { shelves = out }
    }
    struct Group: Identifiable { var name: String, jobs: [Job], folded = false, canRead = false; var id: String { name } }
    var order: Order {
        get { let l = Order.all(shelf); return last.sort?[shelf.rawValue].flatMap(Order.init).flatMap { l.contains($0) ? $0 : nil } ?? l[0] }
        set { last.sort = (last.sort ?? [:]).merging([shelf.rawValue: newValue.rawValue]) { $1 } }
    }
    /// Only companies of this tier or a better one, in the lists of what you haven't applied to.
    var only: Int? { get { last.only } set { last.only = newValue; stay() } }
    /// Only those posted in the last days, in the same lists. Each of them has its own.
    var within: Int? { get { last.within?[shelf.rawValue] } set { var w = last.within ?? [:]; w[shelf.rawValue] = newValue; last.within = w; stay() } }
    var canChoose: Bool { shelf == .new || shelf == .ready }
    var isNarrowed: Bool { canChoose && (only != nil || within != nil) }
    func showAll() { only = nil; within = nil }
    private func isShown(_ j: Job) -> Bool { !canChoose || isOfTier(j) && within.map { j.isWithin($0) } ?? true }
    private func isOfTier(_ j: Job) -> Bool { only.map { n in rules.tier(j.company).map { $0 <= n } ?? false } ?? true }
    /// What the two menus leave out of the number on top, and how many of those only because their site doesn't say when.
    var hidden: (all: Int, undated: Int) {
        guard isNarrowed else { return (0, 0) }
        let l = (shelves[shelf] ?? []).filter { !isShown($0) && (shelf != .new || !isOut($0)) }
        return (l.count, within == nil ? 0 : l.filter { $0.posted == nil && isOfTier($0) }.count)
    }
    /// What is open on the right is always in the list.
    private func stay() { if let p = pick, !groups.contains(where: { $0.jobs.contains { $0.id == p } }) { pick = nil; show(shelf) } }
    func pay(_ j: Job) -> String { j.pay.isEmpty ? track(j.id).verdict?.pay ?? "" : j.pay }
    func missing(_ id: String) -> Int { asked(id).filter(Self.isLeft).filter(\.question.required).count }
    /// Those that don't say come last, in the order they had. What has a star stays on top, and what is closed at the end.
    private func sorted(_ l: [Job]) -> [Job] {
        let o = order; if o == .best || o == .latest { return l }
        let none = Double.infinity, ahead = shelf == .new || shelf == .ready
        let keys = l.map { j -> ([Double], String) in
            let t = track(j.id); var n = 0.0, name = ""
            switch o {
            case .newest: n = j.posted.map { Double($0.days(to: .today)) } ?? none
            case .pay: n = Pay.lakhs(pay(j)).map { -$0 } ?? none
            case .years: n = j.years.map(Double.init) ?? none
            case .remote: n = Double(-j.rank)
            case .tier: n = Double(rules.tier(j.company) ?? 9)
            case .answers: n = Double(missing(j.id))
            case .followUp: n = t.followUp.map { Double(Day.today.days(to: $0)) } ?? none
            case .next: n = t.stage == .offer ? -none : t.interview.map { let d = Day.today.days(to: $0); return d < 0 ? 10_000 - Double(d) : Double(d) } ?? none     // those that were come after those to come
            case .company: name = j.company.lowercased()
            case .best, .latest: break
            }
            return ([ahead && t.star != true ? 1 : 0, ahead && t.closed ? 1 : 0, n], name)
        }
        return l.indices.sorted { a, b in keys[a].0 != keys[b].0 ? keys[a].0.lexicographicallyPrecedes(keys[b].0) : keys[a].1 != keys[b].1 ? keys[a].1 < keys[b].1 : a < b }.map { l[$0] }
    }
    /// What a list is sorted by, when the row doesn't show it already.
    func fact(_ j: Job) -> String {
        switch order {
        case .pay: return shelf == .new && rules.outside(j, track(j.id).verdict) == nil ? "" : Pay.short(pay(j))
        case .years: return j.years.map { $0 == 0 ? "No experience asked" : "\($0)+ years" } ?? ""
        case .followUp: return track(j.id).followUp.map { "Follow up \($0.short())" } ?? ""
        default: return ""
        }
    }
    /// Those you haven't applied to by how well they fit.
    var groups: [Group] {
        let l = sorted((shelves[shelf] ?? []).filter(isShown))
        if shelf == .ready, l.count > 5 { let good = l.filter { track($0.id).star == true || track($0.id).verdict?.fit == .good }; return [Group(name: "Good fit", jobs: good), Group(name: "Maybe", jobs: l.filter { !good.contains($0) })].filter { !$0.jobs.isEmpty } }
        guard shelf == .new else { return l.isEmpty ? [] : [Group(name: "", jobs: l)] }
        var good: [Job] = [], maybe: [Job] = [], unread: [Job] = [], no: [Job] = []
        for j in l { let v = track(j.id).verdict; if isOut(j) { no.append(j) } else if v?.fit == .good { good.append(j) } else if v != nil { maybe.append(j) } else { unread.append(j) } }
        return [Group(name: "Good fit", jobs: good), Group(name: "Maybe", jobs: maybe), Group(name: "Not read yet", jobs: unread, canRead: true), Group(name: "Doesn't fit", jobs: no, folded: true)].filter { !$0.jobs.isEmpty }
    }
    private func isOut(_ j: Job) -> Bool { let v = track(j.id).verdict; return v?.fit == .no || rules.outside(j, v) != nil }
    /// Without those that don't fit.
    func number(_ s: Shelf) -> Int { let l = shelves[s] ?? []; return s == .new ? l.filter { !isOut($0) }.count : l.count }
    /// What Claude reads when you ask: from the top of what you see.
    var toRead: [Job] { Array(sorted(unread.filter(isShown)).prefix(Self.batch)) }
    var unread: [Job] { (shelves[.new] ?? []).filter { track($0.id).verdict == nil && rules.outside($0) == nil && !$0.text.isEmpty } }
    func show(_ id: String) { pick = id; let t = track(id); if t.application == nil { part = "post" } else if part == "post" { part = "answers" }; if shelf != Self.shelf(t) { shelf = Self.shelf(t) } }
    private var inSight: [String] { groups.filter { !$0.folded }.flatMap(\.jobs).map(\.id) }
    func show(_ s: Shelf) { shelf = s; if let p = pick, Self.shelf(track(p)) == s { return }; pick = groups.first { !$0.folded }?.jobs.first?.id; if let p = pick { show(p) } }

    // MARK: What needs you

    /// New ones that fit, since you last looked.
    private var good: Int { let f = last.fresh ?? []; return (shelves[.new] ?? []).filter { j in let t = track(j.id); return f.contains(j.id) && t.verdict?.fit == .good && !t.closed && rules.outside(j, t.verdict) == nil }.count }
    private var ready: [Job] { (shelves[.ready] ?? []).filter { !track($0.id).closed } }
    private var appliedToday: Int { tracks.values.filter { $0.applied == .today }.count }
    /// What there is to apply to, after a search in the evening, and who to write to.
    var needs: [Model.Need] {
        guard rules.on else { return [] }
        var l: [Model.Need] = []
        for (id, t) in tracks.sorted(by: { $0.key < $1.key }) {
            guard let j = job(id) else { continue }
            if t.stage == .interview, let d = t.interview, d >= .today { l.append(.init(text: "Interview with \(j.company) on \(d.short())", page: "jobs", from: d.adding(-1))) }
            if t.stage == .applied, let d = t.followUp { l.append(.init(text: t.asked == 0 ? "Follow up with \(j.company)" : "Still no reply from \(j.company)", page: "jobs", from: d)) }
        }
        if let at = last.told {
            let g = good, r = ready.count, s = [r > 0 ? "\(count(r, "application")) to check" : "", g > 0 ? "\(count(g, "new job")) \(g == 1 ? "fits" : "fit") you" : ""].filter { !$0.isEmpty }.joined(separator: ", and ")
            if !s.isEmpty { l.insert(.init(text: s, page: "jobs", from: Day(at), title: "Time to apply", at: at), at: 0) }
        }
        return l
    }
    /// Seeing the page is enough.
    func looked() {
        var l = last; l.auto = []; l.told = nil; l.fresh = l.fresh?.filter { track($0).verdict == nil }; last = l       // what Claude hasn't read yet is still new
    }
    /// From Topside: to where the work is.
    func showNews() { if last.told != nil { show(ready.isEmpty ? .new : .ready) } }
    /// The end of a search that ran by itself. It tells once, when there is something new or when you haven't applied to anything today.
    private func finish() {
        guard telling, work == nil, queue.isEmpty else { return }
        telling = false
        let new = good + ready.filter { last.auto.contains($0.id) }.count
        if isSeen() { return looked() }
        guard new > 0 || !ready.isEmpty && appliedToday == 0, appliedToday < 5 else { return }
        last.told = .whole
    }

    // MARK: Searching

    static var finder: String { (ProcessInfo.processInfo.environment["PAPERWORK_FINDER"] ?? Bundle.main.resourceURL!.appendingPathComponent("jobs/finder.py").path) }
    nonisolated static func find(_ a: [String], finder: String, seconds: Double) -> Data? {
        let py = "/usr/bin/python3", folder = Files.url("jobs").path
        guard let p = FileManager.default.isExecutableFile(atPath: py) ? py : Tool.path("python3") else { return nil }
        try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard let r = Tool.run(p, ["-I", "-B", finder, folder] + a, seconds: seconds), r.status == 0 else { return nil }
        return r.out
    }
    /// Twice every evening, or when the Mac wakes up after that. Asked every minute.
    func look(_ now: Date = Date()) {
        guard rules.on, !isSample, work == nil, queue.isEmpty, Clock.isDue(rules.searches, last: last.alone ?? last.searched, now), now.timeIntervalSince(tried) > 3000 else { return }
        takeEvents(); tried = now; search(alone: true)
    }
    /// `alone` also reads what is new and prepares the best.
    func search(alone: Bool = false) {
        guard work == nil, !isSample else { return }
        work = .search; since = Date(); trouble = ""; telling = alone
        var r = rules; r.watch = tracks.filter { $0.value.job != nil && [.ready, .applied].contains(Self.shelf($0.value)) }.map(\.key).sorted()
        if r != rules { rules = r }
        let finder = Self.finder
        DispatchQueue.global(qos: .utility).async {
            let d = Self.find(["run"], finder: finder, seconds: 600)
            DispatchQueue.main.async { [self] in
                work = nil
                struct Result: Decodable { var jobs = 0, new = 0, closed: [String] = [], problems: [String] = [] }
                guard let d, let x = try? JSONDecoder().decode(Result.self, from: d), x.jobs > 0 else { return tell("The search didn't work. Is the Mac online?", problem: true) }
                let old = Set(inbox.map(\.id)); readInbox()
                var l = last; l.searched = .whole; l.new = x.new; l.read = x.jobs; l.problems = x.problems; if alone { l.alone = .whole }
                let now = Set(inbox.map(\.id)); l.fresh = (l.fresh ?? []).intersection(now).union(now.subtracting(old))
                last = l
                var t = tracks; for id in x.closed { t[id]?.closed = true }; t = t.filter { k, v in v.job != nil || inbox.contains { $0.id == k } }; tracks = t
                if !alone { tell(x.new == 0 ? "Nothing new" : "Found \(count(x.new, "new job"))") }
                if !unread.isEmpty { read(alone: alone) } else if alone { prepareBest() }
                finish()
            }
        }
    }
    static let batch = 12
    func read(alone: Bool = false) {
        let l = alone ? Array(unread.prefix(Self.batch)) : toRead       // yours to sort, except for the search in the evening
        guard work == nil, !isSample, !l.isEmpty else { return }
        guard let base = JobWriter.resumes(resumeFolder()).first else { return tell("Choose the folder with your resumes in Settings first", problem: true) }
        work = .read(l.count); since = Date(); trouble = ""
        let p = JobWriter.readPrompt(l, resume: Tailor.facts(base.tex), rules: rules)
        DispatchQueue.global(qos: .utility).async {
            let a = Claude.ask(p, schema: JobWriter.readSchema, model: "sonnet", effort: "low") { x in DispatchQueue.main.async { self.reader = x } }
            DispatchQueue.main.async { [self] in
                work = nil; reader = nil
                switch a {
                case .success(let j): var t = tracks; for (id, v) in JobWriter.verdicts(j, l) { t[id, default: Track()].verdict = v }; tracks = t; if alone { prepareBest() }
                case .failure(let e): if since != .distantPast { trouble = e.text }
                }
                finish()
            }
        }
    }
    func stop() { since = .distantPast; reader?.terminate() }
    static let enough = 10
    /// The best new ones, up to the number you chose for a day, and not while many wait for you already.
    private func prepareBest() {
        let day = Day(working: Date()).text, left = min(rules.perDay - (last.prepared[day] ?? 0), Self.enough - (shelves[.ready] ?? []).filter { !track($0.id).closed }.count)
        guard left > 0 else { return }
        let l = (shelves[.new] ?? []).filter { j in track(j.id).verdict?.fit == .good && !track(j.id).closed && rules.outside(j, track(j.id).verdict) == nil && (j.posted.map { $0.days(to: .today) } ?? 0) <= 21 }.prefix(left).map(\.id)
        guard !l.isEmpty else { return }
        last.prepared = [day: (last.prepared[day] ?? 0) + l.count]; last.auto.formUnion(l); prepare(Array(l))
    }

    // MARK: Adding one yourself

    /// From a link, for boards that can be read. Otherwise the text is pasted.
    func add(_ link: String, company: String, title: String, text: String) {
        func keep(_ j: Job) { if track(j.id).application == nil { var t = track(j.id); t.job = j; t.stage = .open; if t.verdict == nil { t.verdict = Verdict(fit: .maybe, why: "You added it yourself") }; tracks[j.id] = t }; adds = false; show(j.id); tell("Added \(j.title) at \(j.company)") }
        if !company.isEmpty, !title.isEmpty, !text.isEmpty { return keep(Job(id: "own:" + (link.isEmpty ? plain(company + title) : link), company: company, title: title, url: link, place: Link.host(link).isEmpty ? "" : "On \(Link.host(link))", posted: .today, text: text)) }
        guard Link.number(link) != nil, !Link.isByHand(link) else { return tell("Fill in the company and title, and paste the post. That site can't be read from here", problem: true) }
        guard work == nil, !isSample else { return }
        work = .add; since = Date()
        let finder = Self.finder
        DispatchQueue.global(qos: .userInitiated).async {
            let j = Self.find(["read", link], finder: finder, seconds: 90).flatMap { try? JSONDecoder().decode(Job.self, from: $0) }
            DispatchQueue.main.async { [self] in work = nil; if let j { keep(j) } else { tell("Couldn't read that posting. Paste its text instead", problem: true) } }
        }
    }
    func addCompany(_ name: String) {
        let n = name.trimmingCharacters(in: .whitespaces), tries = [n.lowercased().replacingOccurrences(of: " ", with: ""), n.lowercased().replacingOccurrences(of: " ", with: "-")]
        guard work == nil, !isSample, !n.isEmpty else { return }
        work = .add; since = Date()
        let finder = Self.finder
        DispatchQueue.global(qos: .userInitiated).async {
            struct Result: Decodable { struct Found: Decodable { var board: String, jobs: Int, here: Int }; var known: [String] = [], found: [Found] = [], added = 0 }
            let r = Self.find(["probe"] + Array(Set(tries)), finder: finder, seconds: 60).flatMap { try? JSONDecoder().decode(Result.self, from: $0) }
            DispatchQueue.main.async { [self] in
                work = nil
                guard let r else { return tell("Couldn't look that up. Is the Mac online?", problem: true) }
                if r.added > 0 { tell("Added \(n). It has \(count(r.found.map(\.here).reduce(0, +), "job")) you could do from India") }
                else if !r.known.isEmpty { tell("\(n) is searched already") }
                else { tell(r.found.isEmpty ? "Found no job board for \(n)" : "\(n) has no jobs open to India now, so it wasn't added", problem: true) }
            }
        }
    }

    // MARK: Preparing

    func prepare(_ ids: [String]) { let was = queue.isEmpty; for id in ids where !queue.contains(id) && track(id).application == nil && job(id) != nil { queue.append(id) }; if was, !queue.isEmpty { next() } }
    func unqueue(_ id: String) { if queue.first == id { queue.removeFirst(); running?.terminate(); running = nil; if !queue.isEmpty { next() } } else { queue.removeAll { $0 == id } } }
    private func next() {
        guard let id = queue.first, let j = job(id), !isSample else { queue = []; return }
        let l = JobWriter.resumes(resumeFolder())
        guard !l.isEmpty else { queue = []; return tell("Choose the folder with your resumes in Settings first", problem: true) }
        if about == About() { about = About.read(l[0].tex) }
        startedAt = Date(); trouble = ""
        let a = about, finder = Self.finder, started = startedAt
        DispatchQueue.global(qos: .userInitiated).async {
            let asked = Self.find(["questions", j.form], finder: finder, seconds: 45).flatMap { try? JSONDecoder().decode([Question].self, from: $0) } ?? []
            let open = asked.filter { Answers.find($0, a) == .new && $0.kind != .file }
            let r = Claude.ask(JobWriter.draftPrompt(j, l, open), schema: JobWriter.draftSchema) { p in DispatchQueue.main.async { if self.queue.first == id, self.startedAt == started { self.running = p } else { p.terminate() } } }
            var out: Result<Application, Claude.Problem>
            switch r {
            case .failure(let e): out = .failure(e)
            case .success(let x):
                if var d = JobWriter.application(x, l, open, j) { d.questions = asked; d.made = .whole; out = JobWriter.build(d, j, a, l) } else { out = .failure(.init(text: "Claude couldn't write it. Try again")) }
            }
            DispatchQueue.main.async { [self] in
                guard queue.first == id, startedAt == started else { return }     // it was stopped
                running = nil; queue.removeFirst()
                switch out {
                case .success(let d):
                    var t = track(id); t.application = d; t.job = j; t.changed = .today; tracks[id] = t
                    if pick == id { part = "answers" }
                    if !last.auto.contains(id) { tell("\(j.company) is ready to check") }
                case .failure(let e): last.auto.remove(id); trouble = "\(j.company): \(e.text.prefix(1).lowercased() + e.text.dropFirst())"; if e.isLimit { queue = []; trouble = e.text }
                }
                if !queue.isEmpty { next() } else { finish() }
            }
        }
    }
    func edit(_ id: String, _ f: (inout Track) -> Void) { var t = track(id); f(&t); if t.job == nil, !(t.stage == .open && t.application == nil) { t.job = job(id) }; if t != tracks[id] { tracks[id] = t } }
    /// Changes the words of a resume, and builds it when you stop typing.
    func change(_ id: String, _ f: @escaping (inout Application) -> Void) {
        edit(id) { t in if var a = t.application { f(&a); t.application = a } }
        guard !isSample else { return }
        builds[id]?.invalidate(); builds[id] = .scheduledTimer(withTimeInterval: 1.5, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.rebuild(id) } }
    }
    private func rebuild(_ id: String) {
        guard let a = track(id).application, let j = job(id) else { return }
        building.insert(id); let me = about, folder = resumeFolder()
        DispatchQueue.global(qos: .userInitiated).async {
            let l = JobWriter.resumes(folder), r = JobWriter.build(a, j, me, l)
            DispatchQueue.main.async { [self] in
                building.remove(id)
                switch r {
                case .success(let b): edit(id) { t in if t.application?.projects == a.projects { t.application?.projects = b.projects }; t.application?.pdf = b.pdf; t.application?.folder = b.folder; if let x = t.application { t.application?.unproven = JobWriter.unproven(x, l, j).filter { !(x.fine ?? []).contains($0) } } }
                case .failure(let e): tell(e.text, problem: true)
                }
            }
        }
    }
    func setLetter(_ id: String, _ s: String) { edit(id) { $0.application?.letter = s } }
    func isFine(_ id: String) { edit(id) { t in if var a = t.application { a.fine = (a.fine ?? []) + a.unproven; a.unproven = []; t.application = a } } }

    // MARK: Answers

    struct Asked: Identifiable { var question: Question, found: Answers.Found; var id: String { question.id } }
    /// Every question that is known, and what goes in.
    func asked(_ id: String) -> [Asked] {
        guard let a = track(id).application else { return [] }
        return a.questions.map { Asked(question: $0, found: Answers.find($0, about, a)) }
    }
    static func isLeft(_ a: Asked) -> Bool { if case .value = a.found { return false }; return a.question.required || a.found == .new }
    func answer(_ id: String, _ q: Question, _ v: String) { edit(id) { $0.application?.answers[q.id] = v.isEmpty ? nil : v } }
    /// For every form from now on.
    func remember(_ q: Question, _ v: String) { about.answers.removeAll { plain($0.question) == q.id }; about.answers.append(.init(question: q.label, answer: v)); tell("The same question gets this answer from now on") }
    func draftAnswers(_ id: String) {
        guard let j = job(id), !answering.contains(id), !isSample else { return }
        let l = JobWriter.resumes(resumeFolder()), q = asked(id).filter { $0.found == .new && $0.question.kind != .file && track(id).application?.hints[$0.id] == nil }.map(\.question)
        guard !q.isEmpty else { return tell("The rest is for you to answer") }
        answering.insert(id)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Claude.ask(JobWriter.answerPrompt(j, l, q), schema: JobWriter.answerSchema)
            DispatchQueue.main.async { [self] in
                answering.remove(id)
                switch r {
                case .success(let x): edit(id) { t in guard var a = t.application else { return }; JobWriter.take(x, q, into: &a); a.unproven = JobWriter.unproven(a, l, j).filter { !(a.fine ?? []).contains($0) }; t.application = a }
                case .failure(let e): tell(e.text, problem: true)
                }
            }
        }
    }

    // MARK: Applying

    func open(_ id: String) {
        guard let j = job(id) else { return }
        let f = track(id).application?.form ?? "", u = f.isEmpty ? j.form : f
        guard let url = URL(string: u), ["http", "https"].contains(url.scheme) else { return tell("This job has no link", problem: true) }
        if !isSample { Files.write(Self.folder + "opened.json", ["job": id, "at": "\(Int(Date().timeIntervalSince1970))"]) }
        guard !isSample else { return }
        if !rules.browser.isEmpty, let c = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.google.Chrome") {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/open"); p.arguments = ["-na", c.path, "--args", "--profile-directory=\(rules.browser)", url.absoluteString]; try? p.run()
        } else { NSWorkspace.shared.open(url) }
    }
    func move(_ id: String, _ s: Stage, reason: String = "") {
        guard let j = job(id) else { return }
        before = (id, tracks[id]); let old = Self.shelf(track(id)), at = inSight.firstIndex(of: id)
        unqueue(id)
        edit(id) { t in
            t.stage = s; t.changed = .today; t.reason = reason; t.job = j
            switch s { case .applied: t.applied = .today; t.followUp = Day.today.adding(7); t.asked = 0; case .open: t.followUp = nil; case .skipped, .rejected, .silent, .interview, .offer: t.followUp = nil }
        }
        // The next one takes its place, so a list can be worked through.
        if pick == id, [.new, .ready].contains(old), Self.shelf(track(id)) != old { let n = inSight; pick = n.isEmpty ? nil : n[min(at ?? 0, n.count - 1)]; if let p = pick { show(p) } }
        let today = appliedToday
        show(Note(text: s == .applied && today >= 5 ? "That makes \(today) today. Sites notice when someone applies in bulk, so leave the rest for tomorrow" : s == .open ? "Put \(j.company) back" : "\(j.company): \(s.name.lowercased())", canUndo: true))
    }
    func star(_ id: String) { edit(id) { $0.star = $0.star == true ? nil : true } }
    func followedUp(_ id: String) { edit(id) { $0.asked += 1; $0.followUp = Day.today.adding(14) }; tell("You'll hear about it again in 14 days") }
    func copy(_ s: String, _ what: String) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(s, forType: .string); tell("Copied the \(what)") }
    func reveal(_ id: String) {
        guard let a = track(id).application, let j = job(id) else { return }
        let u = JobWriter.url(a, a.pdf), letter = JobWriter.url(a, JobWriter.letterName(about, j)); try? LetterPage.pdf(JobWriter.letter(a, j, about), about).write(to: letter)
        guard FileManager.default.fileExists(atPath: u.path) else { return tell("The resume isn't there any more. Change a word to build it again", problem: true) }
        NSWorkspace.shared.activateFileViewerSelecting([u, letter])
    }

    /// For a form that wants the letter as a file, also after it was sent.
    func saveLetter(_ id: String) {
        guard let a = track(id).application, let j = job(id) else { return }
        guard !a.letter.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return tell("The letter is empty", problem: true) }
        guard let u = place(JobWriter.letterName(about, j)) else { return }
        do { try LetterPage.pdf(JobWriter.letter(a, j, about), about).write(to: u); tell("Saved \(u.lastPathComponent) in \(FileManager.default.displayName(atPath: u.deletingLastPathComponent().path))") }
        catch { tell("Couldn't save it there. \(error.localizedDescription)", problem: true) }
    }

    // MARK: The Chrome helper

    func connect() {
        guard !isSample else { helperOn = true; return }
        guard let p = Bundle.main.executablePath, p.hasPrefix("/Applications/") else { return tell("Put Paperwork in the Applications folder first", problem: true) }
        helperOn = Helper.connect(program: p, from: Bundle.main.resourceURL!.appendingPathComponent("extension")); if !helperOn { tell("Couldn't connect to Chrome", problem: true) }
    }
    func disconnect() { if !isSample { Helper.disconnect() }; helperOn = false }
    func showHelper() { if !isSample { NSWorkspace.shared.activateFileViewerSelecting([Helper.extensionFolder]) } }
    private(set) lazy var browsers: [(folder: String, name: String)] = isSample ? [("Default", "Asha")] : Helper.profiles()

    /// What it left behind: questions it met, and forms you sent.
    func takeEvents() {
        guard !isSample else { return }
        for e in Helper.events() {
            guard tracks[e.job]?.application != nil else { continue }
            if e.kind == "sent" { if [.new, .ready].contains(Self.shelf(track(e.job))) { move(e.job, .applied) } }
            else { edit(e.job) { t in guard var a = t.application else { return }; for q in e.questions where !a.questions.contains(where: { $0.id == q.id }) { a.questions.append(q) }; if !e.url.isEmpty { a.form = e.url }; t.application = a } }
        }
    }

    // MARK: Notes

    func tell(_ s: String, problem: Bool = false) { before = nil; show(Note(text: s, isProblem: problem)) }
    private func show(_ n: Note) { note = n; noteTimer?.invalidate(); noteTimer = .scheduledTimer(withTimeInterval: n.canUndo ? 10 : 6, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.note = nil } } }
    func undo() { if let (id, t) = before { tracks[id] = t; before = nil; note = nil; show(id) } }
}
