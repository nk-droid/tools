import AppKit
import PDFKit
import SwiftUI

// Run as: tests <part> <folder with the fonts>. Everything happens in a temporary folder.
setvbuf(stdout, nil, _IOLBF, 0)
let fm = FileManager.default, part = CommandLine.arguments[1]
let tmp = NSHomeDirectory() + "/Library/Caches/paperwork-tests-" + UUID().uuidString     // work in the usual temporary folders doesn't count
// Asks the real Claude Code to write about a repository, to look at by hand: tests claude <fonts> <repository> <portfolio>
if part == "claude" {
    let r = CommandLine.arguments[3], t = Date(), x = Places.Repo(path: r, name: (r as NSString).lastPathComponent, commits: 1, first: Day("2026-12-01")!, last: .today, about: "")
    print(Writer.write(x, places: Places.read(ProfilePaths(portfolio: CommandLine.arguments[4])), icons: ["package", "phone"], started: { _ in }), "\(Int(-t.timeIntervalSinceNow)) seconds"); exit(0)
}
// Which projects changed a lot, and what Claude Code would write about them: tests update <fonts> <a profile.json> [write]. Changes nothing.
if part == "update" {
    let p = try! Files.decoder.decode(ProfileModel.Saved.self, from: fm.contents(atPath: CommandLine.arguments[3])!).paths, l = Places.read(p), began = Date(), o = Outdated.all(p, places: l)
    for (k, d) in Outdated.written(l).sorted(by: { $0.key < $1.key }) { print(k, "written", d, Places.folder(k, places: l, repos: Places.repos(p)) ?? "no folder") }
    print("\(Int(-began.timeIntervalSinceNow * 1000)) ms"); for x in o { print(x.name, x.about, x.repo.path) }
    if CommandLine.arguments.count > 4 { for x in o { let t = Date(); guard case .done(let w) = Writer.update(x, places: l, started: { _ in }) else { print("failed"); continue }; print("\(Int(-t.timeIntervalSinceNow)) seconds, to check: \(w.unproven), new: \(w.update!.news)"); for q in l where w.canGo(q) { print("\n== \(q.name)"); for c in Insert.changes(q.text, Entry.revised(w, q) ?? "") { print(c.added ? "+" : "-", c.text) } } } }
    exit(0)
}
try! fm.createDirectory(atPath: tmp + "/home/.local/bin", withIntermediateDirectories: true)
setenv("PAPERWORK_USER", tmp + "/home", 1); setenv("PAPERWORK_HOME", tmp + "/data", 1)
Page.fontFolder = URL(fileURLWithPath: CommandLine.arguments[2]); Tiers.file = Page.fontFolder.deletingLastPathComponent().appendingPathComponent("jobs/tiers.csv")

var failed = 0, passed = 0
func check(_ ok: Bool, _ name: String) { print((ok ? "ok    " : "FAIL  ") + name); if ok { passed += 1 } else { failed += 1 } }
func equal<T: Equatable>(_ a: T, _ b: T, _ name: String) { check(a == b, a == b ? name : "\(name): \(a) isn't \(b)") }
func write(_ path: String, _ s: String) { try! fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! s.write(toFile: path, atomically: true, encoding: .utf8) }
func text(_ path: String) -> String { (try? String(contentsOfFile: path, encoding: .utf8)) ?? "" }
func wait(_ seconds: Double = 20, _ done: () -> Bool) -> Bool { let end = Date().addingTimeInterval(seconds); while !done(), Date() < end { RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }; return done() }
func at(_ s: String) -> Double { SessionFile.time(s)! }
/// A repository with someone's name in it.
func repo(_ path: String, _ commits: [(String, String)] = []) {
    try! fm.createDirectory(atPath: path, withIntermediateDirectories: true)
    for a in [["init", "-q", "-b", "main"], ["config", "user.name", "asha"], ["config", "user.email", "asha@example.com"], ["config", "commit.gpgsign", "false"]] { _ = Git.run(path, a) }
    for (when, title) in commits { commit(path, when, title) }
}
func commit(_ path: String, _ when: String, _ title: String, by: String = "asha <asha@example.com>") {
    let p = Process(); p.executableURL = URL(fileURLWithPath: Tool.path("git")!)
    p.arguments = ["-C", path, "commit", "-q", "--allow-empty", "--author", by, "--date", when, "-m", title]; p.environment = ["GIT_COMMITTER_DATE": when, "PATH": "/usr/bin:/bin", "HOME": tmp]
    try! p.run(); p.waitUntilExit()
}

final class Quiet: NSWindow { override var canBecomeKey: Bool { true } }

@MainActor enum Parts {
    static func invoice() {
        // What happens by itself in the evening.
        do {
            func at(_ d: String, _ h: Int, _ m: Int = 0) -> Date { Calendar.current.date(bySettingHour: h, minute: m, second: 0, of: Day(d)!.date)! }
            let two = [18 * 60, 22 * 60], six = at("2026-12-31", 18), ten = at("2026-12-31", 22)
            equal(Clock.passed(two, at("2026-12-31", 17, 59)), nil, "Not before 6 in the evening"); equal(Clock.passed(two, six), six, "At 6"); equal(Clock.passed(two, at("2026-12-31", 21, 59)), six, "Still the first"); equal(Clock.passed(two, at("2026-12-31", 22, 30)), ten, "The second"); equal(Clock.passed(two.reversed(), at("2026-12-31", 22, 30)), ten, "In any order")
            equal(Clock.passed(two, at("2027-01-01", 1)), ten, "A Mac that slept catches up at night"); equal(Clock.passed(two, at("2027-01-01", 5)), nil, "And not in the morning"); equal(Clock.passed([30], at("2027-01-01", 0, 40)), at("2027-01-01", 0, 30), "A time after midnight"); equal(Clock.passed([30], at("2026-12-31", 23)), nil, "Which isn't the one of last night")
            check(Clock.isDue(two, last: nil, six) && Clock.isDue(two, last: at("2026-12-30", 22, 1), six) && Clock.isDue(two, last: at("2026-12-31", 18, 1), ten), "Due at each of them"); check(!Clock.isDue(two, last: six, at("2026-12-31", 21)) && !Clock.isDue(two, last: ten, at("2027-01-01", 9)), "Once")
            equal([17, 18, 22].map { Clock.next(two, at("2026-12-31", $0)) }, [18 * 60, 22 * 60, 18 * 60], "The next one")
            let old = try! JSONDecoder().decode(JobRules.self, from: Data(#"{"on":true,"hour":8,"perDay":2,"roles":"x","avoid":[],"browser":"","watch":[]}"#.utf8)); equal(old.searches, two, "6 and 10 when nothing was chosen"); equal(old.perDay, 2, "The rest is kept"); var r = old; r.searches = [600, 1200]; equal(r.times, [600, 1200], "Or your own"); equal(try! JSONDecoder().decode(Details.self, from: Data("{}".utf8)).lookAt, 20 * 60, "8 for invoices")
        }
        equal(money(35000), "₹35000", "Whole amounts have no decimals"); equal(money(2250.5), "₹2250.50", "Half amounts have two decimals")
        equal(hoursText(4.5), "4.5", "Half hours"); equal(hoursText(4.25), "4.25", "Quarter hours"); equal(hoursText(8), "8", "Whole hours")
        for (t, v) in [("4.5", 4.5), ("4:30", 4.5), ("4h 30m", 4.5), ("4h", 4), ("45m", 0.75), ("4,5", 4.5), (" 7 ", 7), ("0", 0), ("1.5h", 1.5)] as [(String, Double)] { equal(readHours(t), v, "Hours from \(t)") }
        for t in ["", "abc", "-3", "4:75", "1000", "3..4", "four"] { equal(readHours(t), nil, "No hours in \"\(t)\"") }
        equal(nextDue(after: Day("2026-12-18")!, on: 18).text, "2027-01-18", "Due on the same day of the next month"); equal(nextDue(after: Day("2027-01-31")!, on: 31).text, "2027-02-28", "Due on the last day of a short month")
        equal(nextDue(after: Day("2026-11-25")!, on: 18).text, "2026-12-18", "A late invoice doesn't move the next one")
        equal(Day("2026-12-18")!.dotted, "18.12.2026", "The date as it is on the page"); equal(Day(dotted: "18.12.2026"), Day("2026-12-18"), "The date from the page"); equal(Day("2026-02-30"), nil, "There is no 30 February")
        var v = Invoice(number: 9, date: Day("2026-12-18")!, start: Day("2026-11-18")!)
        equal(v.problem(others: []), "Add a row first", "An empty invoice can't be saved")
        v.rows = [Row(name: "Meetings", hours: 4.5), Row(name: "Portal", hours: 7.25, rate: 600), Row()]
        equal(v.total, 6600, "Rows add up"); equal(v.hours, 11.75, "Hours add up"); equal(v.problem(others: []), nil, "A blank row doesn't matter")
        equal(v.problem(others: [Invoice(number: 9, date: v.date, start: v.start)]), "Invoice 09 already exists", "A number is used once")
        v.rows[2].name = "Live"; equal(v.problem(others: []), "One row has no hours", "A row needs hours"); v.rows[2] = Row(hours: 2); equal(v.problem(others: []), "One row has no name", "A row needs a name")
        v.rows.removeLast(); v.saved = .init(at: Date(), file: "", number: 9, date: v.date, rows: v.rows); check(!v.isChanged && !v.isDraft, "Saved is not changed")
        v.rows[0].guess = true; check(!v.isChanged, "What isn't on the page doesn't count as a change"); v.rows[0].hours = 5; check(v.isChanged, "Other hours are a change")
        var d = Details(); d.file = "Marigold Invoice {number}"; equal(d.fileName(16), "Marigold Invoice 16.pdf", "The name of the file"); d.file = "a/b {number}"; equal(d.fileName(3), "a-b 03.pdf", "No folders in the name of the file"); d.file = " "; equal(d.fileName(3), "Invoice 03.pdf", "A file always has a name")
        let old = try? Files.decoder.decode(Details.self, from: Data(#"{"name":"Asha","rate":450,"new":1}"#.utf8)); equal(old?.name, "Asha", "Details from another version"); equal(old?.rate, 450, "The rate from another version"); equal(old?.dueDay, 18, "What is missing has a default")
        equal(full("~/a"), home + "/a", "A path from the home folder"); equal(tilde(home + "/a"), "~/a", "A path with a tilde"); equal(tilde(home + "x/a"), home + "x/a", "Another folder that starts the same")
        equal(Day("2026-12-28")!.short(Day("2027-01-05")!), "28 Dec", "No year for last week"); equal(Day("2026-01-28")!.short(Day("2027-01-05")!), "28 Jan 2026", "The year when it is long ago")
    }

    static func page() {
        func rows(_ n: Int, long: Bool = false) -> [Row] { (0..<n).map { Row(name: long ? "A longer piece of work that needs two lines on the page, \($0)" : "Work \($0)", hours: 1) } }
        for (n, long) in [(0, false), (1, false), (5, false), (10, false), (11, false), (12, false), (13, false), (19, false), (40, false), (90, false), (6, true), (9, true), (10, true), (30, true)] {
            let p = Page.layout(rows(n, long: long)), all = p.flatMap { $0 }
            check(all.map(\.row.name) == rows(n, long: long).map(\.name), "\(n)\(long ? " long" : "") rows are all on the page, in order")
            check(p.allSatisfy { l in zip(l, l.dropFirst()).allSatisfy { a, b in b.y - a.y >= 15 + Double(a.lines.count - 1) * 11 } }, "\(n)\(long ? " long" : "") rows don't touch")
            check(p.dropLast().allSatisfy { $0.last.map { $0.y + Double($0.lines.count - 1) * 11.25 <= 770 } ?? false } && (p.last?.last.map { $0.y + Double($0.lines.count - 1) * 11.25 <= 575 } ?? true), "\(n)\(long ? " long" : "") rows stay above the total")
            check(p.count == 1 || p.last!.count > 0, "The page with the total has a row")
        }
        equal(Page.layout(rows(11)).count, 1, "Eleven rows fit on one page"); check(Page.layout(rows(20)).count == 2, "Twenty rows go on two pages")
        equal(Page.wrap("one two", .regular, width: 500), ["one two"], "Short text stays on one line"); check(Page.wrap(String(repeating: "w", count: 200), .regular, width: 200).count > 3, "A long word is broken"); equal(Page.wrap("a\n\nb", .regular, width: 200), ["a", "", "b"], "Empty lines stay")

        // Written, and read back from the page.
        var v = Invoice(number: 16, date: Day("2027-01-18")!, start: Day("2026-12-18")!)
        v.rows = [Row(name: "Planning Calls", hours: 9), Row(name: "Worked on Ticket Shop", hours: 26.5), Row(name: "Stage Rehearsal (x2)", hours: 4, rate: 650), Row(name: "Emails, small tasks & fixes", hours: 7.25)]
        let d = Sample.details, file = tmp + "/16.pdf"
        try! Page.pdf(v, d, signature: Sample.signature).write(to: URL(fileURLWithPath: file))
        guard let o = OldInvoice.read(file) else { return check(false, "The PDF can be read back") }
        equal(o.invoice.number, 16, "Number read back"); equal(o.invoice.date, v.date, "Date read back"); equal(o.invoice.rows.map(\.name), v.rows.map(\.name), "Names read back"); equal(o.invoice.rows.map(\.hours), v.rows.map(\.hours), "Hours read back"); equal(o.invoice.rows.map(\.rate), v.rows.map(\.rate), "Rates read back"); equal(o.total, v.total, "Total read back"); equal(o.warnings, [], "Amounts agree")
        equal(o.details.name, d.name, "Name read back"); equal(o.details.address, d.address, "Address read back"); equal(o.details.phone, d.phone, "Phone read back"); equal(o.details.email, d.email, "Email read back"); equal(o.details.pan, d.pan, "PAN read back"); equal(o.details.billTo, d.billTo, "Bill to read back"); equal(o.details.bank, d.bank, "Bank details read back"); equal(o.details.declaration, d.declaration, "Declaration read back")
        let s = OldInvoice.signature(file); check(s.map { Double($0.width) / Double($0.height) > 2 && $0.width > 300 } ?? false, "Signature taken from the page")
        check(s.flatMap(pngData).flatMap(picture)?.width == s?.width, "The signature can be saved"); equal(OldInvoice.signature(tmp + "/none.pdf")?.width, nil, "No signature without a file")
        v.rows = rows(40); let many = Page.pdf(v, d); equal(Resume.pages(many), Page.layout(v.rows).count, "The PDF has as many pages as planned")
        write(tmp + "/x.pdf", "not a pdf"); check(OldInvoice.read(tmp + "/x.pdf") == nil, "A broken file isn't an invoice")
        v.rows = [Row(name: "", hours: 1), Row(name: "ünïcode and ₹ and 日本", hours: 1)]; check(!Page.pdf(v, Details()).isEmpty, "Without any details it still draws")
    }

    static func log() {
        func m(_ s: Double, _ f: String) -> WorkLog.Moment { .init(at: s * 60, folder: f) }
        let s = WorkLog.spent([m(0, "a"), m(10, "b"), m(12, "a"), m(40, "a"), m(100, "b")])
        equal(s.map { $0.seconds / 60 }, [10, 2, 28, 10, 10], "Time goes to the folder that was asked in, and breaks don't count"); check(s.map(\.seconds).reduce(0, +) / 60 <= 110, "Two sessions at once aren't counted twice")
        let none: (String) -> String? = { _ in nil }
        equal(WorkLog.project("/w/portal/src/x", roots: ["/w"], repo: none), "/w/portal", "The project below a work folder"); equal(WorkLog.project("/w", roots: ["/w"], repo: none), "/w", "The work folder itself"); equal(WorkLog.project("/other/x/y", roots: ["/w"], repo: { _ in "/other/x" }), "/other/x", "A repository elsewhere"); equal(WorkLog.project("/wx/y", roots: ["/w"], repo: none), "/wx/y", "Another folder that starts the same")
        var l = WorkLog(); l.merge(["2026-12-01": ["/w/a": DayWork(minutes: 60, commits: ["one"])]]); l.merge(["2026-12-01": ["/w/a": DayWork(minutes: 20, commits: ["one", "two"])]]); equal(l.days["2026-12-01"]?["/w/a"], DayWork(minutes: 60, commits: ["one", "two"]), "A day never gets shorter")
        equal(SessionFile.time("2026-12-24T14:14:38.123Z"), ISO8601DateFormatter().date(from: "2026-12-24T14:14:38Z")!.timeIntervalSince1970, "Time read right"); equal(SessionFile.time("2028-02-29T00:00:00Z"), ISO8601DateFormatter().date(from: "2028-02-29T00:00:00Z")!.timeIntervalSince1970, "Leap day read right"); equal(SessionFile.time("yesterday"), nil, "Not a time")

        // Sessions in files, as Claude Code and Codex write them.
        let now = Date(), t0 = (now.timeIntervalSince1970 - 5 * 86400).rounded(), f = ISO8601DateFormatter(); func stamp(_ min: Double) -> String { f.string(from: Date(timeIntervalSince1970: t0 + min * 60)) }
        func asked(_ min: Double, _ folder: String, _ text: String = "do it", _ more: String = "") -> String { #"{"type":"user","cwd":"\#(folder)","timestamp":"\#(stamp(min))",\#(more)"message":{"role":"user","content":"\#(text)"}}"# + "\n" }
        let work = tmp + "/work", a = work + "/portal", c = tmp + "/claude", x = tmp + "/codex"
        repo(a)
        write(c + "/p/1.jsonl", asked(0, a) + asked(5, "/private/tmp/x") + #"{"type":"user","cwd":"\#(a)","timestamp":"\#(stamp(6))","message":{"content":[{"type":"tool_result","content":"x"}]}}"# + "\n" + asked(12, a, "<task-notification> done") + asked(20, a) + asked(21, a, "x", #""isSidechain":true,"#))
        write(c + "/q/2.jsonl", asked(3, "/private/tmp/test") + asked(9, "/private/tmp/test"))
        write(x + "/2026/12/r.jsonl", #"{"type":"session_meta","payload":{"cwd":"\#(work)/booking","source":"cli"}}"# + "\n" + #"{"timestamp":"\#(stamp(25))","type":"event_msg","payload":{"type":"task_started"}}"# + "\n")
        commit(a, "@\(Int(t0) + 600) +0000", "added a page"); commit(a, "@\(Int(t0) + 700) +0000", "not mine", by: "Someone <x@example.com>")
        var w = WorkLog(); w.update(roots: [work], now: now, claude: c, codex: x)
        let d = w.days.values.reduce(into: [String: DayWork]()) { $0.merge($1) { DayWork(minutes: $0.minutes + $1.minutes, commits: $0.commits + $1.commits) } }
        equal(w.moments.count, 4, "Only what a person asked counts"); equal(d[a], DayWork(minutes: 25, commits: ["added a page"]), "Time in temporary folders goes to the project, with only my commits"); equal(d[work + "/booking"]?.minutes, 10, "Codex counts too"); check(!w.days.values.contains { $0.keys.contains { $0.hasPrefix("/private/tmp/test") } }, "Tests in temporary folders don't count")
        let same = w; w.update(roots: [work], now: now, claude: c, codex: x); equal(w, same, "Reading twice changes nothing")
        let h = FileHandle(forWritingAtPath: c + "/p/1.jsonl")!; h.seekToEndOfFile(); h.write(Data(asked(28, a).utf8)); h.write(Data(#"{"type":"user","cwd":"\#(a)","#.utf8)); try? h.close()
        w.update(roots: [work], now: now, claude: c, codex: x); equal(w.moments.count, 5, "New lines are read, half a line is left for later")
        try! fm.removeItem(atPath: c); w.update(roots: [work], now: now, claude: c, codex: x); check(w.days.values.compactMap { $0[a]?.minutes }.reduce(0, +) >= 25, "Work stays when the history is gone")
        repo(work + "/quiet", [("@\(Int(t0) + 100_000) +0000", "one"), ("@\(Int(t0) + 100_900) +0000", "two")]); w.update(roots: [work], now: now, claude: c, codex: x)
        equal(w.days.values.compactMap { $0[work + "/quiet"]?.minutes }.reduce(0, +), 25, "Without a session, the commits say how long it took")
        check(Git.isMine(name: "x", email: "12+asha@users.noreply.github.com", me: ("asha", "a@b.c")) && !Git.isMine(name: "x", email: "", me: ("", "")) && !Git.isMine(name: "Bo", email: "bo@b.c", me: ("asha", "a@b.c")), "Whose commit it is")
        equal(Day(working: Date(timeIntervalSince1970: Day("2026-12-10")!.date.timeIntervalSince1970 + 3 * 3600)).text, "2026-12-09", "Three at night is still the day before")
    }

    static func finds() {
        var v = Invoice(number: 9, date: Sample.today, start: Day("2026-11-18")!), log = Sample.log
        let roots = [home + "/work"], names = [home + "/work/ticket-shop": "Ticket Shop"]
        log.days["2026-11-10"] = [home + "/work/ticket-shop": DayWork(minutes: 600)]; log.days["2026-12-01"] = [home + "/own/thing": DayWork(minutes: 600), home + "/work/tiny": DayWork(minutes: 5)]
        func all(_ v: Invoice, _ o: [Invoice] = [], hidden: Set<String> = []) -> [Find] { Finds.all(v, others: o, log: log, meetings: Sample.meetings, roots: roots, names: names, hidden: hidden) }
        let f = all(v)
        equal(f.map(\.title), ["Ticket Shop", "Worked on seat-map", "Planning Calls (x4)", "Stage Rehearsal (x2)"], "What was found, and nothing from other folders or times")
        equal(f[0].hours, 13, "Work in half hours"); check(abs(f[0].exact - 790 / 60) < 0.001, "Exact time is kept"); equal(f[2].hours, 5, "Meetings as long as they were"); check(f[0].about.hasPrefix("3 days, last 3 Dec") && f[0].about.hasSuffix(", 6 commits"), "What it says about work")
        _ = Finds.add(f[0], to: &v, rate: 500); check(v.rows.count == 1 && v.rows[0].guess && v.rows[0].hours == 13, "Added as an estimate"); equal(all(v).map(\.name), ["Worked on seat-map", "Planning Calls", "Stage Rehearsal"], "What is added isn't found again")
        log.days["2026-12-15"] = [home + "/work/ticket-shop": DayWork(minutes: 90)]; let more = all(v).first { $0.name == "Ticket Shop" }
        equal(more?.hours, 1.5, "Later work is found, without what is counted"); if let more { _ = Finds.add(more, to: &v, rate: 500) }; check(v.rows.count == 1 && v.rows[0].hours == 14.5, "It goes into the same row")
        for x in all(v) { _ = Finds.add(x, to: &v, rate: 500) }; equal(all(v), [], "Nothing left"); equal(v.rows.count, 4, "One row for each"); check(!v.rows[2].guess, "Meetings aren't an estimate")
        equal(Finds.project(of: v.rows[0]), home + "/work/ticket-shop", "A row knows its project"); equal(Finds.project(of: Row(name: "x", hours: 1)), nil, "A typed row has none")
        let next = Invoice(number: 10, date: Day("2027-01-18")!, start: Day("2026-12-11")!); equal(all(next, [v]), [], "What is on another invoice isn't found again")
        equal(all(Invoice(number: 11, date: Sample.today, start: Day("2026-11-18")!), hidden: [home + "/work/seat-map", "meeting|stage rehearsal"]).map(\.name), ["Ticket Shop", "Planning Calls"], "What is never suggested")
        var b = Invoice(number: 12, date: Sample.today, start: Day("2026-11-18")!); b.rows = [Row()]; _ = Finds.add(f[1], to: &b, rate: 700); check(b.rows.count == 1 && b.rows[0].rate == 700, "A blank row is used first")
        // Rows that are there already.
        var u = Invoice(number: 13, date: Day("2027-01-16")!, start: Day("2026-11-18")!); for x in all(u) { _ = Finds.add(x, to: &u, rate: 500) }
        func split() -> (updates: [Update], new: [Find]) { Finds.split(all(u), u) }
        equal(split().updates.count + split().new.count, 0, "Up to date at first"); let start = u.rows[0].hours!, was = u.rows[0].from.values.reduce(0, +)
        for d in 1...9 { log.days["2027-01-0\(d)"] = [home + "/work/ticket-shop": DayWork(minutes: 17)]; for x in split().updates { _ = Finds.add(x.find, to: &u, rate: 500) } }
        equal(u.rows[0].hours! - start, ((was + 9 * 17 / 60) * 2).rounded() / 2 - (was * 2).rounded() / 2, "A little every day adds up to what it was, and not to half an hour each")
        u.rows[0].hours = 40; log.days["2027-01-12"] = [home + "/work/ticket-shop": DayWork(minutes: 120), home + "/work/slot-new": DayWork(minutes: 60)]; let s = split()
        equal(s.updates.map(\.row), [u.rows[0].id], "New hours belong to their row"); equal(s.new.map(\.name), ["Worked on slot-new"], "A new project doesn't"); check((1.5...2.5).contains(s.updates[0].hours), "Two hours more"); _ = Finds.add(s.updates[0].find, to: &u, rate: 500); equal(u.rows[0].hours, 40 + s.updates[0].hours, "On top of the hours that were typed")
        var c = Invoice(number: 14, date: Sample.today, start: Day("2026-11-18")!); func met(_ n: Int) -> [Find] { Finds.all(c, others: [], log: WorkLog(), meetings: Array(Sample.meetings.prefix(n)), roots: roots, names: [:]) }
        _ = Finds.add(met(1)[0], to: &c, rate: 500); equal(c.rows[0].name, "Planning Calls", "One meeting"); _ = Finds.add(met(3)[0], to: &c, rate: 500); equal([c.rows[0].name, "\(c.rows[0].hours!)", "\(c.rows.count)"], ["Planning Calls (x3)", "3.5", "1"], "Later ones go into the same row, and are counted")
        c.rows[0].name = "Planning Calls with the team"; equal(Finds.row(of: met(4)[0], in: c), nil, "With another name it can't tell"); c.rows[0].name = "planning calls"; _ = Finds.add(met(4)[0], to: &c, rate: 500); equal(c.rows[0].name, "planning calls", "A name you typed stays")
        equal(Finds.usedNames(Sample.old(), without: nil), ["Planning Calls", "Ticket Shop", "Stage Rehearsal", "Programme Booklet", "Small fixes"], "Names used before, without the times")
    }

    static func model() {
        let m = Model(); m.load(); m.discard = { try? fm.removeItem(atPath: $0) }; check(m.invoices.isEmpty && m.needs.isEmpty, "Starts empty")
        let dir = tmp + "/made"; var d = Sample.details; d.folder = tmp + "/old"
        for v in Sample.old() + [Invoice(number: 8, date: Day("2026-11-18")!, start: Day("2026-10-18")!, rows: [Row(name: "First version", hours: 1)])] { write(dir + "/\(v.number)-\(v.rows.count).pdf", ""); try! Page.pdf(v, d, signature: Sample.signature).write(to: URL(fileURLWithPath: dir + "/\(v.number)-\(v.rows.count).pdf")) }
        write(dir + "/notes.pdf", "x")
        equal(m.importOld(try! fm.contentsOfDirectory(atPath: dir).map { dir + "/" + $0 }), "Read 2 invoices, couldn't read 1", "Reads old invoices"); equal(m.invoices.map(\.number).sorted(), [7, 8], "One of each number"); equal(m.invoices.first { $0.number == 8 }?.total, 27750, "The higher version wins"); equal(m.invoices.first { $0.number == 8 }?.start, Day("2026-10-18"), "It starts where the last one ended"); equal(m.details.name, "Asha Rao", "Takes over the details"); check(m.signature != nil, "Takes over the signature"); equal(m.details.dueDay, 18, "Takes over the day")
        equal(m.importOld([dir + "/7-4.pdf"]), "Those invoices are here already", "Doesn't read them twice")
        equal(m.needs, [.init(text: "Invoice 09 is due", page: "invoices", from: Day("2026-12-18")!)], "The next one is due a month later"); equal(m.current(Day("2026-12-17")!), [], "Not due the day before"); equal(m.current(Day("2026-12-18")!).count, 1, "Due on the day")
        m.details.folder = tmp + "/out"; m.details.file = "Test Invoice {number}"
        m.create(); equal(m.open?.number, 9, "The next number"); equal(m.open?.start, Day("2026-11-18"), "Work since the last one"); m.create(); equal(m.invoices.count, 3, "One draft at a time")
        m.savePDF(); check(m.note?.isProblem == true && !fm.fileExists(atPath: tmp + "/out"), "An empty invoice isn't saved")
        m.addRow("Meetings"); m.edit { $0.rows[0].hours = 4 }; m.addRow(); m.edit { $0.date = Day("2026-12-20")! }
        m.savePDF(); let file = tmp + "/out/Test Invoice 09.pdf"; check(fm.fileExists(atPath: file), "Saved with its name"); equal(OldInvoice.read(file)?.invoice.date, Day("2026-12-20"), "With the date that was chosen"); equal(m.open?.rows.count, 1, "Blank rows are dropped"); check(m.draft == nil && m.open?.isChanged == false, "No longer a draft"); equal(m.needs, [.init(text: "Send invoice 09", page: "invoices", from: Day.today.adding(1)), .init(text: "Invoice 10 is due", page: "invoices", from: Day("2027-01-18")!)], "To be sent, and the next one is due in a month")
        m.copyRows(m.invoices.first { $0.number == 7 }!); equal(m.open?.rows.count, 5, "Rows copied"); check(m.open?.rows.dropFirst().allSatisfy { $0.hours == nil } == true, "Without their hours"); m.undo(); equal(m.open?.rows.count, 1, "Copy undone")
        m.move(m.open!.rows[0].id, by: 1); m.addRow("Second"); m.move(m.open!.rows[1].id, by: -1); equal(m.open?.rows.map(\.name), ["Second", "Meetings"], "Rows moved"); m.removeRow(m.open!.rows[0].id); equal(m.open?.rows.map(\.name), ["Meetings"], "Row removed"); m.undo(); equal(m.open?.rows.count, 2, "Row back"); m.removeRow(m.open!.rows[0].id)
        m.edit { $0.rows[0].hours = 6 }; check(m.open?.isChanged == true, "Changed after saving"); m.savePDF(); equal(OldInvoice.read(file)?.total, 3000, "Saved again over its own file")
        let first = m.openID!; m.create(); m.addRow("X"); m.edit { $0.rows[0].hours = 1 }; write(tmp + "/out/Test Invoice 10.pdf", "someone else's"); m.savePDF(); equal(text(tmp + "/out/Test Invoice 10.pdf"), "someone else's", "A file from elsewhere is left alone"); check(m.note?.isProblem == true, "And it says so")
        m.edit { $0.number = 9 }; m.savePDF(); equal(m.note?.text, "Invoice 09 already exists", "No number twice")
        m.delete(m.openID!); equal(m.invoices.count, 3, "Draft removed"); m.undo(); equal(m.invoices.count, 4, "Draft back"); m.delete(first); check(fm.fileExists(atPath: file), "Removing an invoice keeps its PDF")
        let old = m.invoices.first(where: \.imported)!; m.show(old.id); m.edit { $0.number = 99 }; check(!m.invoices.contains { $0.number == 99 }, "Old invoices can't be changed")
        let again = Model(); again.load(); equal(again.invoices, m.invoices, "The same after a restart"); equal(again.details, m.details, "Details too"); check(again.signature?.width == m.signature?.width, "Signature too")
        equal((try! fm.attributesOfItem(atPath: tmp + "/data/details.json"))[.posixPermissions] as? Int, 0o600, "Only you can read the details"); equal((try! fm.attributesOfItem(atPath: tmp + "/data"))[.posixPermissions] as? Int, 0o700, "Only you can open the folder")
        write(tmp + "/data/invoices.json", "{broken"); let bad = Model(); bad.load(); check(bad.invoices.isEmpty && (try! fm.contentsOfDirectory(atPath: tmp + "/data")).contains { $0.hasPrefix("invoices unreadable") }, "A broken file is kept aside")
        m.invoices = [Invoice(number: 5, date: Day.today.adding(-9), start: Day.today.adding(-30)), Invoice(number: 6, date: Day.today.adding(-9), start: Day.today.adding(-30), picked: true), Invoice(number: 4, date: Day.today.adding(-9), start: Day.today.adding(-30), imported: true)]
        let later = Model(); later.load(); equal(later.invoices.map(\.date), [.today, Day.today.adding(-9), Day.today.adding(-9)], "A draft has today's date until one is chosen")
        m.log = Sample.log; m.details.workFolders = ["~/work"]; m.invoices = []; let v = Invoice(number: 9, date: Sample.today, start: Day("2026-11-18")!, picked: true); m.invoices = [v]; m.show(v.id); equal(m.finds.count, 2, "Finds work for the open invoice"); m.addAll(); equal(m.open?.rows.count, 2, "Adds all of it")
        m.edit { $0.rows[0].name = "Ticket Shop, new pages" }; m.renamed(m.open!.rows[0].id); equal(m.names[home + "/work/ticket-shop"], "Ticket Shop, new pages", "A project keeps the name it was given"); m.undo()
        // A saved one stays open for changes.
        m.details.folder = tmp + "/later"; m.addAll(); m.savePDF(); let nine = tmp + "/later/Test Invoice 09.pdf", saved = m.open!; check(!saved.isChanged && saved.saved != nil && fm.fileExists(atPath: nine), "Saved"); m.isSample = true
        m.sync(); equal(m.note?.text, "Everything is up to date", "Nothing to sync"); equal(m.open, saved, "And nothing changed")
        m.log.days["2026-12-15"] = [home + "/work/ticket-shop": DayWork(minutes: 95)]; m.log.days["2026-12-16"] = [home + "/work/seat-map": DayWork(minutes: 130), home + "/work/quiz": DayWork(minutes: 60)]; m.refresh()
        equal(m.updates.map(\.hours), [2.5, 2], "New hours for a saved invoice"); equal(m.finds.map(\.name), ["Worked on quiz"], "And a new project"); m.sync()
        equal(m.note?.text, "Added 4.5 h to 2 rows. 1 new thing below", "Says what it added"); equal(m.open!.hours, saved.hours + 4.5, "In the rows"); check(m.open!.isChanged && m.updates.isEmpty && m.finds.count == 1 && m.open!.rows.count == 2, "The new project waits to be chosen")
        m.undo(); equal(m.open, saved, "Undone"); m.take([m.updates[0]]); equal(m.note?.text, "Added 2.5 h to Worked on seat-map. 1 new thing below", "One row alone"); equal(m.updates.count, 1, "The other one waits")
        m.edit { $0.date = Day("2026-12-20")! }; m.backToSaved(); check(m.open?.rows == saved.rows && m.open?.date == saved.date && !m.open!.isChanged && m.updates.count == 2, "Back to what is in the PDF"); m.undo(); check(m.open!.isChanged && m.open?.date == Day("2026-12-20"), "And that can be undone")
        m.edit { $0.number = 19 }; m.savePDF(); check(fm.fileExists(atPath: tmp + "/later/Test Invoice 19.pdf") && !fm.fileExists(atPath: nine), "With another number, the PDF of the old one goes"); equal(OldInvoice.read(tmp + "/later/Test Invoice 19.pdf")?.total, m.open!.total, "And the new one has the new hours")
        m.edit { $0.number = 9; $0.date = saved.date }; let old9 = Sample.old()[0]; m.invoices.append(old9); m.show(old9.id); m.sync(); check(m.updates.isEmpty && m.finds.isEmpty && m.open == old9, "One made before is left alone"); m.show(saved.id); m.isSample = false
        m.edit { $0.end = Day("2026-11-30")! }; m.edit { $0.rows = [] }; equal(m.finds.map(\.hours), [7.5], "Only work in the chosen time")
        // Sent.
        do {
            func at(_ d: Day, _ on: Day) -> Invoice { var v = Invoice(number: 1, date: d, start: d.adding(-30), rows: [Row(name: "A", hours: 2)]); v.saved = .init(at: on.date.addingTimeInterval(12 * 3600), file: "", number: 1, date: d, rows: v.rows); return v }
            let day = Day("2027-01-16")!; equal(at(day, day.adding(-16)).toSend, day, "One made ahead is sent on its date"); equal(at(day, day).toSend, day.adding(1), "Or else the day after it was saved"); equal(at(day, day.adding(2)).toSend, day.adding(3), "Also when that is later")
            var v = at(day, day); check(v.takesWork, "Takes later work until it's sent"); v.sent = day; check(v.toSend == nil && !v.takesWork, "Then it's done"); v.rows[0].hours = 3; check(v.takesWork, "Unless it's changed")
            var i = at(day, day); i.imported = true; check(!i.takesWork, "Never an old one"); let json = try! JSONEncoder().encode(at(day, day)); equal(try! JSONDecoder().decode(Invoice.self, from: json).sent, nil, "One from before this can still be read")
        }
        do {
            let ahead = Day.today.adding(16), m = Model(); m.discard = { try? fm.removeItem(atPath: $0) }; m.details = Sample.details; m.details.folder = tmp + "/sent"; m.details.file = "Sent {number}"
            m.create(); m.addRow("Seat map"); m.edit { $0.rows[0].hours = 4; $0.date = ahead }; m.markSent(); equal(m.open?.sent, nil, "Not before there is a PDF"); m.savePDF()
            equal(m.needs.first, .init(text: "Sync and send invoice 01", page: "invoices", from: ahead), "The reminder is on its date"); equal(m.current(ahead.adding(-1)), [], "And not before"); equal(m.current(ahead).count, 1, "On the day")
            m.edit { $0.rows[0].hours = 5 }; m.markSent(); check(m.open?.sent == nil && m.note?.isProblem == true, "Changes have to be in the PDF first"); m.savePDF(); m.markSent(); equal(m.open?.sent, .today, "Sent"); equal(m.needs.map(\.text), ["Invoice 02 is due", "Invoice 01 isn't paid yet"], "Now it is about the money"); equal(m.needs.last?.from, Day.today.adding(30), "And not before it is late")
            m.undo(); equal(m.open?.sent, nil, "Undone"); m.markSent(); let was = m.open!; m.sync(); m.refresh(); check(m.open == was && m.updates.isEmpty && m.finds.isEmpty, "Sent means no more work goes on it")
            m.savePDF(); equal(m.open?.sent, .today, "Saving the same thing again changes nothing"); m.edit { $0.rows[0].hours = 6 }; check(m.open?.sent != nil && m.open?.isChanged == true, "Changed after it was sent"); m.savePDF(); check(m.open?.sent == nil && m.needs.first?.text == "Sync and send invoice 01", "The new PDF has to be sent again")
            m.markSent(); m.create(); equal(m.open?.start, .today, "The next one starts where the sent one stopped"); m.show(m.invoices[0].id); m.markUnsent(); equal(m.open?.sent, nil, "Not sent after all"); m.delete(m.draft!.id); m.show(m.invoices[0].id); m.create(); equal(m.open?.start, ahead, "Or else on its date")
        }
        // Paid.
        do {
            func sent(_ n: Int, _ ago: Int) -> Invoice { let d = Day.today.adding(-ago); var v = Invoice(number: n, date: d, start: d.adding(-30), rows: [Row(name: "Seat map", hours: 4)]); v.saved = .init(at: d.date, file: "", number: n, date: d, rows: v.rows); v.sent = d; return v }
            var v = sent(1, 40); equal(v.toAsk(after: 30), Day.today.adding(-10), "Late after the days you gave them"); check(v.isLate(after: 30) && !v.isLate(after: 41) && v.isLate(after: 40), "Late from that day on"); v.asked = .today; equal(v.toAsk(after: 30), Day.today.adding(7), "Asked, so quiet for a week"); check(v.isLate(after: 30), "But still late")
            v.paid = .today; check(v.toAsk(after: 30) == nil && !v.isLate(after: 30) && !v.isWaiting, "Paid is the end of it"); v.rows[0].hours = 9; check(!v.takesWork, "And no work goes on it, even when it is changed"); var i = sent(2, 90); i.imported = true; check(!i.isWaiting && !i.isLate(after: 30), "Nothing is asked about those made before")
            let json = try! JSONEncoder().encode(sent(1, 1)), back = try! JSONDecoder().decode(Invoice.self, from: json); check(back.paid == nil && back.asked == nil, "One from before this can still be read"); equal(try! JSONDecoder().decode(Details.self, from: Data("{\"dueDay\":5}".utf8)).payIn, 30, "And so can older details")
            let m = Model(); var copied = ""; m.copy = { copied = $0 }; m.discard = { try? fm.removeItem(atPath: $0) }; m.details = Sample.details; m.details.folder = tmp + "/paid"; m.details.file = "Paid {number}"
            m.invoices = [sent(1, 45), sent(2, 32), sent(3, 5)]; m.show(m.invoices[2].id); equal(m.unpaid.map(\.number), [1, 2, 3], "The oldest comes first")
            func late() -> [String] { m.current().filter { $0.text.contains("paid") }.map(\.text) }
            equal(late(), ["Invoice 01 isn't paid yet", "Invoice 02 isn't paid yet"], "A reminder for each late one"); equal(m.needs.first { $0.text.hasPrefix("Invoice 03 isn't") }?.from, Day.today.adding(25), "And later for the last one"); m.details.payIn = 40; equal(late(), ["Invoice 01 isn't paid yet"], "With more time, fewer are late"); m.details.payIn = 30
            m.copyReminder(m.invoices[0].id); check(copied.contains("Invoice 01 for ₹2000, which I sent on \(Day.today.adding(-45).short())") && copied.hasSuffix("Thank you,\nAsha Rao"), "A few words for the client"); equal(late(), ["Invoice 02 isn't paid yet"], "Quiet after asking"); equal(m.open?.number, 3, "The open one stays open"); m.undo(); equal(late().count, 2, "Undone"); m.copyReminder(m.invoices[0].id)
            m.invoices[0].asked = Day.today.adding(-7); equal(late(), ["Invoice 01 still isn't paid", "Invoice 02 isn't paid yet"], "A week later it asks again, in other words, so you are told again")
            m.markPaid(m.invoices[0].id); equal(m.invoices[0].paid, .today, "Paid, without opening it"); equal(m.note?.text, "Invoice 01 is paid", "And it says so"); equal(m.unpaid.map(\.number), [2, 3], "Not waited for any more"); m.undo(); equal(m.unpaid.count, 3, "Undone"); m.markPaid(m.invoices[0].id)
            m.show(m.invoices[0].id); m.savePDF(); check(m.open?.paid == .today && m.open?.sent != nil, "Saving it again changes nothing"); m.edit { $0.rows[0].name = "Seat map, first part" }; m.savePDF(); check(m.open?.isChanged == false && m.open?.sent != nil && m.open?.paid == .today && !m.needs.contains { $0.text.hasPrefix("Sen") && $0.text.contains("01") }, "One that was paid isn't sent again after a change")
            m.markUnpaid(); check(m.open?.paid == nil && m.open?.sent != nil, "Not paid after all"); m.markPaid(m.openID!); m.markUnsent(); check(m.open?.sent == nil && m.open?.paid == nil && m.open?.asked == nil, "Not sent means not paid either"); m.markPaid(m.openID!); equal(m.open?.paid, nil, "Only what was sent can be paid")
            m.create(); let draft = m.openID!; m.markPaid(draft); equal(m.open?.paid, nil, "Not a draft"); let again = Model(); again.load(); equal(again.invoices, m.invoices, "The same after a restart")
        }
        // The reminder of every month.
        do {
            func sent(_ n: Int, _ d: String, old: Bool = false) -> Invoice { let d = Day(d)!; var v = Invoice(number: n, date: d, start: d.adding(-30), rows: [Row(name: "Seat map", hours: 4)]); v.imported = old; if !old { v.saved = .init(at: d.date, file: "", number: n, date: d, rows: v.rows); v.sent = d }; return v }
            func at(_ d: String, _ t: Int = 600) -> Date { Clock.at(Day(d)!, t) }
            equal([Day("2027-01-30")!.inMonth(31, adding: 1), Day("2028-01-30")!.inMonth(31, adding: 1), Day("2027-12-05")!.inMonth(5, adding: 1), Day("2027-01-05")!.inMonth(9, adding: -1)], ["2027-02-28", "2028-02-29", "2028-01-05", "2026-12-09"].map { Day($0)! }, "A day of a month, or its last one")
            func monthly(_ day: Int, _ now: Date) -> [Date] { let m = Clock.monthly(day, 600, now); return [m.last, m.next] }
            equal(monthly(5, at("2027-01-05", 599)), [at("2026-12-05"), at("2027-01-05")], "A minute before"); equal(monthly(5, at("2027-01-05")), [at("2027-01-05"), at("2027-02-05")], "At that time"); equal(monthly(31, at("2027-02-10")), [at("2027-01-31"), at("2027-02-28")], "The 31st in February"); equal(monthly(31, at("2027-02-28")), [at("2027-02-28"), at("2027-03-31")], "And after it")
            let m = Model(); m.details = Sample.details; m.copy = { _ in }; m.details.remindDay = 5; m.details.remindSince = at("2026-12-21")
            m.invoices = [sent(14, "2026-11-18", old: true), sent(15, "2026-12-20", old: true), Invoice(number: 16, date: Day("2027-01-16")!, start: Day("2026-12-20")!)]
            func about(_ now: Date) -> [String] { m.current(Day(now), now: now).filter { $0.text.contains("paid") }.map(\.text) }
            func next(_ now: Date) -> Model.Need? { m.needs(now).first { $0.text.contains("paid") } }
            equal(m.lastUnpaid?.number, 15, "The last one that went out, also from before, and not a draft"); equal(m.unpaid.map(\.number), [15], "It is in the list, to say it is paid"); equal(next(at("2026-12-31")), .init(text: "Invoice 15 isn't paid yet", page: "invoices", from: Day("2027-01-05")!, detail: "Dated 20 Dec. Copy a reminder in Paperwork", time: at("2027-01-05")), "Known ahead, with its time")
            equal(about(at("2027-01-05", 599)), [], "Not before that time"); equal(about(at("2027-01-05")), ["Invoice 15 isn't paid yet"], "At that time"); equal(about(at("2027-01-20")), ["Invoice 15 isn't paid yet"], "It stays"); equal(next(at("2027-01-20"))?.time, at("2027-01-05"), "The same one, so it isn't told again"); let k = next(at("2027-01-20"))!.key; check(next(at("2027-02-05"))!.key != k, "A month later it is told again")
            // The next invoice takes its place.
            m.invoices[2] = sent(16, "2027-01-16"); equal(m.lastUnpaid?.number, 16, "It is about the newest"); equal(about(at("2027-01-20")), [], "The reminder before it was sent isn't about it"); equal(about(at("2027-02-05")), ["Invoice 16 isn't paid yet"], "The next one is"); equal(next(at("2027-02-05"))?.detail, "Sent 16 Jan. Copy a reminder in Paperwork", "When it was sent")
            equal(next(at("2027-02-15", 0))?.time, nil, "After 30 days it is late"); equal(next(at("2027-02-15", 0))?.from, Day("2027-02-15"), "And you are told again"); equal(next(at("2027-03-05"))?.time, at("2027-03-05"), "And on the next day of the month")
            m.invoices[2].sent = Day("2027-02-05"); equal(about(at("2027-02-05")), [], "Not on the day it is sent")
            m.invoices[2].sent = Day("2027-01-16"); m.invoices[2].asked = Day("2027-02-02"); equal(about(at("2027-02-05")), [], "Quiet in the week after you asked"); equal(about(at("2027-02-09")), ["Invoice 16 still isn't paid"], "And then again"); equal(next(at("2027-03-05"))?.time, at("2027-03-05"), "Then every month")
            m.invoices[2].paid = Day("2027-02-10"); equal(m.lastUnpaid?.number, nil, "Paid, and nobody asks about those before it"); equal(about(at("2027-03-05")), [], "So no reminder")
            // Settings.
            m.invoices.removeLast(); let n = Date(), c = Calendar.current.dateComponents([.day, .hour, .minute], from: n); m.remind(on: c.day!, at: 0); equal(m.toAsk(m.invoices[1], n).map { $0.at > n }, true, "Choosing a time that has passed doesn't set it off"); m.remind(on: 45, at: 90); equal(m.details.remindDay, 31, "Not past the 31st"); let again = Model(); again.load(); equal(again.details, m.details, "The same after a restart")
            m.markPaid(m.invoices[1].id); check(m.invoices[1].paid == .today && m.unpaid.isEmpty, "One from before can be paid"); m.show(m.invoices[1].id); m.markUnpaid(); equal(m.unpaid.map(\.number), [15], "And not paid after all"); m.edit { $0.rows = [] }; check(!m.invoices[1].rows.isEmpty, "The rest of it stays as it was"); m.remind(on: nil, at: 600); check(m.unpaid.isEmpty && !m.needs.contains { $0.text.contains("paid") }, "Without the reminder it isn't followed")
            m.remind(on: 5, at: 600); m.copyReminder(m.invoices[1].id); m.remind(on: nil, at: 600); equal(m.unpaid.map(\.number), [15], "Once you asked, it is followed until it is paid")
            equal(try! JSONDecoder().decode(Details.self, from: Data("{\"remindDay\":7}".utf8)).remindAt, 600, "At 10 in the morning at first")
        }
        // Every evening.
        do {
            let c = Calendar.current.dateComponents([.hour, .minute], from: Date()), m = Model(); m.details = Sample.details; m.details.workFolders = ["~/work"]; m.details.lookAt = c.hour! * 60 + c.minute!; m.evening = Model.Evening(); m.names = [:]
            let shop = home + "/work/ticket-shop", seats = home + "/work/seat-map", today = Day.today.text; m.log = WorkLog(); m.log.days[today] = [shop: DayWork(minutes: 120)]
            func look() -> [Model.Need] { m.evening.looked = nil; m.look(); return wait { m.evening.looked != nil } ? m.needs.filter { $0.at != nil } : [.init(text: "never looked", page: "", from: .today)] }
            m.look(); equal(m.evening.looked, nil, "Nothing to look for without an invoice")
            var v = Invoice(number: 7, date: Day.today.adding(5), start: Day.today.adding(-20), rows: [Row(name: "Ticket Shop", hours: 1, from: ["work|\(shop)|\(Day.today.adding(-1).text)": 1])]); v.saved = .init(at: Date(), file: "", number: 7, date: v.date, rows: v.rows); m.invoices = [v]; m.openID = v.id
            let l = look(); equal(l.map(\.text), ["2 h of new work for invoice 07"], "Tells how much is new"); equal(l.first?.detail, "Ticket Shop", "And on what"); equal(l.first?.page, "invoices", "It opens the invoices"); m.look(); check(m.evening.looked != nil && !m.needs.filter { $0.at != nil }.isEmpty, "It waits until you look"); let read = m.evening; m.look(); equal(m.evening, read, "Once an evening")
            m.looked(); equal(m.needs.filter { $0.at != nil }, [], "Seen"); equal(look(), [], "The same hours aren't told again")
            m.log.days[today] = [shop: DayWork(minutes: 120), seats: DayWork(minutes: 90)]; let more = look(); equal(more.map(\.text), ["3.5 h of new work for invoice 07"], "More work is"); equal(more.first?.detail, "Ticket Shop, seat-map", "With a new project"); m.looked()
            m.isSeen = { true }; m.log.days[today]![seats] = DayWork(minutes: 150); equal(look(), [], "Not while you're looking at it"); m.isSeen = { false }
            m.refresh(); m.take(m.updates); m.addAll(); equal(look(), [], "Nothing when all of it is on the invoice")
            m.invoices[0].sent = .today; m.invoices[0].saved!.rows = m.invoices[0].rows; m.log.days[today]![shop] = DayWork(minutes: 300); equal(look().map(\.text), ["3 h of new work for invoice 08"], "After one was sent, it is for the next"); equal(m.invoices.count, 1, "Which isn't made by itself")
            let again = Model(); again.load(); equal(again.evening, m.evening, "Remembered after a restart")
        }
    }

    static let places = Sample.places
    static func place(_ id: String) -> Place { places.first { $0.id == id }! }
    static func placesPart() {
        equal(place("portfolio").projects.map(\.title), ["Fernway", "Birdbook"], "Projects in the portfolio"); equal(place("resume:Frontend.tex").projects, [.init(title: "Kiteday", hidden: true), .init(title: "Fernway"), .init(title: "Crumb")], "Projects on a resume, and one that is hidden"); equal(place("linkedin").projects, [.init(title: "Fernway"), .init(title: "Birdbook"), .init(title: "Kiteday", hidden: true)], "Projects in the LinkedIn text"); equal(place("github").projects.map(\.title), ["Fernway"], "Projects on the GitHub profile, and nothing from the other lists")
        check(same("Tea Timer", "tea-timer") && !same("Crumb", "Crumbs"), "The same name, written in another way")
        let now: Set<String> = ["2024-10 to now"]; for t in ["Oct 2024 -- Present", "October 2024 – Present", "since Oct 2024 to present", "- **Start date:** `October 2024`\n- **End date:** `Present`"] { equal(Places.periods(t), now, "Dates in \(t.prefix(24))") }; equal(Places.periods("May 2023 – Oct 2024"), ["2023-05 to 2024-10"], "From one month to another")
        let l = Places.mismatches(places, ProfilePaths()).filter { !$0.id.hasPrefix("pdf") }; equal(l.map(\.title), ["Birdbook is missing on GitHub", "Crumb isn't in your portfolio"], "What doesn't agree, and nothing about hidden ones")

        var w = Sample.writeUp; w.about = "Uses \"quotes\", a \\ and 50% & more_things #1"; w.resumePoints[0] = "Cut 50% of A&B_c #1 {x} ~2 → 3"
        let p = Insert.portfolio(Sample.portfolio, w)!, items = ((try? JSONSerialization.jsonObject(with: Data(p.utf8))) as? [String: Any])?["items"] as? [[String: Any]]
        equal(items?.count, 3, "Added to the portfolio"); equal(items?.last?["description"] as? String, w.about, "Every character is as it was"); check(p.hasPrefix(String(Sample.portfolio.dropLast(12))), "Nothing else in the file moved"); check(items?.last?["repository"] == nil, "No link unless it was chosen"); w.showsLink = true; check(Insert.portfolio(Sample.portfolio, w)!.contains("\"repository\": \"https://github.com/example/seat-map\""), "The link when it was chosen")
        equal(Insert.portfolio("{\"items\": []}", w).map { Places.projects($0, .portfolio).map(\.title) }, ["Seat Map"], "The first project of a portfolio"); check(Insert.portfolio("{\"items\": [{\"a\": \"]\"}]}", w) != nil, "A bracket in a text isn't the end"); check(Insert.portfolio("[]", w) == nil && Insert.portfolio("{\"items\": [", w) == nil, "Not a portfolio")
        let r = Insert.resume(Sample.resume, w)!; equal(Places.projects(r, .resume).filter { !$0.hidden }.map(\.title), ["Fernway", "Crumb", "Seat Map"], "Added at the end of the projects"); check(r.contains("Cut 50\\% of A\\&B\\_c \\#1 \\{x\\} $\\sim$2 $\\rightarrow$ 3"), "Characters that mean something in LaTeX are escaped"); check(r.components(separatedBy: "\\section{Education}")[1] == Sample.resume.components(separatedBy: "\\section{Education}")[1] && r.components(separatedBy: "Seat Map").count == 2, "What comes after the projects is the same")
        let i = Insert.resume(Sample.resume, w, instead: "Crumb")!; equal(Places.projects(i, .resume).filter { !$0.hidden }.map(\.title), ["Fernway", "Seat Map"], "In place of another one"); check(Places.projects(i, .resume).contains(.init(title: "Crumb", hidden: true)), "The other one is hidden, not lost"); check(Insert.resume(Sample.resume, w, instead: "Nothing like it") == nil, "Not in place of one that isn't there"); check(Insert.resume(Sample.resume, w, instead: "Kiteday") == nil, "Not in place of a hidden one"); check(Insert.resume("\\section{Education}", w) == nil, "A resume without projects")
        let n = Insert.linkedin(Sample.linkedin, w)!; equal(Places.projects(n, .linkedin), [.init(title: "Fernway"), .init(title: "Birdbook"), .init(title: "Seat Map"), .init(title: "Kiteday", hidden: true)], "Added to the LinkedIn text, before what is hidden"); check(n.contains("## 3. Seat Map"), "With the next number")
        let g = Insert.github(Sample.github, w)!; equal(Places.projects(g, .github).map(\.title), ["Fernway", "Seat Map"], "Added to the GitHub profile"); check(g.contains("- **[Seat Map](https://github.com/example/seat-map):** Seat picking for"), "As a link"); check(Insert.github("# Hi\n- a", w) == nil, "A profile without projects")
        let c = Insert.changes("a\nb\nc", "a\nx\nc"); equal(c.map { ($0.added ? "+" : "-") + $0.text }, ["-b", "+x"], "What changes"); equal(Insert.changes("a", "a"), [], "Nothing changes")

        // Taken out again, every file is what it was before.
        for (id, t) in [("portfolio", p), ("resume:Frontend.tex", r), ("linkedin", n), ("github", g)] { var x = place(id); let was = x.text; x.text = t; x.projects = Places.projects(t, x.kind); equal(Remove.new("seat-map", x), was, "Added and removed: \(id)"); check(Remove.new("Nothing like it", x) == nil, "Not one that isn't there: \(id)") }
        func without(_ name: String, _ id: String) -> [Place.Shown] { Remove.new(name, place(id)).map { Places.projects($0, place(id).kind) } ?? [] }
        equal(without("Fernway", "portfolio").map(\.title), ["Birdbook"], "The first of a portfolio"); equal(without("Birdbook", "portfolio").map(\.title), ["Fernway"], "And the last"); equal(without("Fernway", "resume:Frontend.tex"), [.init(title: "Kiteday", hidden: true), .init(title: "Crumb")], "From a resume"); equal(without("Kiteday", "resume:Frontend.tex").map(\.title), ["Fernway", "Crumb"], "One that is hidden there"); check(Remove.new("Kiteday", place("resume:Frontend.tex"))!.contains("hidden for now") == false, "With the line about it")
        let f = Remove.new("Fernway", place("linkedin"))!; equal(Places.projects(f, .linkedin), [.init(title: "Birdbook"), .init(title: "Kiteday", hidden: true)], "From the LinkedIn text"); check(f.contains("## 1. Birdbook") && !f.contains("---"), "The next one takes its number"); let k = Remove.new("Kiteday", place("linkedin"))!; check(!k.contains("<!--") && k.hasSuffix("Writes down birds.\n```\n"), "One that is hidden goes with its comment"); let b = Remove.new("Birdbook", place("linkedin"))!; check(b.contains("A trail map.\n```\n\n<!-- Hidden"), "The last one goes with the line before it")
        var fenced = place("linkedin"); fenced.text = "# P\n\n## 1. A: x\n\n```text\n---\n## 2. no\n```\n\n---\n\n## 2. B\n\nb\n"; fenced.projects = [.init(title: "A"), .init(title: "B")]; check(Remove.new("A", fenced) == nil || Remove.new("A", fenced) == "# P\n\n## 1. B\n\nb\n", "Never half of a text that looks like a heading")
        var twice = place("resume:Frontend.tex"); twice.text = Insert.resume(twice.text, { var y = w; y.name = "Crumb"; return y }(), instead: "Crumb")!; twice.projects = Places.projects(twice.text, .resume); equal(twice.projects.filter { $0.title == "Crumb" }.count, 2, "Shown and hidden"); equal(Remove.new("Crumb", twice).map { Places.projects($0, .resume).map(\.title) }, ["Kiteday", "Fernway"], "Both go")
        check(Remove.isOnly("Fernway", place("github")) && !Remove.isOnly("Fernway", place("linkedin")) && !Remove.isOnly("Kiteday", place("linkedin")), "The only one of a list stays")
        let gone = Insert.changes(Sample.portfolio, Remove.new("Fernway", place("portfolio"))!); check(gone.first?.text.trimmingCharacters(in: .whitespaces) == "{" && gone.last?.text.trimmingCharacters(in: .whitespaces) == "}," && gone.allSatisfy { !$0.added }, "Shows the whole entry, from its start")

        // New words for one that is there. Everything else in the file stays.
        func lines(_ a: String, _ b: String) -> [String] { Insert.changes(a, b).map { ($0.added ? "+" : "-") + $0.text.trimmingCharacters(in: .whitespaces) } }
        let v = Sample.update
        for q in places where q.shows("Fernway") != nil { let n = Insert.new(v, q) ?? ""; equal(Places.projects(n, q.kind), q.projects, "The same projects: \(q.id)"); check(n != q.text && Entry.words("Fernway", n, q.kind) != Entry.words("Fernway", q.text, q.kind), "With other words"); for o in q.projects where !same(o.title, "Fernway") { equal(Entry.text(o.title, n, q.kind), Entry.text(o.title, q), "\(o.title) as it was: \(q.id)") } }
        let np = Insert.new(v, place("portfolio"))!, ni = ((try? JSONSerialization.jsonObject(with: Data(np.utf8))) as? [String: Any])?["items"] as? [[String: Any]] ?? [[:]]; equal(ni[0]["points"] as? [String], v.points, "Its points"); check(ni[0]["featured"] as? Bool == true && ni[0]["repository"] as? String == "https://github.com/example/fernway" && np.contains("\"stack\": [\"TypeScript\", \"Canvas\", \"SQLite\", \"WebRTC\"],"), "Its link and order stay, and so does the form of a list"); equal(lines(Sample.portfolio, np).count, 10, "Only the lines that differ")
        equal(lines(Sample.resume, Insert.new(v, place("resume:Frontend.tex"))!), ["-{\\textbf{Fernway -- Trail Maps Offline} $|$ \\href{https://github.com/example/fernway}{github.com/example/fernway}}{May -- Jul 2026}", "-\\resumeItem{Kept the map of a whole valley on the phone.}", "+{\\textbf{Fernway -- Trail Maps Offline} $|$ \\href{https://github.com/example/fernway}{github.com/example/fernway}}{May -- Dec 2026}", "+\\resumeItem{Planned routes that avoid steep paths on a \\textbf{map of a whole valley} kept on the phone.}"], "On a resume: the points and the date, with its link")
        check(Insert.new(v, place("resume:Maps.tex"))!.contains("{\\textbf{Fernway -- Maps and Routes Offline} $|$"), "Another resume has its own words"); equal(lines(Sample.linkedin, Insert.new(v, place("linkedin"))!).first, "-## 1. Fernway: Trail Maps Offline", "In the LinkedIn text"); check(Insert.new(v, place("linkedin"))!.contains("## 1. Fernway: Trail Maps and Routes Offline\n\n- **Dates:** `May 2026 – Dec 2026`\n\n```text\nA trail map that plans a walk without a signal.\n"), "With its number and date"); equal(lines(Sample.github, Insert.new(v, place("github"))!), ["-- **[Fernway](https://github.com/example/fernway):** A trail map that works without a signal.", "+- **[Fernway](https://github.com/example/fernway):** A trail map that plans routes and works without a signal."], "On GitHub")
        check(Insert.new(v, { var q = place("github"); q.text = "# Hi"; q.projects = []; return q }()) == nil, "Not where it isn't"); check(!v.canGo({ var q = place("github"); q.projects = []; return q }()) && v.canGo(place("github")), "And nobody can choose that")
        let full = "## 1. Fernway: Old\n\n- **Project name:** `Fernway: Old`\n- **Dates:** `May 2026 – Jul 2026`\n- **Project URL:** `https://x.y/Fernway`\n- **Description (~880 / 2,000 characters):**\n\n```text\nOld.\n---\n## no\n```\n\n- **LinkedIn Skills:** `Go`\n- **Visual Media:** [a](b)\n"; var fq = place("linkedin"); fq.text = full; fq.projects = Places.projects(full, .linkedin).filter { $0.title != "no" }
        equal(Entry.revised(v, { var q = fq; q.text = full.replacingOccurrences(of: "---\n## no\n", with: ""); q.projects = [.init(title: "Fernway")]; return q }()), "## 1. Fernway: Trail Maps and Routes Offline\n\n- **Project name:** `Fernway: Trail Maps and Routes Offline`\n- **Dates:** `May 2026 – Dec 2026`\n- **Project URL:** `https://x.y/Fernway`\n- **Description (~\(Int((Double(v.post.count) / 10).rounded()) * 10) / 2,000 characters):**\n\n```text\n\(v.post)\n```\n\n- **LinkedIn Skills:** `TypeScript`, `Canvas`, `SQLite`\n- **Visual Media:** [a](b)\n", "Every line about its words, and no other")
        // One that is hidden stays hidden, and the same words change nothing.
        var h = v; h.name = "Kiteday"; h.update!.words["resume:Frontend.tex"] = .init(kicker: "Wind & Weather", points: ["Showed the wind, 50% faster.", "Showed `gusts`."], dates: "Mar 2026"); let hk = Insert.new(h, place("resume:Frontend.tex"))!; equal(Places.projects(hk, .resume), place("resume:Frontend.tex").projects, "Still hidden"); check(hk.contains("%    {\\textbf{Kiteday -- Wind \\& Weather} $|$") && hk.contains("%      \\resumeItem{Showed the wind, 50\\% faster.}\n%      \\resumeItem{Showed \\texttt{gusts}.}\n%    \\resumeItemListEnd"), "Every line of it")
        var same0 = v; same0.update!.words["resume:Frontend.tex"] = Entry.read("Fernway", place("resume:Frontend.tex")); equal(same0.update!.words["resume:Frontend.tex"], .init(kicker: "Trail Maps Offline", points: ["Kept the map of a whole valley on the phone."], dates: "May – Jul 2026"), "Reads a resume"); equal(Insert.new(same0, place("resume:Frontend.tex")), Sample.resume, "The same words, the same file")
        for t in ["Kept **590+ tests** at 50% & `rag_eval` ~2 → 3", "Plain", "**a** and **b**"] { equal(Entry.plain(Entry.tex(t)), t, "To LaTeX and back: \(t)") }
        for (a, d, b) in [("Oct – Nov 2026", "2026-12-20", "Oct – Dec 2026"), ("Oct – Nov 2026", "2027-01-01", "Oct 2026 – Jan 2027"), ("Oct 2026 – Nov 2026", "2026-12-20", "Oct 2026 – Dec 2026"), ("Dec 2026", "2027-01-01", "Dec 2026 – Jan 2027"), ("Nov 2026", "2026-12-01", "Nov – Dec 2026"), ("March 2026 – April 2026", "2026-06-01", "March 2026 – June 2026"), ("Oct – Nov 2026", "2026-11-30", "Oct – Nov 2026"), ("Oct 2026 – Present", "2027-01-01", "Oct 2026 – Present"), ("", "2027-01-01", ""), ("2026", "2027-01-01", "2026")] { equal(Entry.longer(a, to: Day(d)!), b, "\(a) up to \(d)") }
        var e = v; e.update!.words["resume:Frontend.tex"]!.points = [""]; equal(e.problem(.resume, at: "resume:Frontend.tex"), "Add a point", "A resume needs a point"); equal(e.problem(.resume, at: "resume:Maps.tex"), nil, "Each has its own"); let old = try! JSONDecoder().decode(ProfileModel.Saved.self, from: Data(#"{"paths":{"portfolio":"~/a","resumes":"","linkedin":"","github":"","projects":[]},"leftOut":[],"fine":[],"drafts":[],"unpublished":{}}"#.utf8)); check(old.right == nil && old.told == nil && old.paths.portfolio == "~/a", "A file from before can be read")
        for t in ["added routes", "Add a compass for hikers", "feat(map): huts", "web: added zoom", "Let a friend join"] { check(Outdated.adds(t), "New: \(t)") }; for t in ["added tests for routes", "fixed zoom", "Add unit tests", "added a readme", "updated docs", "address the review", "renamed a file", "newer colours"] { check(!Outdated.adds(t), "Nothing new: \(t)") }
        check(Outdated.isALot(20, adding: 5, before: 0) && Outdated.isALot(100, adding: 5, before: 600) && !Outdated.isALot(19, adding: 19, before: 0) && !Outdated.isALot(300, adding: 4, before: 0) && !Outdated.isALot(99, adding: 50, before: 600), "What is a lot")

        equal(Claude.answer(Data(#"{"structured_output":{"name":"X","about":"Y","points":[" a ",""],"icon":"rocket","stack":["Go"]}}"#.utf8)).flatMap({ Writer.parse($0, icons: ["package", "mail"]) }).map { "\($0.name) \($0.points) \($0.icon)" }, #"X ["a"] package"#, "An answer from Claude"); check(Claude.answer(Data("no".utf8)) == nil && Writer.parse(["name": ""], icons: []) == nil, "Not an answer")
        var u = WriteUp(); u.about = "Handles 1,200 jobs with 99.9% success"; u.points = ["Uses 3 workers"]; equal(Writer.unproven(u, in: "It ran 1200 jobs on 3 workers"), ["99.9"], "A number that isn't in the project is pointed out")
        u.post = String(repeating: "x", count: 2001); equal(u.problem(.linkedin), "1 characters too long for LinkedIn", "Too long for LinkedIn")
        repo(tmp + "/r"); for (a, b) in [("git@github.com:me/x.git", "https://github.com/me/x"), ("https://github.com/me/x", "https://github.com/me/x"), ("git@github-personal:me/x.git", "https://github.com/me/x"), ("https://token@github.com/me/x.git", "https://github.com/me/x")] { _ = Git.run(tmp + "/r", ["remote", "remove", "origin"]); _ = Git.run(tmp + "/r", ["remote", "add", "origin", a]); equal(Git.link(tmp + "/r"), b, "The page of \(a)") }
        write(tmp + "/r/README.md", "# X\n\n![a](b)\n\nShows **every** job in [one place](http://x). And more.\n"); equal(Places.about(tmp + "/r"), "Shows every job in one place", "What a project is, from its README")
    }

    /// A portfolio and a GitHub profile in real repositories, with a remote on this disk.
    static func setUp() -> ProfileModel {
        let w = tmp + "/w", now = Int(Date().timeIntervalSince1970)
        for (n, f) in [("site", [("src/data/projects.json", Sample.portfolio), ("src/data/experience.json", #"{"roles":[{"role":"Engineer","period":"Oct 2024 – Present"}]}"#), ("notes.txt", "mine\n")]), ("asha", [("README.md", Sample.github)])] {
            repo(w + "/" + n); for (p, t) in f { write(w + "/" + n + "/" + p, t) }
            _ = Git.run(w, ["init", "-q", "--bare", "-b", "main", tmp + "/remote/" + n]); _ = Git.run(w + "/" + n, ["remote", "add", "origin", "https://github.com/asha/" + n]); _ = Git.run(w + "/" + n, ["config", "url.\(tmp)/remote/.insteadOf", "https://github.com/asha/"])
            _ = Git.run(w + "/" + n, ["add", "."]); _ = Git.run(w + "/" + n, ["commit", "-qm", "start"]); _ = Git.run(w + "/" + n, ["push", "-qu", "origin", "main"])
        }
        write(w + "/linkedin/05-projects.md", Sample.linkedin); write(w + "/linkedin/04-experience.md", "Oct 2024 – Present")
        repo(w + "/code/seat-map", (0..<12).map { ("@\(now - 86400 * (20 - $0)) +0000", "added part \($0)") }); write(w + "/code/seat-map/README.md", "Lets people pick their seats in 3 small theatres. It is quick.\n"); _ = Git.run(w + "/code/seat-map", ["remote", "add", "origin", "git@github.com:asha/seat-map.git"])
        repo(w + "/code/small", [("@\(now) +0000", "one")]); repo(w + "/code/birdbook", (0..<12).map { ("@\(now - $0) +0000", "x\($0)") })
        let p = ProfileModel(); p.load(); p.saved.paths = ProfilePaths(portfolio: w + "/site", resumes: "", linkedin: w + "/linkedin", github: w + "/asha", projects: [w + "/code"]); p.look()
        return p
    }
    static func profile() {
        let p = setUp(), w = tmp + "/w", site = w + "/site/src/data/projects.json"
        check(wait { p.places.count == 3 && !p.allFresh.isEmpty }, "Finds the places"); equal(p.places.map(\.name), ["Portfolio", "LinkedIn", "GitHub"], "By their names"); equal(p.fresh.map(\.name), ["seat-map"], "Projects with real work that aren't on the profile"); equal(p.fresh.first?.about, "Lets people pick their seats in 3 small theatres", "And what they are"); equal(p.mismatches.map(\.title), ["Birdbook is missing on GitHub"], "What doesn't agree")

        // Claude Code, played by a script.
        let fake = tmp + "/home/.local/bin/claude"
        write(fake, "#!/bin/bash\ncat > '\(tmp)/asked.txt'\necho \"$@\" > '\(tmp)/arguments.txt'\ncat <<'X'\n" + #"{"structured_output":{"name":"Seat Map","kicker":"Seats for Theatres","about":"Lets people pick seats in 3 theatres.","points":["Draws 45 rows of seats."],"stack":["TypeScript"],"icon":"package","resumeKicker":"Seats","resumePoints":["Built it."],"post":"Seats.","skills":["TypeScript"],"line":"Pick a seat."}}"# + "\nX\n"); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
        p.write(p.fresh[0]); check(wait { p.drafts.count == 1 }, "Writes a draft"); let d = p.drafts.first ?? WriteUp(); equal(d.unproven, ["45"], "Points out a number that isn't in the project"); equal(d.link, "https://github.com/asha/seat-map", "Knows its page"); check(!d.showsLink, "Doesn't show a link by itself, it may be private"); check(text(tmp + "/asked.txt").contains("Lets people pick their seats") && text(tmp + "/arguments.txt").contains("--tools"), "Claude gets the README and no tools"); equal(p.fresh, [], "It isn't offered twice"); equal(text(site), Sample.portfolio, "Nothing is changed by a draft")
        write(fake, "#!/bin/bash\necho '{\"is_error\":true,\"result\":\"You have hit your limit\"}'; exit 1\n"); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
        p.write(.init(path: w + "/code/birdbook", name: "birdbook", commits: 1, first: .today, last: .today, about: "")); check(wait { p.note?.text == "Claude has no usage left" }, "Says why it couldn't write")
        write(fake, "#!/bin/bash\nsleep 20\n"); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake); let began = Date(); p.write(.init(path: w + "/code/birdbook", name: "birdbook", commits: 1, first: .today, last: .today, about: "")); _ = wait(0.5) { false }; p.stop(w + "/code/birdbook"); check(wait(5) { p.writing.isEmpty } && Date().timeIntervalSince(began) < 10 && p.drafts.count == 1, "Writing can be stopped")

        // Approve, undo, approve again.
        p.approve(d.id); check(wait { p.working.isEmpty && p.canUndo }, "Approved"); equal(Places.read(p.saved.paths).map { $0.shows("Seat Map") }, [true, true, true], "It is in every place"); equal(p.toPaste.map(\.name), ["Seat Map"], "And ready to paste on LinkedIn"); check(!((try? fm.subpathsOfDirectory(atPath: tmp + "/data/backups")) ?? []).isEmpty, "The old files are kept")
        p.undo(); check(text(site) == Sample.portfolio && text(w + "/asha/README.md") == Sample.github && text(w + "/linkedin/05-projects.md") == Sample.linkedin, "Undo puts back every byte"); equal(p.drafts.count, 1, "And the draft"); equal(p.toPaste, [], "Nothing to paste"); check(wait { p.publish.isEmpty && p.places.allSatisfy { $0.shows("Seat Map") == nil } }, "Nothing to publish")
        p.approve(d.id); check(wait { p.working.isEmpty && p.canUndo && p.publish.count == 2 }, "Two repositories to publish"); equal(p.publish.map(\.message), ["added seat map", "added seat map"], "With a commit message"); equal(p.publish.map(\.name).sorted(), ["GitHub profile", "Site"], "By their names")
        write(site, text(site) + "\n"); p.undo(); check(p.note?.isProblem == true && text(site).contains("Seat Map"), "No undo over newer changes"); equal(p.needs.map(\.page), ["profile", "profile", "profile"], "It asks for attention")

        // Publish: only its own files, and never over someone else's work.
        write(w + "/site/notes.txt", "mine, not finished\n"); p.look(); check(wait { p.publish.contains { $0.others == 1 } }, "Sees other changes"); guard let s = p.publish.first(where: { $0.name == "Site" }) else { return check(false, "The site can be published") }; equal(s.files, ["src/data/projects.json"], "Takes only its own file")
        p.publish(s); check(wait { p.note?.text == "Published Site" }, "Published"); equal(Git.line(tmp + "/remote/site", ["log", "-1", "--format=%s", "main"]), "added seat map", "It is on the other side"); equal(Git.line(tmp + "/remote/site", ["show", "main:notes.txt"]), "mine", "Other changes aren't"); equal(text(w + "/site/notes.txt"), "mine, not finished\n", "They are still here"); check(wait { p.publish.count == 1 && p.saved.unpublished.count == 1 }, "One left")
        _ = Git.run(tmp, ["clone", "-q", tmp + "/remote/asha", tmp + "/other"]); for a in [["config", "user.name", "bo"], ["config", "user.email", "bo@example.com"], ["commit", "-q", "--allow-empty", "-m", "newer"], ["push", "-q"]] { _ = Git.run(tmp + "/other", a) }
        let g = p.publish.first { $0.name == "GitHub profile" }; if let g { p.publish(g) }; check(wait { p.note?.text == "GitHub has newer changes. Pull them first" }, "Not over newer changes"); equal(Git.line(w + "/asha", ["log", "-1", "--format=%s"]), "start", "And no commit is made")
        // What is missing in one place.
        p.look(); check(wait { p.publish.first?.behind == true }, "It says so"); if let m = p.mismatches.first(where: { $0.title.hasPrefix("Birdbook") }) { p.fix(m) }; check(wait { p.places.first { $0.kind == .github }?.shows("Birdbook") == true }, "Adds what is missing"); equal(p.mismatches.filter { $0.title.hasPrefix("Birdbook") }, [], "Now it agrees")
        let e = w + "/linkedin/04-experience.md"; write(e, "Nov 2024 – Present"); p.look(); check(wait { p.mismatches.contains { $0.title == "Engineer has other dates on LinkedIn" } }, "Other dates are noticed"); if let m = p.mismatches.first(where: { $0.title.hasPrefix("Engineer") }) { p.isFine(m) }; check(!p.mismatches.contains { $0.title == "Engineer has other dates on LinkedIn" }, "Unless that is fine")
        let again = ProfileModel(); again.load(); equal(again.saved, p.saved, "The same after a restart")
    }

    /// A project on the profile that went on, until its new words are published.
    static func outdated() {
        let w = tmp + "/w", now = Date().timeIntervalSince1970, site = w + "/site/src/data/projects.json", li = w + "/linkedin/05-projects.md"
        func ago(_ d: Double) -> String { "@\(Int(now - d * 86400)) +0000" }
        func save(_ r: String, _ d: Double, _ t: String) { _ = Git.run(r, ["add", "."]); commit(r, ago(d), t) }
        // The words about Fernway are 40 days old, those about Birdbook 5. What else changed in the file doesn't count.
        for n in ["site", "asha"] { repo(w + "/" + n); _ = Git.run(w, ["init", "-q", "--bare", "-b", "main", tmp + "/remote/" + n]); _ = Git.run(w + "/" + n, ["remote", "add", "origin", "https://github.com/asha/" + n]); _ = Git.run(w + "/" + n, ["config", "url.\(tmp)/remote/.insteadOf", "https://github.com/asha/"]) }
        write(site, Sample.portfolio.replacingOccurrences(of: "still works", with: "works")); save(w + "/site", 60, "start"); write(site, Sample.portfolio.replacingOccurrences(of: "which bird you saw", with: "birds")); save(w + "/site", 40, "better words"); write(site, Sample.portfolio.replacingOccurrences(of: "\"SQLite\"]", with: "\"SQLite\", \"CSS\"]").replacingOccurrences(of: "which bird you saw", with: "birds")); save(w + "/site", 20, "more technologies"); write(site, Sample.portfolio); save(w + "/site", 5, "birdbook")
        write(w + "/asha/README.md", Sample.github); save(w + "/asha", 90, "start"); for n in ["site", "asha"] { _ = Git.run(w + "/" + n, ["push", "-qu", "origin", "main"]) }
        write(li, Sample.linkedin); try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(-3600)], ofItemAtPath: li)
        let code = w + "/code/trail-maps"; repo(code)
        for (n, d, t) in [(30, 100.0, "early step"), (8, 30, "added walk"), (16, 20, "fixed path")] { for i in 0..<n { commit(code, ago(d - Double(i)), "\(t) \(i)") } }
        for i in 0..<12 { commit(code, ago(10 - Double(i) / 10), "added thing \(i)", by: "bo <bo@example.com>") }
        write(code + "/README.md", "A trail map for 2 valleys.\n"); save(code, 95, "added a readme"); _ = Git.run(code, ["remote", "add", "origin", "git@github.com:example/fernway.git"])
        repo(w + "/code/old-copy", [(ago(200), "added it")]); _ = Git.run(w + "/code/old-copy", ["remote", "add", "origin", "https://github.com/example/Fernway"]); repo(w + "/code/birdbook", (0..<25).map { (ago(4 - Double($0) / 20), "added bird \($0)") })
        let p = ProfileModel(); p.load(); p.saved.paths = ProfilePaths(portfolio: w + "/site", linkedin: w + "/linkedin", github: w + "/asha", projects: [w + "/code"]); p.look(); check(wait { p.places.count == 3 && !p.allOutdated.isEmpty }, "Notices a project that went on")
        equal(p.outdated.map(\.name), ["Fernway"], "Only the one whose words are old"); guard let o = p.outdated.first else { return }
        equal(o.repo.path, code, "Found by its link, and the copy that was worked on last"); equal(Day(o.since), Day(Date(timeIntervalSince1970: now - 40 * 86400)), "Since its own words changed"); equal(o.commits, 24, "Your commits since then, and nobody else's"); equal(o.added.count, 8, "And what is new"); equal(o.added.first, "added walk 7", "The newest first"); equal(p.fresh, [], "It isn't a new project")
        equal(Outdated.written(p.places)["birdbook"].map { Day($0) }, Day(Date(timeIntervalSince1970: now - 5 * 86400)), "Other words have their own date"); equal(Outdated.written([p.places[1]])["kiteday"].map { Int(-$0.timeIntervalSinceNow / 60) }, 60, "Without a repository, the date of the file"); equal(Outdated.all(p.saved.paths, places: p.places, now: Date().addingTimeInterval(-34 * 86400)).map(\.name), [], "Not in the first week")

        // Told once, until it is twice as much.
        let need = p.needs.filter { $0.text.contains("changed a lot") }; equal(need.map(\.text), ["Fernway has changed a lot since you wrote about it"], "Tells about it"); equal(need.first?.title, "Fernway has changed a lot", "Short enough for the note"); equal(need.first?.detail, o.about, "With the details"); equal(p.waiting, p.mismatches.count + 1, "Next to Profile"); p.looked(); equal(p.needs, [], "Until the page was seen"); equal(p.outdated.count, 1, "Where it stays")
        p.allOutdated[0].commits = 47; equal(p.needs, [], "A bit more isn't news"); p.allOutdated[0].commits = 48; equal(p.needs.count, 1, "Twice as much is"); p.allOutdated[0].commits = 24
        // That's fine.
        p.isRight("fernway"); equal(p.outdated, [], "Its words are fine"); p.look(); check(wait { p.allOutdated.isEmpty }, "Also later"); p.saved.right = nil; p.look(); check(wait { p.outdated.count == 1 }, "And back")

        // Claude Code, played by a script. It changes only what it was asked about.
        let fake = tmp + "/home/.local/bin/claude"
        write(fake, "#!/bin/bash\ncat > '\(tmp)/asked.txt'\necho \"$@\" > '\(tmp)/arguments.txt'\ncat <<'X'\n" + #"{"structured_output":{"news":["walks"," "],"kicker":"Trail Maps and Walks","about":"Plans walks in 2 valleys without a signal.","points":["Plans 77 walks.","Draws the paths on a canvas."],"stack":["TypeScript","Canvas"],"resumes":[],"post":"Plans walks.\n\n• In 2 valleys.","skills":["TypeScript"],"line":"Plans walks without a signal."}}"# + "\nX\n"); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake)
        p.update(p.outdated[0]); check(wait { p.drafts.count == 1 }, "Writes an update"); guard let d = p.drafts.first else { return }; let asked = text(tmp + "/asked.txt")
        check(asked.contains("added walk 7") && asked.contains("fixed path 3") && !asked.contains("early step") && !asked.contains("added thing"), "Claude gets what came since"); check(asked.contains("Keeps the map of a whole valley") && asked.contains("A trail map.") && asked.contains("works without a signal") && asked.contains("A trail map for 2 valleys."), "And what is written now, with the README"); check(text(tmp + "/arguments.txt").contains("--tools"), "And no tools")
        equal(d.name, "Fernway", "It keeps its name"); equal(d.unproven, ["77"], "Points out a number that isn't known"); equal(d.update?.news, ["walks"], "Says what is new"); equal(d.places, ["portfolio", "linkedin", "github"], "For every place it is in"); equal(d[dates: "linkedin"], Entry.longer("May 2026 – Jul 2026", to: o.repo.last), "With a later date"); equal(p.outdated, [], "It isn't offered twice"); equal(p.pick, .draft(d.id), "And shown"); equal(text(site), Sample.portfolio, "Nothing is changed by a draft"); let again = ProfileModel(); again.load(); equal(again.saved, p.saved, "The same after a restart")
        p.edit(d.id) { $0.points[0] = "Plans walks." }
        p.approve(d.id); check(wait { p.working.isEmpty && p.canUndo && p.publish.count == 2 }, "Approved"); equal(p.note?.text, "Updated Fernway in 3 places", "And says so"); check(text(site).contains("\"Plans walks.\"") && !text(site).contains("whole valley") && text(li).contains("• In 2 valleys.") && text(w + "/asha/README.md").contains(":** Plans walks without a signal."), "New words everywhere"); equal(Places.read(p.saved.paths).map(\.projects), places.prefix(3).map(\.projects), "Nothing else moved"); equal(p.publish.map(\.message), ["updated fernway", "updated fernway"], "With a commit message"); equal(p.toPaste.map(\.name), ["Fernway"], "Ready to paste on LinkedIn")
        check(wait { p.allOutdated.isEmpty }, "Its words are new now"); p.undo(); check(text(site) == Sample.portfolio && text(li) == Sample.linkedin && text(w + "/asha/README.md") == Sample.github, "Undo puts back every byte"); equal(p.drafts.count, 1, "And the draft"); equal(p.saved.right, nil, "As if nothing happened")
        p.discard(d.id); p.look(); check(wait { p.outdated.count == 1 }, "Discarded, so it is offered again")
        write(fake, "#!/bin/bash\necho '{\"structured_output\":{\"about\":\"\"}}'\n"); try! fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake); p.update(p.outdated[0]); check(wait { p.note?.isProblem == true && p.writing.isEmpty }, "An empty answer isn't a draft"); equal(p.drafts, [], "None")
    }

    /// Out of some places or all of them, on this Mac and on the other side.
    static func removing() {
        let p = setUp(), w = tmp + "/w", site = w + "/site/src/data/projects.json", li = w + "/linkedin/05-projects.md"
        write(w + "/site/src/data/caseStudies.js", "export default { '/projects/fernway': { title: 'Fernway' } }\n"); write(w + "/site/node_modules/x/a.js", "Fernway"); write(w + "/site/src/other.js", "Fernways\n"); write(w + "/linkedin/03-featured.md", "## Birdbook\n")
        write(w + "/asha/README.md", Sample.github.replacingOccurrences(of: "\n### Skills", with: "- **Birdbook:** Birds. See linkedin.com/in/asha-rao\n\n### Skills")); for r in ["site", "asha"] { _ = Git.run(w + "/" + r, ["add", "."]); _ = Git.run(w + "/" + r, ["commit", "-qm", "more"]); _ = Git.run(w + "/" + r, ["push", "-q"]) }
        p.look(); check(wait { p.places.first { $0.kind == .github }?.shows("Birdbook") == true }, "Ready"); equal(p.linkedInPage.absoluteString, "https://www.linkedin.com/in/asha-rao/details/projects/", "Finds the page on LinkedIn")

        // From one place, on this Mac.
        p.askRemove("Birdbook", from: "github"); check(wait { p.reach != nil }, "Says what it does"); equal(p.reach?.repos.values.sorted(), ["GitHub profile"], "Only that repository"); equal(p.reach?.mentions, [], "Nothing else names it there"); let readme = text(w + "/asha/README.md"); equal(p.places.first { $0.kind == .github }?.shows("Birdbook"), true, "Nothing changes by asking")
        p.remove(publish: false); check(wait { p.working.isEmpty && p.canUndo && p.publish.count == 1 }, "Removed"); equal(Places.projects(text(w + "/asha/README.md"), .github).map(\.title), ["Fernway"], "From the file"); equal(p.publish.first?.message, "removed birdbook", "Waits to be published"); equal(p.mismatches, [], "It was on purpose, so nobody complains"); equal(p.pick, nil, "Done"); equal(p.gone, [], "Nothing to do on LinkedIn")
        p.undo(); equal(text(w + "/asha/README.md"), readme, "Undo"); check(wait { p.publish.isEmpty && p.saved.unpublished.isEmpty && p.saved.fine.isEmpty }, "All of it")

        // From everywhere, and to GitHub, with something newer there.
        _ = Git.run(tmp, ["clone", "-q", tmp + "/remote/site", tmp + "/other"]); write(tmp + "/other/new.txt", "from the web\n"); for a in [["config", "user.name", "bo"], ["config", "user.email", "bo@example.com"], ["add", "."], ["commit", "-q", "-m", "newer"], ["push", "-q"]] { _ = Git.run(tmp + "/other", a) }
        write(w + "/site/notes.txt", "mine, not finished\n"); p.askRemove("Fernway"); check(wait { p.reach != nil }, "Looks again"); equal(p.removeFrom, ["portfolio", "linkedin", "github"], "Everywhere"); equal(p.reach?.mentions.map { ($0 as NSString).lastPathComponent }, ["caseStudies.js"], "Points at what still names it, by its whole name"); equal(p.reach?.repos.values.sorted(), ["GitHub profile", "Site"], "Two repositories")
        p.remove(publish: true); check(wait(30) { p.note?.text == "Removed Fernway from 3 places and published it" }, "Removed and published: \(p.note?.text ?? "")"); check(Places.read(p.saved.paths).allSatisfy { $0.shows("Fernway") == nil }, "It is nowhere")
        for (r, f, k) in [("site", "src/data/projects.json", PlaceKind.portfolio), ("asha", "README.md", .github)] { equal(Places.projects(Git.run(tmp + "/remote/" + r, ["show", "main:" + f]).out, k).map(\.title), ["Birdbook"], "Nor on the other side: \(r)"); equal(Git.line(tmp + "/remote/" + r, ["log", "-1", "--format=%s", "main"]), "removed fernway", "With its own commit: \(r)") }
        equal(text(w + "/site/new.txt"), "from the web\n", "What was newer there is here now"); equal(Git.line(tmp + "/remote/site", ["show", "main:notes.txt"]), "mine", "Unfinished work stays here"); equal(p.pick, .removed("Fernway"), "Shows what is left to do"); equal(p.gone, ["Fernway"], "And LinkedIn, by hand"); check(p.needs.contains { $0.text == "Fernway has to be removed on LinkedIn" } && !p.canUndo && p.saved.unpublished.isEmpty, "It reminds of that"); p.removedThere("Fernway"); equal(p.gone, [], "Until it is done")

        // Not the only one, not over someone else's work, and nothing by surprise.
        p.pick = nil; check(wait { p.places.allSatisfy { $0.shows("Fernway") == nil } }, "Looked"); p.askRemove("Birdbook"); check(wait { p.reach != nil }, "Asked"); equal(p.removeFrom, [], "The only one of each list isn't chosen"); p.toggleRemove("portfolio"); check(wait { p.reach != nil }, "Chosen anyway"); let before = text(site); p.remove(publish: false); equal(p.note?.text, "Portfolio: it's the only project there", "Says why not"); equal(text(site), before, "Nothing changed")
        var d = Sample.writeUp; d.places = ["portfolio", "linkedin"]; p.saved.drafts = [d]; p.approve(d.id); check(wait { p.working.isEmpty && p.publish.count == 1 && p.places[0].shows("Seat Map") == true }, "Added one"); equal(p.toPaste.count, 1, "To paste"); p.askRemove("Seat Map"); check(wait { p.reach != nil }, "And away with it"); p.remove(publish: false); check(wait { p.working.isEmpty && p.places.allSatisfy { $0.shows("Seat Map") == nil } && p.publish.isEmpty }, "As if it was never there"); check(p.toPaste.isEmpty && p.gone.isEmpty, "It never was on LinkedIn")
        p.saved.drafts = [d]; p.approve(d.id); check(wait { p.working.isEmpty && p.publish.count == 1 && p.places[0].shows("Seat Map") == true }, "Added again, not published"); p.askRemove("Birdbook", from: "portfolio"); check(wait { p.reach != nil }, "Another one goes"); p.remove(publish: true); check(wait(30) { p.asksPublish != nil }, "Asks first when more would go out"); equal(p.asksPublish?.message, "added seat map and removed birdbook", "And says what"); equal(Git.line(tmp + "/remote/site", ["log", "-1", "--format=%s", "main"]), "removed fernway", "Nothing went out"); p.undo()
        _ = Git.run(tmp + "/other", ["pull", "-q"]); write(tmp + "/other/notes.txt", "theirs\n"); _ = Git.run(tmp + "/other", ["commit", "-qam", "clash"]); _ = Git.run(tmp + "/other", ["push", "-q"]); check(wait { p.places[0].shows("Birdbook") == true && p.working.isEmpty }, "Back"); p.askRemove("Birdbook", from: "portfolio"); check(wait { p.reach != nil }, "Once more"); let here = text(site); p.remove(publish: true); check(wait { p.note?.text == "GitHub has newer changes that don't go together with yours. Pull them first" }, "Newer changes that clash: \(p.note?.text ?? "")"); check(text(site) == here && text(w + "/site/notes.txt") == "mine, not finished\n", "Then nothing is changed"); check(text(li).contains("Birdbook"), "Nowhere")
    }

    static func resume() {
        guard Tool.path("tectonic") != nil else { return print("skip  tectonic isn't installed") }
        let w = tmp + "/w", dir = w + "/resumes"
        func tex(_ filler: Int) -> String {
            "\\documentclass{article}\n\\newcommand{\\resumeSubHeadingListStart}{}\n\\newcommand{\\resumeSubHeadingListEnd}{}\n\\newcommand{\\resumeItemListStart}{}\n\\newcommand{\\resumeItemListEnd}{}\n\\newcommand{\\resumeItem}[1]{\\par #1}\n\\newcommand{\\href}[2]{#2}\n\\newcommand{\\resumeProjectHeading}[2]{\\par #1 #2}\n\\begin{document}\n"
                + (0..<filler).map { "Line \($0)\\par\n" }.joined() + Sample.resume.replacingOccurrences(of: "  {Engineer}{Oct 2024 -- Present}", with: "Engineer Oct 2024 -- Present") + "\\end{document}\n"
        }
        write(dir + "/Asha_Rao_Frontend.tex", tex(2)); write(dir + "/Asha_Rao_Maps.tex", tex(22))
        for n in ["Frontend", "Maps"] { switch Resume.build(text(dir + "/Asha_Rao_\(n).tex"), name: "a.tex") { case .success(let d): try! d.write(to: URL(fileURLWithPath: dir + "/Asha_Rao_\(n).pdf")); case .failure(let e): return check(false, "Builds a resume: \(e.text)") } }
        check(Resume.pages(at: dir + "/Asha_Rao_Frontend.pdf") == 1 && Resume.pages(at: dir + "/Asha_Rao_Maps.pdf") == 1, "Builds resumes")
        write(w + "/site/src/data/projects.json", Sample.portfolio); try! fm.createDirectory(atPath: w + "/site/public", withIntermediateDirectories: true); try! fm.copyItem(atPath: dir + "/Asha_Rao_Frontend.pdf", toPath: w + "/site/public/resume-frontend.pdf"); write(w + "/site/public/other.pdf", "other")
        let p = ProfileModel(); p.load(); p.saved.paths = ProfilePaths(portfolio: w + "/site", resumes: dir, projects: []); p.look(); check(wait { p.places.count == 3 }, "Finds the resumes"); equal(p.places.filter { $0.kind == .resume }.map(\.name), ["Frontend", "Maps"], "Without the name of the person"); check(!p.mismatches.contains { $0.id.hasPrefix("pdf") }, "Their PDFs are new")
        var d = Sample.writeUp; d.places = ["resume:Asha_Rao_Frontend.tex"]; d.instead = [:]; p.saved.drafts = [d]; let old = fm.contents(atPath: dir + "/Asha_Rao_Frontend.pdf")
        p.approve(d.id); check(wait(60) { p.working.isEmpty && p.canUndo }, "Puts it on a resume"); let new = fm.contents(atPath: dir + "/Asha_Rao_Frontend.pdf"); check(new != old && new == fm.contents(atPath: w + "/site/public/resume-frontend.pdf"), "Builds the PDF, and the copy on the site"); equal(text(w + "/site/public/other.pdf"), "other", "No other file"); p.undo(); check(fm.contents(atPath: dir + "/Asha_Rao_Frontend.pdf") == old && fm.contents(atPath: w + "/site/public/resume-frontend.pdf") == old, "Undo puts both back")
        // From a resume: a new PDF, the copy on the site too, and a link to it stays a link.
        try! fm.createDirectory(atPath: w + "/linkedin/media", withIntermediateDirectories: true); write(w + "/linkedin/05-projects.md", Sample.linkedin); try! fm.createSymbolicLink(atPath: w + "/linkedin/media/Frontend.pdf", withDestinationPath: dir + "/Asha_Rao_Frontend.pdf"); p.saved.paths.linkedin = w + "/linkedin"; p.saved.drafts = []; p.look(); check(wait { p.places.count == 4 && p.places.allSatisfy { $0.shows("Seat Map") == nil } }, "With LinkedIn")
        p.askRemove("Crumb", from: "resume:Asha_Rao_Frontend.tex"); check(wait { p.reach != nil }, "Asks"); p.remove(publish: false); check(wait(60) { p.working.isEmpty && p.canUndo }, "Removed from a resume"); let less = fm.contents(atPath: dir + "/Asha_Rao_Frontend.pdf"); check(less != old && less == fm.contents(atPath: w + "/site/public/resume-frontend.pdf") && PDFDocument(data: less ?? Data())?.string?.contains("Crumb") == false, "The PDF is without it, and the copy"); equal(try? fm.destinationOfSymbolicLink(atPath: w + "/linkedin/media/Frontend.pdf"), dir + "/Asha_Rao_Frontend.pdf", "The link is still one"); p.undo(); check(fm.contents(atPath: dir + "/Asha_Rao_Frontend.pdf") == old, "And back"); check(wait { p.places.contains { $0.shows("Crumb") == true } }, "Everywhere")
        d.places = ["resume:Asha_Rao_Maps.tex", "portfolio"]; d.resumePoints = (0..<20).map { "Point \($0)" }; p.saved.drafts = [d]; let src = text(dir + "/Asha_Rao_Maps.tex"); check(wait { p.places.allSatisfy { $0.shows("Seat Map") == nil } }, "Looked again")
        p.approve(d.id); check(wait(60) { p.working.isEmpty && p.note?.isProblem == true }, "Not when it gets longer"); equal(p.note?.text, "That makes your Maps resume 2 pages long. Choose a project it replaces", "And it says why"); check(text(dir + "/Asha_Rao_Maps.tex") == src && text(w + "/site/src/data/projects.json") == Sample.portfolio, "Then nothing is changed anywhere")
        // New words for one that is there: in its place, and never another page.
        var n = Sample.update; n.places = ["resume:Asha_Rao_Maps.tex"]; n.update!.words = ["resume:Asha_Rao_Maps.tex": .init(kicker: "Maps and Routes", points: ["Found **quiet routes**."], dates: "May – Dec 2026")]; p.saved.drafts = [n]; p.approve(n.id); check(wait(60) { p.working.isEmpty && p.canUndo }, "Changes a resume"); equal(p.note?.text, "Updated Fernway in Maps", "And says which"); let said = PDFDocument(url: URL(fileURLWithPath: dir + "/Asha_Rao_Maps.pdf"))?.string ?? ""; check(said.contains("Maps and Routes") && said.contains("Found quiet routes") && !said.contains("Kept the map") && said.contains("May – Dec"), "The PDF has the new words"); p.undo(); equal(text(dir + "/Asha_Rao_Maps.tex"), src, "And back"); check(wait { p.publish.isEmpty && p.places.contains { $0.text == src } }, "Looked")
        n.update!.words["resume:Asha_Rao_Maps.tex"]!.points = (0..<20).map { "Point \($0)" }; p.saved.drafts = [n]; p.approve(n.id); check(wait(60) { p.working.isEmpty && p.note?.isProblem == true }, "Not when it gets longer"); equal(p.note?.text, "That makes your Maps resume 2 pages long. Make its points shorter", "And what to do"); equal(text(dir + "/Asha_Rao_Maps.tex"), src, "Nothing is changed")
        write(dir + "/Asha_Rao_Maps.tex", src.replacingOccurrences(of: "\\begin{document}", with: "\\begin{document}\\nope")); try! fm.setAttributes([.modificationDate: Date().addingTimeInterval(300)], ofItemAtPath: dir + "/Asha_Rao_Maps.tex"); p.look(); check(wait { p.mismatches.contains { $0.title == "The PDF of your Maps resume is old" } }, "Notices an old PDF")
        if let m = p.mismatches.first(where: { $0.id.hasPrefix("pdf") }) { p.fix(m) }; check(wait(60) { p.working.isEmpty && p.note?.isProblem == true && p.note!.text.hasPrefix("Maps resume:") }, "Says what is wrong with a resume that can't be built")
    }

    /// Clicks and types in the real window, which is off the screen and doesn't take the keyboard.
    /// A window nobody sees, and someone who clicks and types in it.
    @MainActor final class Hand {
        let w = Quiet(contentRect: NSRect(x: -20000, y: -20000, width: 1240, height: 800), styleMask: [.borderless], backing: .buffered, defer: false)
        init(_ m: Model) { w.contentView = NSHostingView(rootView: Root(model: m)); w.orderFrontRegardless(); w.makeKey() }
        func spin(_ s: Double = 0.25) { RunLoop.main.run(until: Date().addingTimeInterval(s)) }
        func send(_ t: NSEvent.EventType, _ x: Double, _ y: Double) { w.sendEvent(NSEvent.mouseEvent(with: t, location: NSPoint(x: x, y: 800 - y), modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: w.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!) }
        func click(_ x: Double, _ y: Double) { send(.leftMouseDown, x, y); spin(0.05); send(.leftMouseUp, x, y); spin() }
        func type(_ s: String, enter: Bool = false) {
            guard let t = w.firstResponder as? NSTextView else { return check(false, "There is something to type \"\(s)\" in") }
            t.selectAll(nil); t.insertText(s, replacementRange: t.selectedRange()); spin()
            if enter { t.doCommand(by: #selector(NSResponder.insertNewline(_:))); spin() }
        }
    }
    /// The three pages of settings.
    static func settings() {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory); NSApp.appearance = NSAppearance(named: .darkAqua)
        let m = Model(); Sample.fill(m, ""); m.tab = .settings; m.settings = .invoices; let h = Hand(m); h.spin(0.6)
        // Invoices. What you fill in once opens on a click, one at a time.
        h.click(420, 128); h.click(520, 164); h.type("Asha R. Rao"); equal(m.details.name, "Asha R. Rao", "Opened it and changed the name"); h.click(420, 128); h.click(420, 172); h.click(520, 215); h.type("Harbour Museum\nPier 3"); equal(m.details.billTo, "Harbour Museum\nPier 3", "Changed who pays"); h.click(420, 172)
        h.click(1115, 128); h.type("650"); equal(m.details.rate, 650, "A rate"); h.type("abc"); equal(m.details.rate, 650, "Nonsense is ignored"); h.type(""); equal(m.details.rate, 650, "It always has one"); h.click(1115, 172); h.type(""); equal(m.details.usualHours, nil, "Usual hours can be left empty"); h.type("45"); equal(m.details.usualHours, 45, "Or not")
        h.click(1165, 260); h.type("40"); equal(m.details.dueDay, 31, "No day after the 31st"); h.click(1140, 348); h.type("14"); equal(m.details.payIn, 14, "Late sooner")
        h.click(1070, 304); h.type("1"); equal(m.details.remindDay, 1, "A day for the reminder"); h.type("15"); equal(m.details.remindDay, 15, "And a longer one"); check(m.details.remindSince.timeIntervalSinceNow > -5, "It counts from now on"); h.type("40"); equal(m.details.remindDay, 31, "Not past the 31st"); h.type(""); equal(m.details.remindDay, nil, "And took it away")
        h.click(560, 436); h.type("Invoice {number}, Asha"); equal(m.details.file, "Invoice {number}, Asha", "The name of the file"); h.click(459, 524); equal(m.details.workFolders, [], "Removed a folder")
        var login = 0; m.toggleLogin = { login += 1; m.opensAtLogin.toggle() }; h.click(1199, 45); check(login == 1 && m.opensAtLogin, "Opens at login"); h.click(1166, 45); check(h.w.childWindows?.count == 1, "The small i says more"); h.w.childWindows?.forEach { $0.close() }; h.spin()
        // Jobs.
        h.click(337, 45); equal(m.settings, .jobs, "Went to those of jobs"); h.click(670, 128); equal(m.jobs.rules.on, false, "No search every day"); h.click(670, 128); equal(m.jobs.rules.on, true, "And again")
        h.click(600, 216); h.type("9"); equal(m.jobs.rules.perDay, 5, "At most 5 drafts a day"); h.type("0"); equal(m.jobs.rules.perDay, 0, "Or none"); h.click(600, 260); h.type(""); equal(m.jobs.rules.minimum, nil, "Any pay")
        h.click(900, 145); h.spin(); let box = h.w.firstResponder as? NSTextView; equal(box?.selectedRange(), NSRange(location: (m.jobs.rules.roles as NSString).length, length: 0), "Opens with nothing selected, so one key can't wipe it"); h.type("Maps, remote only"); equal(m.jobs.rules.roles, "Maps, remote only", "Changed what I want"); (h.w.firstResponder as? NSTextView)?.doCommand(by: #selector(NSResponder.cancelOperation(_:))); h.spin(0.4); h.click(1140, 198); h.type(" Kiteday ", enter: true); equal(m.jobs.rules.avoid, ["Old Employer", "Kiteday"], "Another company to leave out")
        h.click(1140, 198); h.type("Kiteday", enter: true); equal(m.jobs.rules.avoid.count, 2, "Not twice"); m.jobs.rules.avoid.removeLast(); h.spin(); h.click(1061, 198); equal(m.jobs.rules.avoid, [], "Clicked the cross of one")
        h.click(950, 374); h.click(1000, 410); h.type("Usha"); equal(m.jobs.about.first, "Usha", "Changed the first name"); h.click(950, 374)
        h.click(900, 566); h.type("15 days"); equal(m.jobs.about.answers.first?.answer, "15 days", "Changed an answer"); h.click(1194, 607); equal(m.jobs.about.answers.map(\.question).contains("Expected salary"), false, "Removed one"); h.click(1200, 532); equal(m.jobs.about.answers.last?.question, "", "Added one")
        h.click(670, 392); equal(m.jobs.helperOn, false, "The helper is off"); h.click(670, 392); equal(m.jobs.helperOn, true, "And on")
        // Profile.
        h.click(480, 45); equal(m.settings, .profile, "Went to those of the profile"); h.click(680, 128); equal(m.profile.saved.paths.portfolio, "", "No portfolio"); h.click(1194, 128); equal(m.profile.saved.paths.projects, [], "No folder with projects")
        // A wide window has three columns, up to its edge.
        h.w.setContentSize(NSSize(width: 1700, height: 800)); m.settings = .invoices; h.spin(0.4); h.click(1525, 172); h.type("5"); equal(m.details.remindDay, 5, "The third column"); h.click(1660, 45); equal(login, 2, "The switch is at the edge")
        m.settings = .jobs; h.spin(0.4); h.click(1441, 478); h.type("Only by train"); equal(m.jobs.about.answers[2].answer, "Only by train", "The second half of the answers"); h.click(910, 478); equal(m.jobs.about.answers.count, 3, "Removed one of the first half")
    }
    static func window() {
        _ = NSApplication.shared; NSApp.setActivationPolicy(.accessory); NSApp.appearance = NSAppearance(named: .darkAqua)
        let m = Model(); m.discard = { try? fm.removeItem(atPath: $0) }; Sample.fill(m, ""); m.details.folder = tmp + "/made"
        let hand = Hand(m); func spin(_ s: Double = 0.25) { hand.spin(s) }
        @MainActor func send(_ t: NSEvent.EventType, _ x: Double, _ y: Double) { hand.send(t, x, y) }
        @MainActor func click(_ x: Double, _ y: Double) { hand.click(x, y) }
        @MainActor func type(_ s: String) { hand.type(s) }
        spin(0.6)
        click(566, 226); type("4:30"); check(m.open!.rows[0].hours == 4.5 && !m.open!.rows[0].guess, "Typed hours"); type("abc"); check(m.open!.rows[0].hours == 4.5, "Nonsense is ignored"); type("5")
        click(632, 226); type("650"); check(m.open!.rows[0].rate == 650, "Typed a rate")
        click(330, 265); type("Seat map, first version"); click(566, 265); spin(); check(m.names.values.contains("Seat map, first version"), "A new name is remembered for the project")
        send(.leftMouseDown, 216, 226); spin(0.05); for y in stride(from: 230.0, through: 306, by: 8) { send(.leftMouseDragged, 216, y); spin(0.02) }; check(m.open!.rows.map(\.rate) == [500, 500, 650], "Rows move while dragging"); send(.leftMouseUp, 216, 306); spin(); check(m.open!.rows.map(\.rate) == [500, 500, 650], "Dragged a row to the end")
        click(770, 304); check(m.open!.rows.count == 2 && m.note?.canUndo == true, "Removed a row"); m.undo(); spin(); check(m.open!.rows.count == 3, "Got it back")
        click(245, 346); check(m.open!.rows.count == 4, "Added a row"); click(330, 343); type("Programme pages"); click(566, 343); type("3h 15m"); check(m.open!.rows[3].name == "Programme pages" && m.open!.rows[3].hours == 3.25, "Filled it in")
        let n = m.finds.count; for y in stride(from: 430.0, through: 480, by: 4) where m.finds.count == n { click(743, y) }; check(m.finds.count == n - 1 && m.open!.rows.count == 5, "Added what was found")
        click(735, 769); spin(0.5); let f = tmp + "/made/Marigold Invoice 09.pdf"; check(OldInvoice.read(f)?.total == m.open!.total && m.open!.saved != nil, "Saved the PDF")
        m.log.days["2026-12-15"] = [home + "/work/ticket-shop": DayWork(minutes: 120)]; m.refresh(); spin(); let h = m.open!.hours; click(495, m.open!.rows.firstIndex { $0.id == m.updates.first?.row }.map { 226 + 39 * Double($0) } ?? 0); check(m.open!.hours == h + 2 && m.updates.isEmpty, "Clicked the new hours of a saved invoice"); m.undo(); spin()
        click(760, 160); check(m.open!.hours == h + 2 && m.open!.isChanged, "Synced"); click(735, 769); click(735, 769); equal(m.open!.sent, nil, "A double click on it doesn't mean it was sent"); spin(0.5); check(OldInvoice.read(f)?.total == m.open!.total && !m.open!.isChanged, "Saved it again")
        spin(1.1); click(735, 769); equal(m.open!.sent, .today, "It was sent"); click(735, 769); equal(m.open!.paid, nil, "Nor does one on that mean it was paid"); spin(1.1); click(735, 769); equal(m.open!.paid, .today, "It was paid"); m.markUnsent(); spin()
        do {
            let was = m.invoices, id = m.openID!; for (i, ago) in [(0, 45), (1, 40)] { let o = m.invoices[i]; m.invoices[i].imported = false; m.invoices[i].saved = .init(at: .whole, file: "", number: o.number, date: o.date, rows: o.rows); m.invoices[i].sent = Day.today.adding(-ago) }; spin()
            m.copy = { _ in }; click(620, 94); equal(m.invoices[0].asked, .today, "Copied a reminder"); click(725, 94); equal(m.invoices.map(\.paid), [.today, nil, nil], "Marked one as paid above the invoice"); click(725, 94); equal(m.invoices[1].paid, nil, "The next one doesn't go with it"); spin(1.1); click(300, 94); equal(m.open?.number, 8, "A click opens it"); m.invoices = was; m.show(id); spin()
        }
        click(90, 172); check(m.tab == .profile, "Went to Profile"); click(90, 774); check(m.tab == .settings && m.settings == .profile, "Went to Settings, to those of the profile")
        let letter = tmp + "/made/Letter.pdf"; m.jobs.place = { _ in URL(fileURLWithPath: letter) }; Sample.jobs(m.jobs, "jobletter"); m.tab = .jobs; spin(); click(1162, 407); check(PDFDocument(url: URL(fileURLWithPath: letter))?.string?.contains("Fernway is a trail map") == true, "Saved a letter as a PDF")
        m.tab = .profile; Sample.profile(m.profile, "draft"); spin(); click(1060, 171); type("Seats for Theatres"); check(m.profile.drafts.first?.kicker == "Seats for Theatres", "Changed a draft"); click(1116, 103); check(m.profile.drafts.first?.places.contains("resume:Maps.tex") == true || m.profile.shownPlace == "resume:Maps.tex", "Picked another resume")
        m.profile.saved.drafts = []; m.profile.pick = nil; Sample.profile(m.profile, ""); spin(); click(580, 281); check(m.profile.outdated.isEmpty && m.profile.saved.right?["fernway"] != nil, "Said that old words are fine"); click(750, 308); check(m.profile.pick == .remove("Fernway") && m.profile.removeFrom.count == 4, "Clicked the cross: \(m.profile.removeFrom)"); click(506, 341); check(m.profile.pick == .remove("Birdbook") && m.profile.removeFrom == ["linkedin"], "Clicked one place"); click(1209, 30); check(m.profile.pick == nil, "Closed it")
    }
}

MainActor.assumeIsolated {
    switch part {
    case "invoice": Parts.invoice(); case "page": Parts.page(); case "log": Parts.log(); case "finds": Parts.finds()
    case "model": Parts.model(); case "places": Parts.placesPart(); case "profile": Parts.profile(); case "outdated": Parts.outdated(); case "removing": Parts.removing(); case "resume": Parts.resume(); case "window": Parts.window(); case "settings": Parts.settings()
    case "jobs": Parts.jobs(); case "answers": Parts.answers(); case "tailor": Parts.tailor(); case "search": Parts.search(); case "prepare": Parts.prepare(); case "helper": Parts.helper(); case "preview": Parts.preview()
    default: check(false, "There is no part \(part)")
    }
}
try? fm.removeItem(atPath: tmp)
print("\(part): \(passed) passed" + (failed > 0 ? ", \(failed) failed" : ""))
exit(failed > 0 ? 1 : 0)
