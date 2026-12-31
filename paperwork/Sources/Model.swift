import AppKit
import SwiftUI
import Combine

enum Tab: String, CaseIterable { case jobs = "Jobs", invoices = "Invoices", profile = "Profile", settings = "Settings"
    var icon: String { switch self { case .jobs: return "briefcase"; case .invoices: return "doc.text"; case .profile: return "person.text.rectangle"; case .settings: return "gearshape" } }
}

/// What was just done, with a way back.
struct Note: Equatable { var text: String, canUndo = false, isProblem = false; let id = UUID() }

@MainActor final class Model: ObservableObject {
    @Published var tab = Tab.invoices { didSet { if tab == .settings, oldValue != .settings { settings = oldValue } } }
    @Published var settings = Tab.jobs              // which of the settings, at first those of the page you came from
    @Published var details = Details() { didSet { if details != oldValue { save("details.json", details); refresh() } } }
    @Published var invoices: [Invoice] = [] { didSet { if invoices != oldValue { save("invoices.json", invoices); refresh() } } }
    @Published var evening = Evening() { didSet { if evening != oldValue { save("evening.json", evening) } } }
    var isSeen: () -> Bool = { false }              // the page is in front of someone
    @Published var names: [String: String] = [:] { didSet { if names != oldValue { save("names.json", names); refresh() } } }
    @Published var hidden: Set<String> = [] { didSet { if hidden != oldValue { save("hidden.json", hidden.sorted()); refresh() } } }
    @Published var calendars: Set<String> = [] { didSet { if calendars != oldValue { save("calendars.json", calendars.sorted()); readMeetings() } } }
    @Published var log = WorkLog()
    @Published var meetings: [Meeting] = []
    @Published var finds: [Find] = []               // not on an invoice yet
    @Published var updates: [Update] = []           // new hours for rows of the open one
    @Published var syncing = false
    @Published var openID: UUID?
    @Published var openedFind: String?
    @Published var note: Note?
    @Published var reading = false
    @Published var calendarOn = false
    @Published var calendarRefused = false
    @Published var signature: CGImage?
    @Published var askDelete: UUID?
    @Published var opensAtLogin = false
    let profile = ProfileModel(), jobs = JobsModel()
    var isSample = false
    var toggleLogin: () -> Void = {}
    var copy: (String) -> Void = { NSPasteboard.general.clearContents(); NSPasteboard.general.setString($0, forType: .string) }
    var discard: (String) -> Void = { try? FileManager.default.trashItem(at: URL(fileURLWithPath: $0), resultingItemURL: nil) }
    private var before: [Invoice]?, noteTimer: Timer?, looking = false, readAt = Date.distantPast, waiting: [() -> Void] = [], links = Set<AnyCancellable>()

    init() {
        for p in [profile.objectWillChange, jobs.objectWillChange] { p.sink { [weak self] _ in self?.objectWillChange.send() }.store(in: &links) }
        jobs.resumeFolder = { [weak self] in self?.profile.saved.paths.resumes ?? "" }
    }

    // MARK: Files

    func load() {
        details = Files.read("details.json", Details.self) ?? Details()
        invoices = Files.read("invoices.json", [Invoice].self) ?? []
        evening = Files.read("evening.json", Evening.self) ?? Evening()
        names = Files.read("names.json", [String: String].self) ?? [:]
        hidden = Set(Files.read("hidden.json", [String].self) ?? [])
        calendars = Set(Files.read("calendars.json", [String].self) ?? [])
        log = Files.read("work.json", WorkLog.self) ?? WorkLog()
        signature = (try? Data(contentsOf: Files.url("signature.png"))).flatMap(picture)
        openID = (invoices.filter(\.isDraft).max { $0.number < $1.number } ?? newest)?.id
        profile.load(); jobs.load(); keepToday()
        refresh()
    }
    private func save<T: Encodable>(_ name: String, _ v: T) {
        guard !isSample else { return }
        if !Files.write(name, v) { tell("Couldn't save. Is the disk full?", problem: true) }
    }

    // MARK: Work and meetings

    var roots: [String] { details.workFolders.map(full) }
    func readWork(_ then: @escaping () -> Void = {}) {
        if reading { waiting.append(then); return }
        guard !isSample, Date().timeIntervalSince(readAt) > 20 else { return then() }
        reading = true; readAt = Date()
        let roots = roots, old = log
        DispatchQueue.global(qos: .utility).async {
            var l = old; l.update(roots: roots)
            DispatchQueue.main.async { [self] in
                reading = false
                if l != old { log = l; if !Files.write("work.json", l) { tell("Couldn't save the work log", problem: true) } }
                readMeetings(); profile.look(); then()
                let l = waiting; waiting = []; l.forEach { $0() }
            }
        }
    }
    func readAgain() { readAt = .distantPast; readWork() }
    /// A draft that was started last week is still about everything until today.
    private func keepToday() { for i in invoices.indices where invoices[i].isDraft && invoices[i].picked != true && invoices[i].date < .today { invoices[i].date = .today } }
    func readMeetings() {
        guard !isSample else { return refresh() }
        keepToday()
        calendarOn = Calendars.isAllowed; calendarRefused = Calendars.wasRefused
        let days = [open].compactMap { $0 }
        meetings = days.flatMap { Calendars.meetings(from: $0.start, to: $0.until, chosen: calendars) }
        refresh()
    }
    func connectCalendar() {
        if Calendars.wasRefused { NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Calendars")!); return }
        Calendars.ask { ok in
            if ok, self.calendars.isEmpty { self.tab = .settings; self.tell("Now choose which calendars have your meetings") }
            self.readMeetings()
        }
    }
    func refresh() {
        var l: (updates: [Update], new: [Find]) = ([], [])
        if let v = open, v.takesWork { l = Finds.split(Finds.all(v, others: invoices, log: log, meetings: meetings, roots: roots, names: names, hidden: hidden), v) }
        if l.new != finds { finds = l.new }; if l.updates != updates { updates = l.updates }
    }

    // MARK: Every evening

    /// The one look at your work in the evening. `told` stays until you see it. `key` is what was told last, so the same hours aren't told again.
    struct Evening: Codable, Equatable { var looked: Date?, told: Date?, text = "", detail = "", key = "" }
    /// Asked every minute.
    func look(_ now: Date = Date()) {
        guard !isSample, !looking, !invoices.isEmpty, !roots.isEmpty || calendarOn, Clock.isDue([details.lookAt], last: evening.looked, now) else { return }
        looking = true; readAt = .distantPast
        readWork { [weak self] in self?.looking = false; self?.tellWork() }
    }
    private func tellWork() {
        guard let last = newest else { return }
        let v = last.takesWork ? last : after(last), met = Calendars.isAllowed ? Calendars.meetings(from: v.start, to: v.until, chosen: calendars) : []
        let l = Finds.split(Finds.all(v, others: invoices, log: log, meetings: met, roots: roots, names: names, hidden: hidden), v), h = l.updates.map(\.hours).reduce(0, +) + l.new.map(\.hours).reduce(0, +)
        var e = evening; e.looked = .whole
        let key = "\(v.number) \(hoursText(h)) \(hoursText(v.rows.flatMap(\.from.values).reduce(0, +)))"
        if h > 0, key != e.key, !isSeen() {
            let n = l.updates.compactMap { u in v.rows.first { $0.id == u.row }?.name } + l.new.map { names[$0.id] ?? ($0.kind == .work ? ($0.place as NSString).lastPathComponent : $0.name) }
            e.told = .whole; e.text = "\(hoursText(h)) h of new work for invoice \(padded(v.number))"; e.detail = n.count > 3 ? n.prefix(2).joined(separator: ", ") + " and \(n.count - 2) more" : n.joined(separator: ", ")
        }
        e.key = h > 0 ? key : ""; evening = e
    }
    /// Seeing the page is enough.
    func looked() { evening.told = nil }
    /// From Topside: to the invoice it is about.
    func showNews() { if evening.told != nil, let v = newest, v.takesWork { show(v.id) } }

    // MARK: Invoices

    var sorted: [Invoice] { invoices.sorted { ($0.number, $0.date) > ($1.number, $1.date) } }
    var newest: Invoice? { sorted.first }
    var draft: Invoice? { sorted.first(where: \.isDraft) }
    var open: Invoice? { openID.flatMap { id in invoices.first { $0.id == id } } }
    /// Not before the last one is a month old.
    var due: Day? { let l = sorted.first { !$0.isDraft }; return l.map { nextDue(after: $0.date, on: details.dueDay) } }

    func show(_ id: UUID) { openID = id; tab = .invoices; openedFind = nil; askDelete = nil; readMeetings() }
    func create() {
        if let d = draft { return show(d.id) }
        let v = after(newest); invoices.append(v); show(v.id)
    }
    /// One that was sent before its date leaves the days after that for the next.
    private func after(_ last: Invoice?) -> Invoice { Invoice(number: (last?.number ?? 0) + 1, date: .today, start: last.map { min($0.date, $0.sent ?? $0.date) } ?? Day.today.adding(-1, .month)) }
    /// Changes the open invoice.
    func edit(_ f: (inout Invoice) -> Void) { if let id = openID { change(id, f) } }
    /// Of those from before, only what is about the money.
    private func change(_ id: UUID, money: Bool = false, _ f: (inout Invoice) -> Void) {
        guard let i = invoices.firstIndex(where: { $0.id == id }), money || !invoices[i].imported else { return }
        var v = invoices[i]; f(&v)
        if v != invoices[i] { invoices[i] = v }
    }
    func addRow(_ name: String = "") {
        edit { v in
            let r = Row(name: name, rate: details.rate)
            if !name.isEmpty, let i = v.rows.firstIndex(where: \.isBlank) { v.rows[i].name = name } else { v.rows.append(r) }
        }
    }
    func removeRow(_ id: UUID) {
        guard let r = open?.rows.first(where: { $0.id == id }) else { return }
        if r.isBlank { edit { $0.rows.removeAll { $0.id == id } }; return }
        undoable("Removed \(r.name.isEmpty ? "a row" : r.name)") { edit { $0.rows.removeAll { $0.id == id } } }
    }
    func move(_ id: UUID, by n: Int) { edit { v in
        guard let i = v.rows.firstIndex(where: { $0.id == id }), v.rows.indices.contains(i + n) else { return }
        v.rows.swapAt(i, i + n)
    } }
    /// A project keeps the name it was given.
    func renamed(_ id: UUID) {
        guard let r = open?.rows.first(where: { $0.id == id }), let p = Finds.project(of: r) else { return }
        let n = r.name.trimmingCharacters(in: .whitespaces)
        if !n.isEmpty, n != Finds.defaultName(p) { names[p] = n }
    }
    func add(_ f: Find) { edit { _ = Finds.add(f, to: &$0, rate: details.rate) }; openedFind = nil }
    func addAll() { let l = finds; undoable("Added \(count(l.count, "row"))") { for f in l { edit { _ = Finds.add(f, to: &$0, rate: details.rate) } } } }
    /// Reads everything again and brings the rows that came from it up to date. What is new stays below, to choose from.
    func sync() {
        guard let id = openID, let v = open, v.takesWork, !syncing else { return }
        syncing = true; readAt = .distantPast
        readWork { [weak self] in
            guard let self else { return }
            syncing = false
            if openID == id { take(updates) }
        }
    }
    func take(_ l: [Update]) {
        let below = finds.isEmpty ? "" : ". \(count(finds.count, "new thing")) below"
        guard !l.isEmpty else { return tell(finds.isEmpty ? "Everything is up to date" : "No new hours for these rows\(below)") }
        let name = l.count == 1 ? open?.rows.first { $0.id == l[0].row }?.name ?? "" : "\(l.count) rows"
        undoable("Added \(hoursText(l.map(\.hours).reduce(0, +))) h to \(name)\(below)") { edit { v in for u in l { _ = Finds.add(u.find, to: &v, rate: details.rate) } } }
    }
    /// As it is in the PDF.
    func backToSaved() {
        guard let v = open, let s = v.saved, v.isChanged else { return }
        undoable("Invoice \(padded(s.number)) is as in its PDF again") { edit { $0.number = s.number; $0.date = s.date; $0.rows = s.rows } }
        readMeetings()
    }
    /// Only the names. The hours are different every month.
    func copyRows(_ from: Invoice) {
        let used = Set((open?.rows ?? []).map { $0.name.lowercased() }), l = from.rows.filter { !used.contains($0.name.lowercased()) }
        guard !l.isEmpty else { return tell("Those rows are here already") }
        undoable("Copied \(count(l.count, "row")) from invoice \(padded(from.number)). Fill in the hours") { edit { v in v.rows.removeAll(where: \.isBlank); v.rows += l.map { Row(name: $0.name, rate: $0.rate) } } }
    }
    func delete(_ id: UUID) {
        guard let v = invoices.first(where: { $0.id == id }) else { return }
        askDelete = nil
        undoable("Removed invoice \(padded(v.number))" + (v.saved == nil ? "" : ". Its PDF is still there")) { invoices.removeAll { $0.id == id } }
        if openID == id { openID = newest?.id; readMeetings() }
    }

    func pdf(_ v: Invoice) -> Data { Page.pdf(v, details, signature: signature) }
    func savePDF() {
        guard var v = open, !v.imported else { return }
        if let p = v.problem(others: invoices) { return tell(p, problem: true) }
        v.rows.removeAll(where: \.isBlank)
        let fm = FileManager.default, dir = full(details.folder), path = dir + "/" + details.fileName(v.number)
        do {
            try fm.createDirectory(atPath: dir, withIntermediateDirectories: true)
            let mine = v.saved.map { full($0.file) == path } ?? false
            if fm.fileExists(atPath: path) {
                // A file of that name that isn't from here is left alone.
                guard mine else { return tell("\(details.fileName(v.number)) is there already, and isn't from here", problem: true) }
                discard(path)
            }
            try pdf(v).write(to: URL(fileURLWithPath: path), options: .withoutOverwriting)
            // With another number it gets another name, and the one before would be left over.
            if let old = v.saved.map({ full($0.file) }), old != path, fm.fileExists(atPath: old), !invoices.contains(where: { $0.id != v.id && $0.saved.map { full($0.file) } == old }) { discard(old) }
        } catch { return tell("Couldn't save the PDF in \(tilde(dir))", problem: true) }
        if v.paid == nil, v.saved == nil || v.isChanged { v.sent = nil; v.asked = nil }       // this PDF is another one than what was sent
        v.saved = .init(at: .whole, file: tilde(path), number: v.number, date: v.date, rows: v.rows)
        edit { $0 = v }
        tell("Saved \((path as NSString).lastPathComponent)")
    }
    func markSent() {
        guard let v = open, v.saved != nil, v.sent == nil else { return }
        if v.isChanged { return tell("Save it again first, so the PDF has your changes", problem: true) }
        undoable("Invoice \(padded(v.number)) is sent") { edit { $0.sent = .today } }
    }
    func markUnsent() { edit { $0.sent = nil; $0.paid = nil; $0.asked = nil }; tell("Invoice \(padded(open?.number ?? 0)) is waiting to be sent") }

    // MARK: The money

    /// Sent and not paid yet, the oldest first. The last one is always there when you want a reminder every month.
    var unpaid: [Invoice] { let last = details.remindDay == nil ? nil : lastUnpaid?.id; return invoices.filter { $0.isWaiting || $0.id == last }.sorted { ($0.went!, $0.number) < ($1.went!, $1.number) } }
    /// The last one that went out, while its money isn't here. It can be one from before Paperwork.
    var lastUnpaid: Invoice? { (invoices.filter(\.isWaiting) + sorted.filter { $0.went != nil }.prefix(1).filter { $0.paid == nil }).max { $0.number < $1.number } }
    /// The reminder of every month. It starts from now on, so typing a day that has passed doesn't set it off.
    func remind(on day: Int?, at: Int) { var d = details; d.remindDay = day.map { min(31, max(1, $0)) }; d.remindAt = at; d.remindSince = .whole; details = d }
    /// When to ask for the money of this one: the last moment that has passed, or else the next one. `time` is set for the reminder of every month.
    func toAsk(_ v: Invoice, _ now: Date = Date()) -> (at: Date, time: Date?)? {
        guard let went = v.went, v.paid == nil else { return nil }
        var l: [(at: Date, time: Date?)] = v.toAsk(after: details.payIn).map { [($0.date, nil)] } ?? []
        if let day = details.remindDay, v.id == lastUnpaid?.id {
            let m = Clock.monthly(day, details.remindAt, now)
            // Not on the day it was sent, and not in the week after you asked.
            for t in [m.last, m.next] where t > details.remindSince && Day(t) > went && (v.asked.map { Day(t) >= $0.adding(7) } ?? true) { l.append((t, t)) }
        }
        return l.filter { $0.at <= now }.max { $0.at < $1.at } ?? l.min { $0.at < $1.at }
    }
    func markPaid(_ id: UUID) {
        guard let v = invoices.first(where: { $0.id == id }), v.went != nil, v.paid == nil else { return }
        undoable("Invoice \(padded(v.number)) is paid") { change(id, money: true) { $0.paid = .today } }
    }
    func markUnpaid() { if let id = openID { change(id, money: true) { $0.paid = nil } }; tell("Invoice \(padded(open?.number ?? 0)) is waiting for the money") }
    /// A few words for the client, to paste into a mail. After that it is quiet for a week.
    func copyReminder(_ id: UUID) {
        guard let v = invoices.first(where: { $0.id == id }), let s = v.went, v.paid == nil else { return }
        copy("Hello,\n\nInvoice \(padded(v.number)) for \(money(v.total)), \(v.imported ? "dated" : "which I sent on") \(s.short()), doesn't seem to be paid yet. Could you check when it will be? I can send it again if you need it.\n\nThank you,\n\(details.name)")
        undoable("Copied. If it isn't paid by \(Day.today.adding(7).short()), you are told again") { change(id, money: true) { $0.asked = .today } }
    }
    func reveal(_ v: Invoice) {
        guard let f = v.saved?.file, FileManager.default.fileExists(atPath: full(f)) else { return tell("The PDF isn't there any more. Save it again", problem: true) }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: full(f))])
    }

    /// Reads invoices that were made elsewhere. Numbers that exist are left alone, except that the higher of two versions wins.
    func importOld(_ paths: [String]) -> String {
        let read = paths.sorted().compactMap { p in OldInvoice.read(p).map { (p, $0) } }
        var all = invoices, new = Set<Int>()
        for (_, o) in read {
            if let i = all.firstIndex(where: { $0.number == o.invoice.number }) {
                if all[i].imported, o.invoice.total > all[i].total { let v = all[i]; all[i] = o.invoice; all[i].paid = v.paid; all[i].asked = v.asked; new.insert(o.invoice.number) }
            } else { all.append(o.invoice); new.insert(o.invoice.number) }
        }
        let l = all.filter(\.imported).sorted { $0.number < $1.number }
        for (a, b) in zip(l, l.dropFirst()) where b.number == a.number + 1 { if let i = all.firstIndex(where: { $0.id == b.id }) { all[i].start = a.date } }
        invoices = all
        if let (path, last) = read.max(by: { $0.1.invoice.number < $1.1.invoice.number }) {
            if details.isEmpty { var d = last.details; d.folder = details.folder; d.file = details.file; d.workFolders = details.workFolders; d.dueDay = Int(last.invoice.date.text.suffix(2)) ?? 18; details = d }
            if signature == nil, let s = OldInvoice.signature(path) { setSignature(s) }
        }
        if open == nil { openID = newest?.id }
        let bad = paths.count - read.count, odd = read.flatMap(\.1.warnings)
        return new.isEmpty && bad == 0 ? "Those invoices are here already" : "Read \(count(new.count, "invoice"))" + (bad > 0 ? ", couldn't read \(bad)" : "") + (odd.isEmpty ? "" : ". " + odd[0])
    }
    func setSignature(_ s: CGImage?) {
        signature = s
        guard !isSample else { return }
        if let s, let d = pngData(s) { Files.write("signature.png", data: d) } else { try? FileManager.default.removeItem(at: Files.url("signature.png")) }
    }

    // MARK: Notes

    func tell(_ s: String, problem: Bool = false) { before = nil; show(Note(text: s, isProblem: problem)) }
    private func undoable(_ s: String, _ f: () -> Void) { let old = invoices; f(); before = old; show(Note(text: s, canUndo: true)) }
    private func show(_ n: Note) {
        note = n; noteTimer?.invalidate()
        noteTimer = .scheduledTimer(withTimeInterval: n.canUndo ? 10 : 6, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.note = nil } }
    }
    func undo() { if let b = before { invoices = b; before = nil; note = nil; if open == nil { openID = newest?.id } } }

    // MARK: What needs you

    /// Also read by Topside. `from` is the first day it counts.
    /// `title` and `detail` are for a notification, `at` is when a search in the evening ended, and `time` is when you want to be told, for the reminder of every month.
    struct Need: Codable, Equatable {
        var text: String, page: String, from: Day
        var title: String?, detail: String?, at: Date?, time: Date?
        var key: String { (time ?? at).map { "\(text) \($0.timeIntervalSince1970)" } ?? text }
    }
    var needs: [Need] { needs(Date()) }
    func needs(_ now: Date) -> [Need] {
        var l: [Need] = []
        if let at = evening.told { l.append(Need(text: evening.text, page: "invoices", from: Day(at), detail: evening.detail, at: at)) }
        // Earlier ones went out before the last one was made.
        if let v = sorted.first(where: { !$0.isDraft }), let d = v.toSend { l.append(Need(text: "\(Day(v.saved!.at) < v.date ? "Sync and send" : "Send") invoice \(padded(v.number))", page: "invoices", from: d)) }
        if let d = due { l.append(Need(text: "Invoice \(padded(draft?.number ?? (newest?.number ?? 0) + 1)) is due", page: "invoices", from: d)) }
        for v in unpaid { if let a = toAsk(v, now) { l.append(Need(text: "Invoice \(padded(v.number)) \(v.asked == nil ? "isn't paid yet" : "still isn't paid")", page: "invoices", from: Day(a.at), detail: a.time.map { _ in "\(v.imported ? "Dated" : "Sent") \(v.went!.short()). Copy a reminder in Paperwork" }, time: a.time)) } }
        return jobs.needs + l + profile.needs
    }
    func current(_ day: Day = .today, now: Date = Date()) -> [Need] { needs(now).filter { $0.from <= day && ($0.time ?? now) <= now } }
}
