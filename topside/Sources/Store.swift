import AppKit
import Combine

let home = FileManager.default.homeDirectoryForCurrentUser.path

func json(_ path: String) -> [String: Any]? {
    guard let d = FileManager.default.contents(atPath: path) else { return nil }
    return (try? JSONSerialization.jsonObject(with: d)) as? [String: Any]
}

/// Reads a file once, then only the part added since the last look.
final class Reader<State: LineFed> {
    let path: String
    private(set) var state = State()
    private(set) var lastWrite: Date?
    private var offset: UInt64 = 0
    private var rest = Data()
    private var detailFrom: UInt64?

    /// `from` skips the part before it. Everything after that is read in detail.
    init(path: String, from: UInt64 = 0) { self.path = path; offset = from; if from > 0 { detailFrom = 0 } }

    func update() {
        guard let a = try? FileManager.default.attributesOfItem(atPath: path) else { return }
        let size = (a[.size] as? NSNumber)?.uint64Value ?? 0
        lastWrite = a[.modificationDate] as? Date
        if size < offset { offset = 0; rest = Data(); state = State(); detailFrom = nil }
        let detail = detailFrom ?? (size > 4_000_000 ? size - 4_000_000 : 0)
        detailFrom = detail
        guard size > offset, let h = FileHandle(forReadingAtPath: path) else { return }
        defer { try? h.close() }
        try? h.seek(toOffset: offset)
        while offset < size {
            let more: Bool = autoreleasepool {
                guard let chunk = try? h.read(upToCount: 8 << 20), !chunk.isEmpty else { return false }
                offset += UInt64(chunk.count)
                let history = offset < detail
                var buf = rest; buf.append(chunk)
                var from = buf.startIndex
                while let nl = buf[from...].firstIndex(of: 10) {
                    state.feed(buf.subdata(in: from..<nl), history: history)
                    from = nl + 1
                }
                rest = buf.subdata(in: from..<buf.endIndex)
                return true
            }
            if !more { break }
        }
    }
}

final class SessionStore: ObservableObject {
    @Published private(set) var sessions: [Session] = []
    @Published private(set) var limits: [Provider: Limits] = [:]
    private var configDate: Date?
    private var nextAsk: [Provider: Date] = [:]
    private let codex = CodexSessions()
    var usageBack: ([Session]) -> Void = { _ in }      // called once for each stop
    var finished: ([Session]) -> Void = { _ in }
    private var doneWatch = DoneWatch()
    private var agentLogs: [String: Reader<AgentLog>] = [:]
    private var sawEmpty = Set<String>()
    private var told: [String: Double] = UserDefaults.standard.dictionary(forKey: "told") as? [String: Double] ?? [:]
    private var alerts: [String: Alerts] = [:], alertsDate: Date?
    private(set) var away: [String: Away] = [:]        // sessions taken off Needs you
    var awayIn: UserDefaults? {                        // where that is kept, nil for made-up sessions
        didSet { away = awayIn?.data(forKey: "away").flatMap { try? JSONDecoder().decode([String: Away].self, from: $0) } ?? [:] }
    }
    var snoozeOver: ([Session]) -> Void = { _ in }
    private var readers: [String: Reader<Transcript>] = [:]
    private let queue = DispatchQueue(label: "topside.read", qos: .utility)
    private var timer: Timer?
    private var busy = false
    // The Summary and System pages. They are read only while they are on screen, except the free space.
    @Published var work: [Work]?
    @Published var servers: [Server]?
    @Published var disk: Disk?
    @Published var speed: Speed?
    @Published var speedTest = UserDefaults.standard.data(forKey: "speedTest").flatMap { try? JSONDecoder().decode(SpeedTest.self, from: $0) }
    @Published var testingSpeed = false
    @Published var testFailed = false
    private var meter = SpeedMeter()
    @Published var folders: [Folder] = []
    @Published var foldersAt: Date?
    @Published var measuring = false
    @Published var use: [SessionUse]?
    @Published var leftovers: [Leftover]?
    @Published var kept: [Kept] = []
    @Published var moved: [Moved] = []
    @Published var moving = Set<String>()             // groups on their way to the Trash
    var span = BoardModel.Span.today                  // what the Summary page shows
    let desk = AnswerDesk()
    private let usage = UsageReader()
    private var useAt = Date.distantPast, readingUse = false, cleanAt: Date?
    @Published var looking = false
    @Published var papers: [Paper] = []               // what Paperwork is waiting for
    @Published var unpushed: [Unpushed]?              // projects with commits that are only here
    @Published var pushStates: [String: PushState] = [:]       // by folder
    @Published var pushFailed: [String: String] = [:]
    @Published var pushed: [Pushed] = []              // in the last minutes
    @Published var offers: [NightOffer] = []          // what could be done tonight
    @Published var offersLoaded = false
    @Published var night = UserDefaults.standard.data(forKey: "night").flatMap { try? JSONDecoder().decode(Night.self, from: $0) }
    @Published var nightJobs: [NightJob] = []
    @Published var noLineup = false
    @Published var onBattery = false
    @Published var startingNight = false
    @Published var nightProblem: String?
    private var repos: [String] = [], reposAt = Date.distantPast, readingPushes = false, pushesAt = Date.distantPast
    private var checked: [String: [String: [PushFinding]]] = [:]      // what is in each commit, by folder
    private var uncheckable: [String: String] = [:]   // the newest commit there when git couldn't tell
    private let checks = DispatchQueue(label: "push checks", qos: .utility)
    private var papersRead: (at: Date?, list: [Paper])?
    @Published var subscriptions: [Subscription]?     // nil until there is a list
    @Published var listBroken = false
    @Published var bill = UserDefaults.standard.data(forKey: "bill").flatMap { try? JSONDecoder().decode(CloudBill.self, from: $0) }
    @Published var readingBill = false
    @Published var billProblem: String?
    @Published var billOff = false                    // looked, and Google's export isn't turned on
    private var billAt = Date.distantPast
    @Published private(set) var reviews: [String: Review] = [:]       // by session
    private var reviewing: [String: Process] = [:]
    @Published private(set) var pendings: [String: Pending] = [:]     // what is left, by session
    private var checking: [String: Process] = [:], pendingLogs: [String: Reader<PendingLog>] = [:], checkedAt: [String: Date] = [:]
    var checksPending = false                         // without being asked, while the board is open
    var reviewed: (Session, Review) -> Void = { _, _ in }
    private var listRead: Date?
    var chargeSoon: () -> Void = {}
    var tab = Tab.sessions
    @Published var load = Load()
    @Published var loadFacts = LoadFacts()
    @Published var apps: [LoadKind: [AppUse]] = [:]   // that use the most
    var openLoad: LoadKind? { didSet { if openLoad != oldValue { appsAt = .distantPast } } }
    private var loadMeter = LoadMeter(), factsAt = Date.distantPast, readingFacts = false, appsAt = Date.distantPast, readingApps = false
    private let appReader = AppReader()
    var diskLow: (Disk) -> Void = { _ in }
    private let mac = MacReader(), day = DayReader()
    private var reading = Set<Tab>(), read: [Tab: Date] = [:], diskAt = Date.distantPast
    var onScreen = false   // while the board is closed, redraw only when a state changes

    init(sessions: [Session] = [], limits: [Provider: Limits] = [:]) { self.sessions = sessions; self.limits = limits }

    func start() {
        awayIn = .standard
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in self?.refresh() }
        timer?.tolerance = 0.5
    }

    func refresh() {
        refreshPanels()
        guard !busy else { return }
        busy = true
        let agents = onScreen
        queue.async {
            let list = self.load(agents: agents), claude = self.loadLimits(), codex = self.codex.limits
            DispatchQueue.main.async {
                self.busy = false
                self.take(claude, .claude); self.take(codex, .codex)
                var (list, back) = self.checkUsage(list)
                self.desk.update(list)
                list = self.tidy(list)
                self.dropOldReviews(list); self.dropOldPendings(list)
                list = list.map(self.withPending)
                self.checkPendings(list)
                back.removeAll { b in list.contains { $0.id == b.id && $0.away != nil } }
                func look(_ l: [Session]) -> [String] { l.map { "\($0.id)\($0.state)\($0.usageIsBack)\($0.ask?.id ?? 0)" } }
                if self.onScreen || look(list) != look(self.sessions) { self.sessions = list }
                if !back.isEmpty { self.usageBack(back) }
                let over = self.takeOver()
                if !over.isEmpty { self.snoozeOver(over) }
                let done = self.doneWatch.update(list, now: Date())
                if !done.isEmpty { self.finished(done) }
                Provider.allCases.forEach(self.askIfOld)
            }
        }
    }

    /// The session's file says it is waiting for a moment longer.
    private func justAnswered(_ s: Session, now: Date = Date()) -> Bool {
        guard s.waiting, let t = desk.answered[s.id] else { return false }
        return s.changed <= t && now.timeIntervalSince(t) < 5
    }
    /// Puts the prompts that wait for an answer on their sessions.
    private func withAsks(_ list: [Session]) -> [Session] {
        Self.sorted(list.map { s in
            var s = s
            let asks = desk.asks.filter { $0.session == s.id }
            if let a = asks.first { s.state = .needsYou; s.detail = a.title } else if s.ask != nil || justAnswered(s) { s.state = .working; s.detail = "" }
            s.ask = asks.first; s.asksMore = max(0, asks.count - 1)
            return s
        })
    }

    // MARK: Second opinion

    /// The other tool reads what this session changed. Asking again starts over.
    func review(_ s: Session) {
        guard s.canReview, reviews[s.id]?.isRunning != true else { return }
        let by = s.provider.reviewer, now = Date()
        var r = Review(by: by, project: s.project)
        // Both limits count. The one that is used up says when it is back.
        if let l = [limits[by]?.fiveHour, limits[by]?.weekly].compactMap({ $0 }).first(where: { $0.left(now) == 0 }) {
            r.ended = now; r.state = .failed("\(by.rawValue) has no usage left" + (l.resets.map { ", back in \(longTime($0.timeIntervalSince(now)))" } ?? "")); reviews[s.id] = r
            return
        }
        reviews[s.id] = r
        let started = r.started
        func change(_ f: (inout Review) -> Void) { if var x = reviews[s.id], x.started == started { f(&x); reviews[s.id] = x } }       // it may have been closed
        DispatchQueue.global(qos: .userInitiated).async {
            let end = Reviewer.run(s, by: by, step: { state, c in DispatchQueue.main.async { change { $0.state = state; $0.folder = c.root; $0.files = c.files.count; $0.more = c.more; $0.uncommitted = c.uncommitted } } },
                                   started: { p in DispatchQueue.main.async { if self.reviews[s.id]?.started == started { self.reviewing[s.id] = p } else { p.terminate() } } })
            DispatchQueue.main.async {
                guard self.reviews[s.id]?.started == started else { return }
                self.reviewing[s.id] = nil
                change { $0.state = end; $0.ended = Date() }
                self.reviewed(s, self.reviews[s.id]!)
            }
        }
    }
    /// Stops it if it still runs, and takes it off the board.
    func closeReview(_ id: String) { reviewing.removeValue(forKey: id)?.terminate(); reviews[id] = nil }
    func stopReviews() { (Array(reviewing.values) + checking.values).forEach { $0.terminate() }; reviewing = [:]; checking = [:] }
    /// For samples.
    func setReview(_ id: String, _ r: Review?) { reviews[id] = r }
    /// A result is old once the session is back at work.
    private func dropOldReviews(_ list: [Session]) {
        for (id, r) in reviews { if let e = r.ended, list.first(where: { $0.id == id }).map({ $0.state == .working && !$0.inBackground && $0.since > e }) ?? true { reviews[id] = nil } }
    }

    // MARK: What is left

    /// Reads the log of this session and asks its own tool what is left. `byHand` also shows all of it, and why it didn't work.
    func check(_ s: Session, byHand: Bool = true) {
        guard s.canCheck else { return }
        let now = Date()
        var p = pendings[s.id] ?? Pending(by: s.provider, run: s.since, working: s.state == .working)
        if byHand { p.opened = true }
        guard p.started == nil else { pendings[s.id] = p; return }
        if let l = [limits[s.provider]?.fiveHour, limits[s.provider]?.weekly].compactMap({ $0 }).first(where: { $0.left(now) == 0 }) {
            guard byHand else { return }
            p.problem = "\(s.provider.rawValue) has no usage left" + (l.resets.map { ", back in \(longTime($0.timeIntervalSince(now)))" } ?? ""); pendings[s.id] = p
            return
        }
        guard let log = pendingLogs[s.id] ?? PendingReader.reader(s) else { if byHand { p.problem = "Its log isn't there"; pendings[s.id] = p }; return }
        pendingLogs[s.id] = log; checkedAt[s.id] = now
        p.started = now; p.tried = now; p.run = s.since; p.working = s.state == .working; p.problem = nil; pendings[s.id] = p
        let asked = p
        DispatchQueue.global(qos: byHand ? .userInitiated : .utility).async {
            var new = PendingReader.run(s, log, asked, started: { x in DispatchQueue.main.async { if self.pendings[s.id]?.started == now { self.checking[s.id] = x } else { x.terminate() } } })
            DispatchQueue.main.async {
                guard let p = self.pendings[s.id], p.started == now else { return }       // it moved on or was closed
                self.checking[s.id] = nil; new.started = nil; new.opened = p.opened
                if !new.opened { new.problem = nil }
                self.pendings[s.id] = new
                self.sessions = self.sessions.map(self.withPending)
            }
        }
    }
    /// A few at a time, and only of sessions that have been at work for a while.
    private func checkPendings(_ list: [Session], now: Date = Date()) {
        guard checksPending, onScreen, tab == .sessions else { return }
        if [limits[.claude]?.fiveHour, limits[.claude]?.weekly].contains(where: { $0.map { $0.left(now) <= 5 } ?? false }) { return }
        let due = list.filter { s in s.provider == .claude && s.state == .working && s.canCheck && now.timeIntervalSince(s.since) >= 150 && (pendings[s.id]?.isOld(s, now) ?? (now.timeIntervalSince(checkedAt[s.id] ?? .distantPast) > 90)) }       // a prompt in between takes it away
        let room = 3 - pendings.values.filter { $0.started != nil }.count
        for s in due.sorted(by: { pendings[$0.id]?.tried ?? .distantPast < pendings[$1.id]?.tried ?? .distantPast }).prefix(max(0, room)) { check(s, byHand: false) }
    }
    /// The time from the log is better than the one from how long runs took before.
    private func withPending(_ s: Session) -> Session {
        guard s.state == .working, let p = pendings[s.id], let e = p.eta(), e != .overdue || !p.isStale() else { return s }
        var s = s; if !s.fromLog { s.usual = s.eta; s.fromLog = true }; s.eta = e
        return s
    }
    /// Shows all of it, and reads the log again unless that was a moment ago.
    func openPending(_ s: Session) {
        if let p = pendings[s.id], !p.opened, let at = p.at, -at.timeIntervalSinceNow < 60 { pendings[s.id]?.opened = true } else { check(s) }
    }
    /// The line about a session at work stays, with its time.
    func closePending(_ id: String) {
        if let p = pendings[id], p.working, p.at != nil { pendings[id]?.opened = false; pendings[id]?.problem = nil } else { stopChecking(id) }
    }
    /// The next check starts with a reader of its own, because this one may still be reading.
    private func stopChecking(_ id: String) { checking.removeValue(forKey: id)?.terminate(); if pendings[id]?.started != nil { pendingLogs[id] = nil }; pendings[id] = nil }
    private func dropOldPendings(_ list: [Session]) {
        for (id, p) in pendings where list.first(where: { $0.id == id }).map({ p.isOver($0) || !$0.canCheck }) ?? true { stopChecking(id) }
        let open = Set(list.map(\.id)); pendingLogs = pendingLogs.filter { open.contains($0.key) }; checkedAt = checkedAt.filter { open.contains($0.key) }
    }
    /// For samples.
    func setPending(_ id: String, _ p: Pending?) { pendings[id] = p; sessions = sessions.map(withPending) }

    // MARK: Snooze and remove

    /// Prompts first, then what was put away.
    private func tidy(_ list: [Session]) -> [Session] { withoutAway(withAsks(list)) }
    private func withoutAway(_ list: [Session], now: Date = Date()) -> [Session] {
        let before = away
        let list = list.map { s -> Session in
            guard let a = away[s.id] else { return s }
            if let shown = a.applied(to: s, newest: desk.asks.filter { $0.session == s.id }.map(\.at).max(), now: now) { return shown }
            away[s.id] = nil            // it did something new
            var s = s; s.away = nil
            return s
        }
        if away != before { saveAway() }
        return Self.sorted(list)
    }
    /// Without `until`, it stays away until the session does something new.
    func putAway(_ s: Session, until: Date? = nil, now: Date = Date()) {
        away[s.id] = Away(at: now, until: until); saveAway()
        sessions = withoutAway(sessions, now: now)
    }
    func bringBack(_ s: Session) {
        away[s.id] = nil; saveAway()
        sessions = Self.sorted(sessions.map { x in
            guard x.id == s.id, x.away != nil else { return x }
            var x = x; x.away = nil; x.state = .needsYou
            return withAsks([x])[0]
        })
    }
    /// Snoozes that ended and weren't reported yet.
    func takeOver(now: Date = Date()) -> [Session] {
        let over = sessions.filter { s in s.state == .needsYou && away[s.id].map { $0.isOver(now) && !$0.told } ?? false }
        for s in over { away[s.id]?.told = true }
        if !over.isEmpty { saveAway() }
        return over
    }
    private func saveAway() {
        guard let awayIn else { return }
        away = away.filter { max($0.value.at, $0.value.until ?? .distantPast).timeIntervalSinceNow > -30 * 86400 }
        awayIn.set(try? JSONEncoder().encode(away), forKey: "away")
    }

    /// For samples.
    func setSample(_ l: [Session]) { sessions = l }
    func dropAsk(_ id: Int) { sessions = sessions.map { s in var s = s; if s.ask?.id == id { s.ask = nil; s.state = .working; s.detail = "" }; return s } }

    /// Starts taking prompts from Claude Code. `changed` is called when one comes or goes.
    func takeAsks(_ changed: @escaping () -> Void) {
        desk.known = Self.isOpen
        desk.changed = { [weak self] in
            guard let self else { return }
            self.sessions = self.tidy(self.sessions)
            changed()
            self.refresh()
        }
        if !desk.listen() { NSLog("Topside can't take prompts") }
    }

    /// Reads the list again when the file changed, and looks every time which of it is due by now.
    private func readPapers() {
        let at = (try? FileManager.default.attributesOfItem(atPath: Paper.path))?[.modificationDate] as? Date
        if papersRead == nil || papersRead!.at != at { papersRead = (at, Paper.read(FileManager.default.contents(atPath: Paper.path))) }
        let l = Paper.due(papersRead!.list)
        guard l != papers else { return }
        papers = l
        if newPapers().contains(where: { $0.time != nil }) { paperSoon() }      // at its time, and not up to a minute later
    }
    var paperSoon: () -> Void = {}
    private static let toldPapersKey = "toldPapers"
    private var toldPapers: [String] { UserDefaults.standard.stringArray(forKey: Self.toldPapersKey) ?? [] }
    func newPapers() -> [Paper] { Paper.news(papers, told: toldPapers) }
    func told(_ l: [Paper]) { UserDefaults.standard.set(Array((toldPapers + l.map(\.key)).suffix(60)), forKey: Self.toldPapersKey) }
    func readSubscriptions() {
        let at = (try? FileManager.default.attributesOfItem(atPath: SubscriptionList.path))?[.modificationDate] as? Date
        guard at != listRead else { return }
        listRead = at
        guard at != nil, let d = FileManager.default.contents(atPath: SubscriptionList.path) else { subscriptions = nil; listBroken = false; return }
        let l = SubscriptionList.read(d)
        listBroken = l == nil
        if let l, l != subscriptions { subscriptions = l }
    }
    func mark(_ t: Subscription, _ s: Subscription.Status?) {
        if let d = FileManager.default.contents(atPath: SubscriptionList.path), let new = SubscriptionList.set(t.id, s, in: d) { SubscriptionList.save(new) }
        readSubscriptions()
    }
    /// Saves what was typed and returns the id of the entry.
    func save(_ f: SubscriptionForm) -> String? {
        SubscriptionList.create()
        guard let d = FileManager.default.contents(atPath: SubscriptionList.path), let (new, id) = SubscriptionList.put(f, in: d), SubscriptionList.save(new) else { return nil }
        readSubscriptions()
        if let t = subscriptions?.first(where: { $0.id == id }), ChargeAlert.stage(t) != nil { told([t]) }       // no alert about what was typed a moment ago
        return id
    }
    func removeSubscription(_ id: String) {
        if let d = FileManager.default.contents(atPath: SubscriptionList.path), let new = SubscriptionList.remove(id, in: d) { SubscriptionList.save(new) }
        readSubscriptions()
    }
    private static let toldKey = "toldCharges"
    private var toldCharges: [String: Int] { UserDefaults.standard.dictionary(forKey: Self.toldKey) as? [String: Int] ?? [:] }
    func dueCharges() -> [Subscription] { ChargeAlert.due(subscriptions ?? [], told: toldCharges) }
    func told(_ l: [Subscription]) {
        let keys = Set((subscriptions ?? []).map { ChargeAlert.key($0) })
        var t = toldCharges.filter { keys.contains($0.key) }
        for x in l { t[ChargeAlert.key(x)] = ChargeAlert.stage(x) }
        UserDefaults.standard.set(t, forKey: Self.toldKey)
    }

    // MARK: The Google Cloud bill

    var cloud: Subscription? { subscriptions?.first(where: \.isGoogleCloud) }
    private var billTable: String? { get { UserDefaults.standard.string(forKey: "billTable") } set { UserDefaults.standard.set(newValue, forKey: "billTable") } }

    /// `look` also searches for the export, which takes a few seconds and is only done on a click.
    func readBill(look: Bool = false) {
        guard !readingBill, look || billTable != nil else { return }
        readingBill = true; billAt = Date()
        let known = billTable
        DispatchQueue.global(qos: .utility).async {
            var table = known, problem: String?, answer = BillReader.Answer.off
            if table != nil { answer = BillReader.read(table!) }
            if look, answer == .off { (table, problem) = BillReader.find(); answer = table.map(BillReader.read) ?? problem.map { .failed($0) } ?? .off }
            DispatchQueue.main.async {
                self.readingBill = false; self.billProblem = nil; self.billOff = false
                switch answer {
                case .bill(let b): self.billTable = table; self.bill = b; UserDefaults.standard.set(try? JSONEncoder().encode(b), forKey: "bill"); if self.dueBill() != nil { self.chargeSoon() }
                case .off: self.billTable = nil; self.bill = nil; self.billOff = true; UserDefaults.standard.removeObject(forKey: "bill")
                case .failed(let why): self.billProblem = why
                }
            }
        }
    }
    private static let toldBillKey = "toldBill"
    func dueBill() -> (keys: Set<String>, title: String, text: String)? {
        guard let t = cloud, let b = bill else { return nil }
        return BillAlert.due(t, b, told: Set(UserDefaults.standard.stringArray(forKey: Self.toldBillKey) ?? []))
    }
    func toldBill(_ keys: Set<String>) { UserDefaults.standard.set(Array(keys.union(UserDefaults.standard.stringArray(forKey: Self.toldBillKey) ?? [])).sorted().suffix(40), forKey: Self.toldBillKey) }

    private func refreshPanels(now: Date = Date()) {
        readSubscriptions(); readPapers()
        // Google adds to the bill a few times a day.
        if cloud != nil, now.timeIntervalSince(billAt) > 600, now.timeIntervalSince(bill?.readAt ?? .distantPast) > (onScreen && tab == .subscriptions ? 3600 : 6 * 3600) { readBill() }
        meter.add(SpeedMeter.counts(), at: now)     // always, so the page has a number when it opens
        if onScreen, tab == .mac, meter.speed != speed { speed = meter.speed }
        readLoad(now)
        if onScreen, tab == .today, span == .today { readPushes(now) }
        readNight(now)
        if onScreen, tab == .today, span == .week, !readingUse, now.timeIntervalSince(useAt) > 20 {
            readingUse = true; useAt = now
            DispatchQueue.global(qos: .userInitiated).async {
                let u = self.usage.load()
                DispatchQueue.main.async { self.use = u; self.readingUse = false }
            }
        }
        if now.timeIntervalSince(diskAt) > (onScreen && tab == .mac ? 8 : 60) {
            diskAt = now
            if !dueCharges().isEmpty || dueBill() != nil { chargeSoon() }
            if !newPapers().isEmpty { paperSoon() }
            DispatchQueue.global(qos: .utility).async {      // macOS can take a tenth of a second to answer
                guard let d = Disk.now() else { return }
                DispatchQueue.main.async {
                    if d != self.disk { self.disk = d }
                    let r = diskAlert(d, told: UserDefaults.standard.integer(forKey: "diskTold"))
                    UserDefaults.standard.set(r.told, forKey: "diskTold")
                    if r.alert { self.diskLow(d) }
                }
            }
        }
        guard onScreen, tab == .today || tab == .mac, !reading.contains(tab), now.timeIntervalSince(read[tab] ?? .distantPast) > (tab == .mac ? 1.5 : 8) else { return }
        let t = tab
        reading.insert(t); read[t] = now
        DispatchQueue.global(qos: .userInitiated).async {
            let servers = t == .mac ? self.mac.servers() : [], work = t == .today ? self.day.load() : []
            DispatchQueue.main.async {
                self.reading.remove(t)
                if t == .mac { self.servers = servers; self.findLeftovers(); self.measureFolders() } else { self.work = work }
            }
        }
    }
    /// The counters take a thousandth of a second. The rest is only read while it can be seen.
    private func readLoad(_ now: Date) {
        let g = LoadMeter.graphics()
        loadMeter.add(ticks: LoadMeter.ticks(), clients: g.clients, busy: g.busy, memory: LoadMeter.memory(), at: now)
        guard onScreen, tab == .mac else { if !apps.isEmpty { apps = [:] }; return }
        var l = loadMeter.load
        l.heat = load.heat; l.throttled = [.serious, .critical].contains(ProcessInfo.processInfo.thermalState)
        if l != load { load = l }
        if !readingFacts, now.timeIntervalSince(factsAt) > 6 {
            readingFacts = true; factsAt = now
            let old = loadFacts
            DispatchQueue.global(qos: .utility).async {
                let heat = LoadMeter.heat(), f = LoadFacts.read(old)
                DispatchQueue.main.async { self.readingFacts = false; self.load.heat = heat; if f != self.loadFacts { self.loadFacts = f } }
            }
        }
        if let k = openLoad, !readingApps, now.timeIntervalSince(appsAt) > 3.5 {
            readingApps = true; appsAt = now
            DispatchQueue.global(qos: .userInitiated).async {
                let a = self.appReader.read(k)
                DispatchQueue.main.async { self.readingApps = false; if self.openLoad == k { self.apps = [k: steady(a, self.apps[k])] } }
            }
        }
    }
    func lookAgain() { read = [:]; nightAt = Date(); refreshPanels() }

    // MARK: Tonight

    var nightHour: Int?                               // when to ask, nil for never
    var nightSoon: () -> Void = {}
    private(set) var nightAsk: (title: String, text: String)?
    private var nightAt = Date.distantPast, nightRead = Date.distantPast, asking = Set<String>(), askWhenRead = false

    private func readNight(_ now: Date) {
        let shown = onScreen && tab == .today && span == .tonight
        guard shown || now.timeIntervalSince(nightRead) > 30 else { return }
        nightRead = now
        if night?.isOld(now) == true { setNight(nil) }
        let jobs = night.map { Tonight.jobs($0) } ?? []
        if jobs != nightJobs { nightJobs = jobs }
        if Tonight.news(night, jobs, now: now) != nil { nightSoon() }
        if shown {
            let none = Tonight.lineup() == nil, battery = Tonight.onBattery()
            if noLineup != none { noLineup = none }
            if onBattery != battery { onBattery = battery }
            // Passing over the page shouldn't use anything.
            if !none, work != nil, now.timeIntervalSince(nightAt) > 0.8 { findOffers() }
        }
        // Once an evening, and only when someone is there to answer.
        let d = UserDefaults.standard
        guard let evening = Tonight.evening(now, hour: nightHour), d.string(forKey: "nightAsked") != evening, night?.isOver(now) ?? true, !sessions.isEmpty, Tonight.lineup() != nil,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 120 else { return }
        d.set(evening, forKey: "nightAsked")
        DispatchQueue.global(qos: .utility).async {
            let w = self.day.load()
            DispatchQueue.main.async { self.work = w; self.askWhenRead = true; self.findOffers() }
        }
    }
    private func setNight(_ n: Night?) { night = n; UserDefaults.standard.set(n.flatMap { try? JSONEncoder().encode($0) }, forKey: "night") }

    /// Three logs at a time. What was read stays until the session goes on.
    private func findOffers() {
        let l = Tonight.sessions(open: sessions, work: work ?? [], away: away, night: night).prefix(12).map { s in
            let new = NightOffer(session: s); var o = offers.first { $0.id == new.id } ?? new
            o.session.title = s.title; return o
        }
        if l != offers { offers = l }
        if !offersLoaded { offersLoaded = true }
        for o in offers where o.reading && !asking.contains(o.id) && asking.count < 3 {
            if let x = [limits[o.session.provider]?.fiveHour, limits[o.session.provider]?.weekly].compactMap({ $0 }).first(where: { $0.left(Date()) == 0 }) {
                took(o.id) { $0.reading = false; $0.problem = "\(o.session.provider.rawValue) has no usage left" + (x.resets.map { ", back in \(longTime($0.timeIntervalSinceNow))" } ?? "") }
                continue
            }
            asking.insert(o.id)
            DispatchQueue.global(qos: .userInitiated).async {
                let r = Tonight.read(o)
                DispatchQueue.main.async { self.asking.remove(o.id); self.took(o.id) { $0 = r }; self.findOffers() }
            }
        }
        if askWhenRead, asking.isEmpty { askWhenRead = false; nightAsk = Tonight.ask(offers); if nightAsk != nil { nightSoon() } }
    }
    private func took(_ id: String, _ change: (inout NightOffer) -> Void) { if let i = offers.firstIndex(where: { $0.id == id }) { change(&offers[i]) } }

    /// One task in Lineup for each session.
    func startNight(_ picked: [(NightOffer, [String])]) {
        guard !startingNight, !picked.isEmpty, let program = Tonight.lineup() else { return }
        startingNight = true; nightProblem = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let r = picked.map { (o, items) in (o, items.count, Tonight.add(o, items, to: program)) }
            DispatchQueue.main.async {
                self.startingNight = false
                let now = Date(), old = self.night.flatMap { $0.isOver(now) ? nil : $0 }
                let new = r.compactMap { (o, n, a) in (try? a.get()).map { Night.Task(id: $0, session: o.session.id, project: o.session.project, count: n) } }
                for case (let o, _, .failure(let e)) in r { self.nightProblem = "\(o.session.project): \(e.text)"; break }
                guard !new.isEmpty else { return }
                self.setNight(Night(at: now, tasks: (old?.tasks ?? []) + new))
                self.nightJobs = Tonight.jobs(self.night!); self.findOffers()
                Self.openLineup(program, show: false)
            }
        }
    }
    /// Lineup is a menu bar app, so opening it shows nothing. Asked again while it runs, it shows its list.
    static func openLineup(_ program: String, show: Bool) {
        let app = URL(fileURLWithPath: program).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let runs = Bundle(url: app)?.bundleIdentifier.map { !NSRunningApplication.runningApplications(withBundleIdentifier: $0).isEmpty } ?? false
        guard show || !runs else { return }
        let c = NSWorkspace.OpenConfiguration(); c.activates = false
        NSWorkspace.shared.openApplication(at: app, configuration: c) { _, _ in if show, !runs { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { NSWorkspace.shared.openApplication(at: app, configuration: c) } } }
    }
    /// What to say at the notch. Each only once.
    func takeNightNews() -> (title: String, text: String, good: Bool)? {
        if let n = Tonight.news(night, nightJobs) { var x = night!; x.told = true; setNight(x); return n }
        if let a = nightAsk { nightAsk = nil; return (a.title, a.text, true) }
        return nil
    }

    // MARK: Commits that are only here

    private func readPushes(_ now: Date) {
        guard !readingPushes, now.timeIntervalSince(pushesAt) > 8, !sessions.isEmpty else { return }
        readingPushes = true; pushesAt = now
        let tops = Self.projectFolders(sessions), old = now.timeIntervalSince(reposAt) > 600 ? nil : repos
        DispatchQueue.global(qos: .userInitiated).async {
            let repos = old ?? PushReader.repos(in: tops), list = PushReader.all(repos, names: Self.aliases())
            DispatchQueue.main.async {
                self.readingPushes = false
                if old == nil { self.repos = repos; self.reposAt = now }
                self.take(list)
            }
        }
    }
    private func take(_ list: [Unpushed]) {
        let busy = pushStates.filter { $0.value == .pushing }
        for u in list where self.unpushed?.first(where: { $0.id == u.id })?.head != u.head { pushFailed[u.root] = nil }
        // One that is being pushed stays as it is until that is over.
        let new = list.filter { busy[$0.root] == nil } + (unpushed ?? []).filter { busy[$0.root] != nil }
        unpushed = new.sorted { ($0.at, $1.root) > ($1.at, $0.root) }
        pushed.removeAll { $0.at.timeIntervalSinceNow < -600 }
        var states = busy
        for u in new where u.remote != nil && busy[u.root] == nil {
            let known = checked[u.root] ?? [:], missing = u.commits.map(\.hash).filter { known[$0] == nil }
            states[u.root] = missing.isEmpty ? .ready(PushCheck.sum(u.commits.map(\.hash), known)) : .checking
            if uncheckable[u.root] == u.head { states[u.root] = .ready([Self.unchecked]) }
            else if !missing.isEmpty, pushStates[u.root] != .checking { check(u, missing) }
        }
        if states != pushStates { pushStates = states }
    }
    private static let unchecked = PushFinding(what: "These commits couldn't be checked")
    private func check(_ u: Unpushed, _ missing: [String]) {
        checks.async {
            let found = PushCheck.look(u.root, missing, own: PushCheck.own())
            DispatchQueue.main.async {
                if let found { self.checked[u.root, default: [:]].merge(found) { $1 } }
                // More may have been committed in the meantime. Then this stays and the next look checks the rest.
                let now = self.unpushed?.first { $0.id == u.id } ?? u, known = self.checked[u.root] ?? [:]
                guard self.pushStates[u.root] == .checking else { return }
                if found == nil { self.uncheckable[u.root] = u.head; self.pushStates[u.root] = .ready([Self.unchecked]) }
                else if now.commits.allSatisfy({ known[$0.hash] != nil }) { self.pushStates[u.root] = .ready(PushCheck.sum(now.commits.map(\.hash), known)) }
                else { self.pushStates[u.root] = nil; self.pushesAt = .distantPast }
            }
        }
    }
    /// Only what was checked goes out.
    func push(_ u: Unpushed) {
        guard case .ready? = pushStates[u.root], unpushed?.contains(where: { $0.id == u.id && $0.head == u.head }) == true else { return }
        pushStates[u.root] = .pushing; pushFailed[u.root] = nil
        DispatchQueue.global(qos: .userInitiated).async {
            let problem = Pusher.run(u)
            DispatchQueue.main.async {
                self.pushStates[u.root] = nil; self.pushFailed[u.root] = problem
                if problem == nil {
                    self.unpushed?.removeAll { $0.id == u.id }
                    self.pushed.removeAll { $0.id == u.id }; self.pushed.append(Pushed(root: u.root, name: u.name, count: u.commits.count, server: u.server, page: u.page))
                }
                self.pushesAt = .distantPast
            }
        }
    }

    func testSpeed() {
        guard !testingSpeed else { return }
        testingSpeed = true; testFailed = false
        DispatchQueue.global(qos: .userInitiated).async {
            let r = SpeedTest.run()
            DispatchQueue.main.async {
                self.testingSpeed = false; self.testFailed = r == nil
                guard let r else { return }
                self.speedTest = r; UserDefaults.standard.set(try? JSONEncoder().encode(r), forKey: "speedTest")
            }
        }
    }

    /// Folder sizes change slowly and take minutes to measure, so they are kept for 12 hours.
    private func measureFolders() {
        if foldersAt == nil, let d = UserDefaults.standard.data(forKey: "folders"), let f = try? JSONDecoder().decode([Folder].self, from: d) {
            folders = f; foldersAt = UserDefaults.standard.object(forKey: "foldersAt") as? Date
        }
        guard !measuring, !sessions.isEmpty, -(foldersAt?.timeIntervalSinceNow ?? -.infinity) > 12 * 3600 else { return }
        measuring = true
        let tops = Self.projectFolders(sessions)
        DispatchQueue.global(qos: .utility).async {
            let f = MacReader.folders(projects: tops)
            DispatchQueue.main.async {
                self.folders = f; self.foldersAt = Date(); self.measuring = false
                UserDefaults.standard.set(try? JSONEncoder().encode(f), forKey: "folders"); UserDefaults.standard.set(self.foldersAt, forKey: "foldersAt")
            }
        }
    }

    /// The folders in the home folder that hold projects.
    static func projectFolders(_ sessions: [Session]) -> [String] {
        Set(sessions.compactMap { s -> String? in
            guard s.cwd.hasPrefix(home + "/"), let first = s.cwd.dropFirst(home.count + 1).split(separator: "/").first, !first.hasPrefix("."),
                  !["Library", "Desktop", "Documents", "Downloads"].contains(String(first)) else { return nil }
            return "\(home)/\(first)"
        }).filter { p in var dir: ObjCBool = false; return FileManager.default.fileExists(atPath: p, isDirectory: &dir) && dir.boolValue }.sorted()
    }

    /// Old copies and builds, looked for every 12 hours.
    private func findLeftovers() {
        let d = UserDefaults.standard
        func saved<T: Decodable>(_ k: String, _ t: T.Type) -> T? { d.data(forKey: k).flatMap { try? JSONDecoder().decode(t, from: $0) } }
        if cleanAt == nil {
            leftovers = saved("leftovers", [Leftover].self); kept = saved("kept", [Kept].self) ?? []; cleanAt = d.object(forKey: "cleanAt") as? Date
            moved = saved("moved", [Moved].self) ?? []
        }
        moved = moved.filter { $0.at.timeIntervalSinceNow > -86400 && $0.items.contains { FileManager.default.fileExists(atPath: $0.to) } }
        guard !looking, moving.isEmpty, !sessions.isEmpty, leftovers == nil || -(cleanAt?.timeIntervalSinceNow ?? -.infinity) > 12 * 3600 else { return }
        looking = true
        let tops = Self.projectFolders(sessions) + [CodexSessions.dir + "/worktrees"], open = sessions.map(\.cwd)
        DispatchQueue.global(qos: .background).async {
            let r = Cleaner.look(in: tops, busy: open + MacReader.places())
            DispatchQueue.main.async { self.leftovers = r.found; self.kept = r.kept; self.cleanAt = Date(); self.looking = false; self.saveLeftovers() }
        }
    }
    private func saveLeftovers() {
        let d = UserDefaults.standard, e = JSONEncoder()
        d.set(try? e.encode(leftovers), forKey: "leftovers"); d.set(try? e.encode(kept), forKey: "kept"); d.set(try? e.encode(moved), forKey: "moved"); d.set(cleanAt, forKey: "cleanAt")
    }

    func trash(_ l: Leftover) {
        guard !moving.contains(l.id) else { return }
        moving.insert(l.id)
        let open = sessions.map(\.cwd)
        DispatchQueue.global(qos: .userInitiated).async {
            let r = Cleaner.trash(l, busy: open + MacReader.places())
            DispatchQueue.main.async {
                self.moving.remove(l.id)
                self.leftovers?.removeAll { $0.id == l.id }
                if !r.moved.items.isEmpty { self.moved.insert(r.moved, at: 0) }
                if r.left > 0 { self.kept.append(Kept(project: l.project, path: l.paths[0], why: "\(r.left) changed since they were found")) }
                self.saveLeftovers()
            }
        }
    }
    func putBack(_ m: Moved) {
        DispatchQueue.global(qos: .userInitiated).async {
            let left = Cleaner.putBack(m)
            DispatchQueue.main.async {
                self.moved = self.moved.compactMap { o in
                    guard o.at == m.at else { return o }
                    var o = o; o.items = left
                    return left.isEmpty ? nil : o
                }
                if left.count < m.items.count { self.cleanAt = .distantPast }       // look again
                self.saveLeftovers()
            }
        }
    }

    func stop(_ s: Server, force: Bool, done: @escaping () -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            MacReader.stop(s, force: force)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { self.mac.forgetContainers(); self.lookAgain(); done() }
        }
    }

    /// The saved limits, or nil if the file hasn't changed since the last look.
    func loadLimits() -> Limits? {
        let path = home + "/.claude.json"
        let date = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
        guard date != configDate else { return nil }
        configDate = date
        return json(path).flatMap(parseLimits)
    }

    /// Marks sessions that ran out of usage and can go on, and picks out the
    /// ones not reported yet. Remembered on disk, so a restart doesn't repeat them.
    private func checkUsage(_ list: [Session], now: Date = Date()) -> ([Session], [Session]) {
        var list = list, new: [Session] = []
        for i in list.indices where list[i].outOfUsage && now.timeIntervalSince(list[i].since) < 8 * 86400 {
            let s = list[i], key = "\(s.id) \(Int(s.since.timeIntervalSince1970))", l = limits[s.provider]?.of(s)
            if let l, l.asOf > s.since, [l.fiveHour, l.weekly].contains(where: { $0?.left(now) == 0 }) { sawEmpty.insert(key) }
            if told[key] == nil {
                guard usageIsBack(l, since: s.since, sawEmpty: sawEmpty.contains(key), now: now) else { continue }
                told[key] = now.timeIntervalSince1970
                told = told.filter { now.timeIntervalSince1970 - $0.value < 30 * 86400 }
                UserDefaults.standard.set(told, forKey: "told")
                new.append(s)
            }
            list[i].usageIsBack = true
            list[i].detail = "\(s.provider.rawValue) usage is back, ready to continue"
            if now.timeIntervalSince1970 - (told[key] ?? 0) < 86400 { list[i].state = .needsYou }
        }
        return (new.isEmpty && !list.contains(where: \.usageIsBack) ? list : Self.sorted(list), new)
    }

    private func take(_ new: Limits?, _ p: Provider) {
        if let new, new.asOf > limits[p]?.asOf ?? .distantPast { limits[p] = new }
    }

    /// Refresh the limits at the start, every 2 minutes while the board is open
    /// and every 10 while a session is working or out of usage. When one of those
    /// is waiting, also right after a reset. Otherwise they hardly change.
    private func askIfOld(_ p: Provider) {
        let now = Date(), l = limits[p], age = now.timeIntervalSince(l?.asOf ?? .distantPast)
        let reset = [l?.fiveHour, l?.weekly, l?.other?.fiveHour, l?.other?.weekly].contains { ($0?.resets ?? .distantFuture) < now }
        let working = sessions.contains { $0.provider == p && $0.state == .working }
        let waiting = sessions.contains { $0.provider == p && $0.outOfUsage && !$0.usageIsBack && ($0.since > l?.asOf ?? .distantPast || reset || age > 600) }
        guard now > nextAsk[p] ?? .distantPast,
              waiting || onScreen && (age > 120 || reset) || (working || nextAsk[p] == nil) && age > 600 else { return }
        nextAsk[p] = now.addingTimeInterval(120)
        DispatchQueue.global(qos: .utility).async {
            let new = p == .codex ? UsageRequest.codex() : p == .antigravity ? UsageRequest.antigravity() : nil, ok = p == .claude ? UsageRequest.claude() : new != nil
            DispatchQueue.main.async {
                self.take(new, p)
                if ok { self.refresh() } else { self.nextAsk[p] = Date().addingTimeInterval(p == .antigravity ? 1800 : 600) }
            }
        }
    }

    func count(_ s: SessionState) -> Int { sessions.filter { $0.state == s }.count }

    /// Blocking read of everything. Runs on the background queue.
    func load(now: Date = Date(), agents: Bool = true) -> [Session] {
        Self.sorted(loadClaude(now: now, agents: agents) + codex.load(now: now) + Antigravity.shared.sessions(now: now))
    }

    private static func sorted(_ l: [Session]) -> [Session] {
        l.sorted { ($0.state.rawValue, -$0.since.timeIntervalSince1970) < ($1.state.rawValue, -$1.since.timeIntervalSince1970) }
    }

    /// What each agent is doing, from its own log. Read only while the board is open.
    private func addActivity(_ tasks: [BackgroundTask], session path: String) -> [BackgroundTask] {
        tasks.map { t in
            guard t.kind == .agent, !t.id.hasPrefix("toolu_") else { return t }
            let r = agentLogs[t.id] ?? Reader(path: (path as NSString).deletingPathExtension + "/subagents/agent-\(t.id).jsonl")
            agentLogs[t.id] = r
            r.update()
            var t = t
            t.activity = r.state.activity
            return t
        }
    }

    private func loadClaude(now: Date, agents: Bool) -> [Session] {
        let dir = home + "/.claude/sessions"
        let files = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".json") }
        let live = files.compactMap { json("\(dir)/\($0)") }.filter(Self.isLive)
        let ids = Set(live.compactMap { $0["sessionId"] as? String })
        readers = readers.filter { ids.contains($0.key) }
        for id in ids {
            if readers[id] == nil, let p = Self.transcriptPath(id) { readers[id] = Reader(path: p) }
        }
        // Transcripts can be hundreds of MB, so the first read uses several cores.
        let all = Array(readers.values)
        DispatchQueue.concurrentPerform(iterations: all.count) { all[$0].update() }
        let pool = readers.values.flatMap { $0.state.runs }
        let log = home + "/.claude/session-manager/var/session-manager.log"
        let written = (try? FileManager.default.attributesOfItem(atPath: log))?[.modificationDate] as? Date
        if written != alertsDate { alerts = Self.readAlerts(log); alertsDate = written }
        let aliases = Self.aliases()

        var running = Set<String>()
        defer { agentLogs = agentLogs.filter { running.contains($0.key) } }
        return live.compactMap { s -> Session? in
            guard let id = s["sessionId"] as? String, let pid = s["pid"] as? Int else { return nil }
            let cwd = s["cwd"] as? String ?? "", root = Self.root(cwd)
            let ms = (s["statusUpdatedAt"] ?? s["updatedAt"] ?? s["startedAt"]) as? Double ?? 0
            let since = Date(timeIntervalSince1970: ms / 1000)
            let r = readers[id]
            let started = Date(timeIntervalSince1970: (s["startedAt"] as? Double ?? 0) / 1000)
            var tasks = helpers(r?.state, since: started, now: now)
            if agents, let r { tasks = addActivity(tasks, session: r.path) }
            running.formUnion(tasks.map(\.id))
            let status = s["status"] as? String ?? "idle", idle = status == "idle"
            // Opening an old session again sets a new time, but nothing new came up.
            let asked = idle ? min(since, r?.state.moved ?? since) : status == "waiting" ? since : max(since, alerts[id]?.attention ?? since)
            let (state, detail, eta) = classify(status: status, since: since, now: now,
                                                transcript: r?.state, lastWrite: r?.lastWrite,
                                                alerts: alerts[id] ?? Alerts(), pool: pool, background: tasks,
                                                stopped: r?.state.outOfUsage == true ? "Ran out of Claude usage before finishing" : nil,
                                                waitingFor: s["waitingFor"] as? String)
            let inBackground = idle && state == .working
            return Session(id: id, provider: .claude, pid: Int32(pid), project: aliases[root] ?? (root as NSString).lastPathComponent,
                           title: s["name"] as? String ?? "", detail: detail, state: state,
                           since: inBackground ? tasks[0].started : since, eta: eta, inBackground: inBackground,
                           cwd: cwd, inVSCode: s["entrypoint"] as? String == "claude-vscode", outOfUsage: idle && r?.state.outOfUsage == true,
                           helpers: tasks, ended: idle, interrupted: r?.state.interrupted == true,
                           waiting: status == "waiting", changed: since, asked: asked)
        }
    }

    /// Whether an open session with this id is one the board shows.
    static func isOpen(_ id: String) -> Bool {
        let dir = home + "/.claude/sessions"
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).contains { f in
            f.hasSuffix(".json") && json("\(dir)/\(f)").map { $0["sessionId"] as? String == id && isLive($0) } ?? false
        }
    }

    /// The process still runs, and it isn't a newer one that reused the number.
    static func isLive(_ s: [String: Any]) -> Bool {
        guard let pid = s["pid"] as? Int, s["kind"] as? String ?? "interactive" == "interactive",
              !((s["entrypoint"] as? String ?? "").hasPrefix("sdk-")) else { return false }
        var info = proc_bsdinfo()
        let n = proc_pidinfo(Int32(pid), PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size))
        guard n > 0 else { return false }
        guard let started = s["startedAt"] as? Double else { return true }
        return Double(info.pbi_start_tvsec) <= started / 1000 + 60
    }

    static func transcriptPath(_ id: String) -> String? {
        let dir = home + "/.claude/projects"
        return ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? [])
            .map { "\(dir)/\($0)/\(id).jsonl" }.first { FileManager.default.fileExists(atPath: $0) }
    }

    /// Project names set in the session manager.
    static func aliases() -> [String: String] { json(home + "/.claude/session-manager/var/state.json")?["aliases"] as? [String: String] ?? [:] }

    static func root(_ cwd: String) -> String {
        var d = cwd
        while d.count > 1, d != home {
            if FileManager.default.fileExists(atPath: d + "/.git") { return d }
            d = (d as NSString).deletingLastPathComponent
        }
        return cwd
    }

    /// Permission prompts and errors, from the session manager's log.
    static func readAlerts(_ path: String) -> [String: Alerts] {
        guard let h = FileHandle(forReadingAtPath: path) else { return [:] }
        defer { try? h.close() }
        let size = (try? h.seekToEnd()) ?? 0
        try? h.seek(toOffset: size > 65536 ? size - 65536 : 0)
        let text = String(decoding: (try? h.readToEnd()) ?? Data(), as: UTF8.self)
        return parseAlerts(text)
    }
}

func parseAlerts(_ log: String) -> [String: Alerts] {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd HH:mm:ss"
    var out: [String: Alerts] = [:]
    for line in log.split(separator: "\n") {
        let bad = line.contains("[stop-failure]"), ask = line.contains("(attention") || line.contains(" attention")
        guard bad || ask, let t = f.date(from: String(line.prefix(19))),
              let r = line.range(of: #"[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}"#, options: .regularExpression) else { continue }
        let id = String(line[r])
        if bad { out[id, default: Alerts()].error = t } else { out[id, default: Alerts()].attention = t }
    }
    return out
}

/// Brings the window that holds a session to the front.
enum Opener {
    static func open(_ s: Session) {
        // There is no link to one conversation. The editor can at least show the folder.
        if !s.app.isEmpty, let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: s.app) {
            if s.app.hasSuffix("-ide"), !s.cwd.isEmpty { NSWorkspace.shared.open([URL(fileURLWithPath: s.cwd)], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) }
            else { NSWorkspace.shared.openApplication(at: app, configuration: NSWorkspace.OpenConfiguration()) }
            return
        }
        if s.inVSCode, let target = window(for: s.cwd),
           let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.microsoft.VSCode") {
            NSWorkspace.shared.open([target], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
            return
        }
        var pid = s.pid
        while pid > 1 {
            if let a = NSRunningApplication(processIdentifier: pid), a.activationPolicy == .regular { a.activate(); return }
            var info = proc_bsdinfo()
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, Int32(MemoryLayout<proc_bsdinfo>.size)) > 0 else { return }
            pid = Int32(info.pbi_ppid)
        }
    }

    /// The open VS Code folder or workspace file that contains `cwd`.
    static func window(for cwd: String) -> URL? {
        let state = json(home + "/Library/Application Support/Code/User/globalStorage/storage.json")?["windowsState"] as? [String: Any]
        var windows = state?["openedWindows"] as? [[String: Any]] ?? []
        if let last = state?["lastActiveWindow"] as? [String: Any] { windows.append(last) }
        var best: (URL, Int)?
        func consider(_ folder: String, _ target: URL) {
            guard cwd == folder || cwd.hasPrefix(folder + "/"), folder.count > (best?.1 ?? 0) else { return }
            best = (target, folder.count)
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
