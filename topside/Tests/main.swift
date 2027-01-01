import SQLite3
import SwiftUI

var failed = 0
func check(_ ok: Bool, _ name: String) { print(ok ? "ok    \(name)" : "FAIL  \(name)"); if !ok { failed += 1 } }
func line(_ o: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: o, options: [.withoutEscapingSlashes]) }
func user(_ t: String, _ at: String, _ extra: [String: Any] = [:]) -> Data {
    line(["type": "user", "timestamp": "2026-12-29T10:\(at).000Z", "message": ["content": t]].merging(extra) { $1 })
}
func stop(_ at: String) -> Data { line(["type": "system", "subtype": "stop_hook_summary", "timestamp": "2026-12-29T10:\(at).000Z"]) }
func says(_ b: [String: Any]) -> Data { line(["type": "assistant", "message": ["content": [b]]]) }

extension Transcript { mutating func feed(_ line: Data) { feed(line, history: false) } }
var t = Transcript()
t.feed(user("go", "00:00")); t.feed(user("more", "01:00")); t.feed(stop("05:00"))
check(t.runs == [300], "a run lasts from the first prompt to the stop")
t.feed(user("go", "06:00")); t.feed(user("[Request interrupted by user]", "07:00")); t.feed(user("again", "08:00")); t.feed(stop("09:00"))
check(t.runs == [300, 60], "an interrupted run is not counted")
t.feed(user("x", "10:00", ["isMeta": true])); check(t.runStart == nil, "meta messages don't start a run")
t.feed(user("x", "10:00", ["isSidechain": true])); check(t.runStart == nil, "subagent messages don't start a run")
t.feed(says(["type": "tool_use", "id": "a", "name": "Bash", "input": ["description": "Run the tests"]]))
check(t.activity == "Run the tests", "activity comes from the tool description")
t.feed(says(["type": "tool_use", "id": "q", "name": "AskUserQuestion", "input": ["questions": [["question": "Which one?"]]]]))
check(t.openQuestion?.text == "Which one?", "an open question is noticed")
t.feed(line(["type": "user", "message": ["content": [["type": "tool_result", "tool_use_id": "q"]]]]))
check(t.openQuestion == nil, "an answered question is cleared")

// Antigravity
do {
    let now = Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded()), dir = FileManager.default.temporaryDirectory.appendingPathComponent("topside-antigravity-" + UUID().uuidString).path
    defer { try? FileManager.default.removeItem(atPath: dir) }
    func number(_ v: UInt64) -> Data { var v = v, d = Data(); repeat { d.append(UInt8(v & 0x7f) | (v > 0x7f ? 0x80 : 0)); v >>= 7 } while v > 0; return d }
    func pb(_ f: [(Int, Any)]) -> Data {
        f.reduce(into: Data()) { d, x in
            if let n = x.1 as? Int { d += number(UInt64(x.0 << 3)) + number(UInt64(n)); return }
            let b = x.1 as? Data ?? (x.1 as? Date).map { pb([(1, Int($0.timeIntervalSince1970)), (2, 500_000_000)]) } ?? Data((x.1 as! String).utf8)
            d += number(UInt64(x.0 << 3 | 2)) + number(UInt64(b.count)) + b
        }
    }
    let m = Proto(pb([(1, 7), (1, 9), (300, "text"), (4, pb([(2, "inner")])), (5, now)]))
    check(m.number(1) == 7 && m.text(300) == "text" && m[4].text(2) == "inner" && m[5].date == now.addingTimeInterval(0.5) && !m.has(6) && m[6].text(1) == "", "fields of a stored message are found by number")
    let cut = pb([(1, 7), (2, String(repeating: "x", count: 300))]); check((0...cut.count).allSatisfy { Proto(cut.prefix($0)).number(3) == 0 } && Proto(Data([0xff, 0xff])).number(1) == 0, "a message that was cut off does no harm")

    func hex(_ d: Data) -> String { "X'" + d.map { String(format: "%02x", $0) }.joined() + "'" }
    func sql(_ path: String, _ q: [String]) { var db: OpaquePointer?; sqlite3_open(path, &db); for x in q where sqlite3_exec(db, x, nil, nil, nil) != SQLITE_OK { check(false, "test database: \(String(cString: sqlite3_errmsg(db)))") }; sqlite3_close(db) }
    func path(_ id: String, _ app: String) -> String { "\(dir)/\(app)/conversations/\(id).db" }
    var counts: [String: Int] = [:]
    /// Adds steps, or changes the newest one.
    func put(_ id: String, _ steps: [(Int, Int, Double, Data, Data?, Data?)], app: String = "antigravity", folder: String = "/p/shop", parent: String = "", replace: Bool = false) {
        let p = path(id, app); var q: [String] = []
        if !FileManager.default.fileExists(atPath: p) {
            try? FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
            q = ["CREATE TABLE steps (idx integer, step_type integer, status integer, metadata blob, task_details blob, step_payload blob, PRIMARY KEY (idx))", "CREATE TABLE trajectory_metadata_blob (id text, data blob)",
                 "INSERT INTO trajectory_metadata_blob VALUES ('main', \(hex(pb([(1, pb([(1, "file://" + folder)]))] + (parent.isEmpty ? [] : [(5, parent)]) + [(6, parent.isEmpty ? id : parent)]))))"]
        }
        for (type, status, ago, about, payload, task) in steps {
            let i = replace ? counts[id]! - 1 : counts[id] ?? 0; counts[id] = i + 1
            q.append("INSERT OR REPLACE INTO steps VALUES (\(i), \(type), \(status), \(hex(pb([(1, now.addingTimeInterval(-ago))]) + about)), \(task.map(hex) ?? "NULL"), \(payload.map(hex) ?? "NULL"))")
        }
        sql(p, q)
    }
    typealias S = (Int, Int, Double, Data, Data?, Data?)
    func asks(_ t: String, _ ago: Double) -> S { (14, 3, ago, Data(), pb([(19, pb([(2, t)]))]), nil) }
    func says(_ t: String, _ ago: Double, status: Int = 3, tools: Bool = false, by: Int = 24) -> S { (15, status, ago, pb([(9, pb([(2, 1000), (3, 100), (5, 10000), (6, by)]))]), pb([(20, pb([(1, t)] + (tools ? [(7, "x")] : [])))]), nil) }
    func tool(_ n: String, _ a: [String: Any], _ ago: Double, status: Int = 3, task: String? = nil) -> S { (132, status, ago, pb([(4, pb([(1, "c"), (2, n), (3, line(a))]))]), nil, task.map { pb([(1, $0), (4, "npm test"), (7, "Run the tests"), (8, now.addingTimeInterval(-ago))]) }) }
    func fails(_ t: String, _ ago: Double, code: Int = 0) -> S { (17, 3, ago, Data(), pb([(24, pb([(3, pb([(1, t), (7, code)]))]))]), nil) }
    func message(_ t: String, _ ago: Double) -> S { (101, 3, ago, Data(), pb([(114, pb([(1, t)]))]), nil) }

    put("work", [asks("Make the cart faster\nplease", 300), says("", 290, tools: true), tool("edit_file", ["Path": "/p/shop/src/cart.ts"], 280), tool("update_focus", ["focus": "x"], 270)])
    put("allow", [asks("go", 90), tool("run_command", ["CommandLine": "npm test", "toolSummary": "Run the tests"], 60, status: 9)])
    put("ask", [asks("go", 90), tool("ask_question", ["questions": [["question": "Which colour?"]]], 50, status: 9)])
    put("plan", [asks("go", 90), tool("exit_plan_mode", ["plan": "1. x"], 50, status: 9)])
    put("done", [asks("go", 400), says("**All done.** The cart is fast.\nMore.", 100)])
    put("question", [asks("go", 400), says("It works.\n\nShould I push it?", 100)])
    put("limit", [asks("go", 400), fails("Individual quota reached. Resets in 3h", 100, code: 429)])
    put("third", [asks("go", 400), says("", 300, tools: true, by: 26), fails("Third-party quota reached. Please switch", 100, code: 429)])
    put("error", [asks("go", 400), fails("The model is gone", 100)])
    put("retry", [asks("go", 400), fails("API error (attempt 1): request failed", 100)])
    put("stopped", [asks("go", 400), tool("run_command", ["CommandLine": "x"], 100, status: 6)])
    put("behind", [asks("go", 400), tool("run_command", ["CommandLine": "npm test"], 350, task: "behind/task-1"), says("The tests are running.", 300)])
    put("server", [asks("go", 20000), tool("run_command", ["CommandLine": "npm start"], 19000, task: "server/task-1"), says("The server is up.", 18000)])
    put("main", [asks("go", 400), tool("invoke_subagent", ["Role": "x"], 350), says("Two agents are at it.", 300)])
    put("agent", [asks("Draw the icons", 340), tool("generate_image", [:], 20)], parent: "main"); put("agent2", [asks("Done already", 340), says("Here.", 310)], parent: "main")
    put("gone", [asks("go", 90000), says("Long ago.", 88000)])
    put("quiet", [asks("go", 9000), says("", 8000, tools: true)])
    put("edit", [asks("In the editor", 400), says("Fine.", 200)], app: "antigravity-ide", folder: "/p/my%20site"); put("term", [asks("In the terminal", 400), says("Fine.", 200)], app: "antigravity-cli")
    try? FileManager.default.createDirectory(atPath: dir + "/antigravity", withIntermediateDirectories: true)
    sql(dir + "/antigravity/conversation_summaries.db", ["CREATE TABLE conversation_summaries (conversation_id text, title text, preview text)", "INSERT INTO conversation_summaries VALUES ('done', 'Cart speed', 'p'), ('question', '', 'Push it')"])
    for app in Antigravity.apps.keys { for f in (try? FileManager.default.contentsOfDirectory(atPath: "\(dir)/\(app)/conversations")) ?? [] { try? FileManager.default.setAttributes([.modificationDate: now.addingTimeInterval(f == "gone.db" ? -88000 : f == "quiet.db" ? -8000 : -5)], ofItemAtPath: "\(dir)/\(app)/conversations/\(f)") } }

    let a = Antigravity(dir: dir), old = Date.distantPast
    func look(_ started: Date? = old, _ at: Date = now) -> [String: Session] { Dictionary(uniqueKeysWithValues: Antigravity.sessions(a.talks(since: old, now: at), started: started, terminal: 77, aliases: ["/p/shop": "Shop"], now: at).map { ($0.id, $0) }) }
    let l = look()
    check(l["work"]!.state == .working && l["work"]!.detail == "Editing cart.ts" && l["work"]!.title == "Make the cart faster" && l["work"]!.project == "Shop" && Int(now.timeIntervalSince(l["work"]!.since)) == 299, "a conversation at work says what it does")
    check(l["allow"]!.state == .needsYou && l["allow"]!.detail == "Asked for permission: Run the tests" && l["allow"]!.waiting && !l["allow"]!.canReview && l["allow"]!.asked! > l["allow"]!.since, "one that waits for permission needs you")
    check(l["ask"]!.detail == "Which colour?" && l["plan"]!.detail == "A plan is ready for you to approve" && l["plan"]!.state == .needsYou, "questions and plans too")
    check(l["done"]!.state == .finished && l["done"]!.detail == "All done. The cart is fast." && l["done"]!.title == "Cart speed" && l["done"]!.ended && l["done"]!.canReview && !l["done"]!.canCheck, "a reply without tools ends it")
    check(l["question"]!.state == .needsYou && l["question"]!.detail == "Should I push it?" && l["question"]!.title == "Push it", "a closing question waits for you")
    check(l["limit"]!.outOfUsage && !l["limit"]!.usesOther && l["limit"]!.detail == "Ran out of Antigravity usage before finishing" && l["third"]!.outOfUsage && l["third"]!.usesOther, "it is known which of the two limits ran out")
    check(l["error"]!.detail == "Stopped with an error" && l["error"]!.state == .needsYou && !l["error"]!.outOfUsage && l["retry"]!.state == .working, "an error stops it, unless it tries again")
    check(l["stopped"]!.interrupted && l["stopped"]!.state == .finished && l["stopped"]!.ended, "one that was stopped by hand")
    check(l["behind"]!.state == .working && l["behind"]!.inBackground && l["behind"]!.detail == "Waiting for 1 command" && l["behind"]!.helpers.first?.name == "Run the tests", "a command in the background keeps it at work")
    check(l["server"]!.state == .idle && l["server"]!.helpers.isEmpty, "one that runs for hours is a server")
    check(l["main"]!.helpers.map(\.id) == ["agent"] && l["main"]!.detail == "Waiting for 1 agent" && l["main"]!.helpers[0].activity == "Making a picture" && l["agent"] == nil, "agents are shown under the conversation that started them")
    check(l["gone"] == nil && l["quiet"]!.state == .idle && l["quiet"]!.interrupted, "old ones are left out, and one that went quiet isn't at work")
    check(l["edit"]!.app == "com.google.antigravity-ide" && l["edit"]!.cwd == "/p/my site" && l["edit"]!.project == "my site" && l["term"]!.pid == 77 && l["term"]!.app.isEmpty && l["done"]!.app == "com.google.antigravity", "each knows its app")
    check(look(nil).isEmpty && look(now.addingTimeInterval(-10))["work"]!.interrupted && look(now.addingTimeInterval(-10))["allow"]!.state == .finished, "without Antigravity nothing is shown, and a restart ends what was going on")

    put("behind", [message("[Message] sender=behind/task-1 content=Background command is still running after 2m", 40)]); check(look()["behind"]!.helpers.count == 1, "a command that takes long isn't over")
    put("behind", [message("[Message] sender=behind/task-1 content=Task finished with result: 0", 30)]); check(look()["behind"]!.state == .working && look()["behind"]!.helpers.isEmpty && look(old, now.addingTimeInterval(600))["behind"]!.state == .finished, "its end sets the conversation to work again, or not")
    put("behind", [says("All tests pass.", 10)]); check(look()["behind"]!.detail == "All tests pass." && a.talks(since: old, now: now).first { $0.id == "behind" }!.log.done.map { Int($0.took) } == [390], "and only the last reply counts as done")
    put("allow", [tool("run_command", ["CommandLine": "npm test", "toolSummary": "Run the tests"], 60, status: 2)], replace: true); check(look()["allow"]!.state == .working && look()["allow"]!.detail == "Run the tests", "an answer changes the same step")
    put("allow", [tool("run_command", ["CommandLine": "cd '/p/other app' && npm test"], 60)], replace: true); put("allow", [says("Yes.", 20)]); check(look()["allow"]!.detail == "Yes." && a.edits("allow").places.map(\.path) == ["/p/other app"] && a.edits("work").edits.map(\.path) == ["/p/shop/src/cart.ts"], "then it goes on, and a review knows the files and folders")
    sql(path("done", "antigravity"), ["DELETE FROM steps"]); counts["done"] = 0; put("done", [asks("Something else", 50)]); check(look()["done"]!.state == .working, "going back to an earlier message starts over")
    put("term", [asks("Newer copy", 30)], app: "antigravity"); counts["term"] = 2; check(look()["term"]!.app == "com.google.antigravity", "of two copies the newer one counts")
    check(a.talks(since: old, now: now).first { $0.id == "third" }!.log.costs.isEmpty && abs(a.talks(since: old, now: now).first { $0.id == "question" }!.log.costs[0].amount - 0.0026) < 1e-9, "only Gemini models count towards the Gemini limit")
    check(!FileManager.default.fileExists(atPath: path("work", "antigravity") + "-wal") && !FileManager.default.fileExists(atPath: path("work", "antigravity") + "-shm"), "reading leaves nothing behind")
    // While it is open in Antigravity, the newest steps are in a second file.
    var live: OpaquePointer?; sqlite3_open(path("error", "antigravity"), &live); sqlite3_exec(live, "PRAGMA journal_mode=WAL", nil, nil, nil); let again = asks("again", 15)
    sqlite3_exec(live, "INSERT INTO steps VALUES (2, 14, 3, \(hex(pb([(1, now.addingTimeInterval(-15))]))), NULL, \(hex(again.4!)))", nil, nil, nil); check(look()["error"]!.state == .working, "steps are seen as soon as they are written"); sqlite3_close(live)

    func usage(_ g: [[String: Any]], _ s: String = "SUCCESS") -> Limits? { parseAntigravityLimits(line(["status": s, "command": ["name": "usage", "data": ["groups": g]]]), asOf: now) }
    let later = ISO8601DateFormatter().string(from: now.addingTimeInterval(9000))
    let gemini: [String: Any] = ["name": "Gemini Models", "buckets": [["id": "gemini-weekly", "window": "weekly", "remaining_fraction": 0.25, "reset_time": later], ["id": "gemini-5h", "window": "5h", "remaining_fraction": 1, "reset_time": later]]]
    func other(_ left: Any?) -> [String: Any] { ["name": "Claude and GPT models", "buckets": [["id": "3p-weekly", "window": "weekly"].merging(left == nil ? ["reset_time": later] : ["remaining_fraction": left!]) { $1 }]] }
    let u = usage([other(1), gemini])!
    check(u.weekly?.left(now) == 25 && u.weekly?.resets != nil && u.fiveHour?.left(now) == 100 && u.fiveHour?.resets == nil && u.otherInUse == nil, "both Gemini limits are read, and an unused one has no reset")
    check(usage([gemini, other(0.5)])!.otherInUse?.weekly?.left(now) == 50 && usage([gemini, other(nil)])!.other?.weekly?.left(now) == 0, "the other models have limits of their own, and a missing number with a reset means nothing is left")
    check(usage([gemini], "ERROR") == nil && usage([]) == nil && parseAntigravityLimits(Data("oops".utf8), asOf: now) == nil, "no answer isn't a limit")
    var s = Session(id: "x", provider: .antigravity, pid: 0, project: "p", title: "", detail: "", state: .needsYou, since: now, cwd: ""); s.usesOther = true
    check(usage([gemini, other(0.5)])!.of(s).weekly?.left(now) == 50 && Metrics.limitsHeight([.antigravity: u]) == NumberTile.height && Metrics.limitsHeight([.antigravity: usage([gemini, other(0.5)])!]) == NumberTile.height * 2 + Metrics.gap, "a session is checked against its own limit, which gets tiles of its own")
    check(Provider.claude.reviewer == .codex && Provider.codex.reviewer == .claude && Provider.antigravity.reviewer == .claude, "who reviews whom")
    check(Tonight.sessions(open: [], work: [Work(id: "a", provider: .antigravity, project: "p", title: "", cwd: "/p", inVSCode: false, done: [Finish(at: now, took: 90, text: "x", question: nil)], running: false)], away: [:], night: nil, now: now).isEmpty, "nights are for the tools Lineup can start")
}

let papers = Data(#"[{"from":"2027-01-18","page":"invoices","text":"Invoice 16 is due"},{"from":"2027-01-10","page":"profile","text":"Site changes aren't published"}]"#.utf8)
check(Paper.due(papers, on: "2027-01-09").isEmpty && Paper.line([]) == nil, "nothing from Paperwork before its day")
check(Paper.line(Paper.due(papers, on: "2027-01-10")) == "Site changes aren't published" && Paper.link(Paper.due(papers, on: "2027-01-10"))?.absoluteString == "paperwork://profile", "one thing Paperwork waits for")
check(Paper.line(Paper.due(papers, on: "2027-01-18")) == "Invoice 16 is due, and 1 more", "two things are still one line")
check(Paper.link([Paper(text: "3 new jobs", page: "jobs", from: "")])?.absoluteString == "paperwork://jobs", "a line about jobs opens Jobs")
check(Paper.due(nil).isEmpty && Paper.due(Data("{".utf8)).isEmpty && Paper.link([Paper(text: "x", page: "../x", from: "")])?.absoluteString == "paperwork://invoices", "a missing or odd file doesn't matter")
do {
    func at(_ h: Int) -> Date { Calendar.current.date(bySettingHour: h, minute: 5, second: 0, of: Date(timeIntervalSince1970: 1_800_000_000))! }
    let iso = ISO8601DateFormatter(), search = Paper(text: "3 applications to check", page: "jobs", from: "", title: "Time to apply", at: iso.string(from: at(22))), due = Paper(text: "Invoice 16 is due", page: "invoices", from: ""), other = Paper(text: "Follow up with Acme", page: "jobs", from: "")
    check(Paper.news([due, search, other], told: [], now: at(22)) == [search], "the end of a search comes first, and alone")
    check(Paper.news([due, search, other], told: [search.key], now: at(22)) == [due, other] && Paper.news([due, search], told: [search.key, due.key], now: at(22)).isEmpty, "then the rest together, and each only once")
    check(Paper.news([search, due], told: [], now: at(22).addingTimeInterval(4 * 3600)) == [search], "it waits until someone is back that night, and nothing else comes then")
    check(Paper.news([search, due], told: [], now: at(22).addingTimeInterval(8 * 3600)).isEmpty && Paper.news([search, due], told: [], now: at(22).addingTimeInterval(12 * 3600)) == [due], "but not until the next day")
    var next = search; next.at = iso.string(from: at(18)); check(Paper.news([next], told: [search.key], now: at(18)) == [next], "the same words from another search are new")
    check(Paper.note([search]) == ("Time to apply", "3 applications to check") && Paper.note([due]) == ("Invoice 16 is due", "Open Paperwork to finish it"), "the note of one")
    check(Paper.note([Paper(text: "2 h of new work for invoice 16", page: "invoices", from: "", detail: "Ticket Shop")]) == ("2 h of new work for invoice 16", "Ticket Shop") && Paper.note([due, other]).title == "2 things need you in Paperwork", "with what it is about, or of several")
    let own = Paper(text: "Invoice 16 isn't paid yet", page: "invoices", from: Paper.day(at(7)), detail: "Sent 20 Dec", time: iso.string(from: at(7)))
    check(Paper.due([own, due], on: Paper.day(at(7)), now: at(7).addingTimeInterval(-1)) == [due] && Paper.due([own, due], on: Paper.day(at(7)), now: at(7)) == [own, due], "a time that was chosen in Paperwork is kept to the second")
    check(Paper.news([due, own], told: [], now: at(7)) == [own] && Paper.news([own], told: [], now: at(23)) == [own], "it comes at that time, also early or late in the day")
    check(Paper.news([own], told: [], now: at(3).addingTimeInterval(3 * 86400)) == [own] && Paper.news([own], told: [own.key], now: at(12)).isEmpty, "or days later when nobody was there, and once")
    var moved = own; moved.time = iso.string(from: at(9)); check(Paper.news([moved], told: [own.key], now: at(9)) == [moved], "another time is told again")
    check(Paper.due(Data(#"[{"from":"2027-01-05","page":"invoices","text":"x","time":"2027-01-05T04:30:00Z"}]"#.utf8), on: "2027-01-05", now: iso.date(from: "2027-01-05T04:29:59Z")!).isEmpty, "read from Paperwork's file, with its time")
    check(Paper.due(Data(#"[{"at":"2026-12-31T16:32:00Z","from":"2026-12-31","page":"jobs","text":"x","title":"Time to apply"}]"#.utf8), on: "2026-12-31").first?.title == "Time to apply", "read from Paperwork's file")
}
check(Paper.day(Date(timeIntervalSince1970: 1_800_000_000)).hasPrefix("2027-01-1"), "the day of a date")

do {        // what goes on at night
    let now = Date(timeIntervalSince1970: 1_800_000_000), cal = Calendar.current, files = FileManager.default
    func at(_ h: Int, _ day: Int = 0) -> Date { cal.date(byAdding: .day, value: day, to: cal.date(bySettingHour: h, minute: 10, second: 0, of: now)!)! }
    func s(_ id: String, _ state: SessionState, _ ago: Double, _ change: (inout Session) -> Void = { _ in }) -> Session { var x = Session(id: id, pid: 1, project: id, title: "T", detail: "", state: state, since: now.addingTimeInterval(-ago * 3600), cwd: "/p/" + id); change(&x); return x }
    func w(_ id: String, _ ago: Double, running: Bool = false, cwd: String = "/p/w") -> Work { Work(id: id, provider: .codex, project: id, title: "W", cwd: cwd, inVSCode: false, done: [Finish(at: now.addingTimeInterval(-ago * 3600), took: 90, text: "x", question: nil)], running: running) }
    let open = [s("done", .finished, 2), s("busy", .working, 1), s("asks", .needsYou, 3), s("old", .idle, 30), s("away", .idle, 1) { $0.away = Away(at: now) }, s("prompt", .needsYou, 1) { $0.waiting = true }, s("tmp", .finished, 1) { $0.cwd = "/private/tmp/x" }]
    let work = [w("done", 2), w("closed", 5), w("long ago", 26), w("still", 1, running: true), w("put away", 1), w("busy", 2)]
    func ids(_ n: Night?) -> [String] { Tonight.sessions(open: open, work: work, away: ["put away": Away(at: now)], night: n, now: now).map(\.id) }
    check(ids(nil) == ["done", "asks", "closed"], "sessions that stopped within a day, also closed ones, newest first")
    check(ids(Night(at: now, tasks: [.init(id: "1", session: "asks", project: "asks", count: 1)])) == ["done", "closed"] && ids(Night(at: now.addingTimeInterval(-4 * 3600), tasks: [.init(id: "1", session: "asks", project: "asks", count: 1)])).contains("asks"), "one that was handed over comes back when it did something new")

    var o = NightOffer(session: open[2], folder: "/p/asks", left: ["Write the tests", "Update the README"], you: ["Push it"], background: "THE LOG", log: "/log.jsonl", reading: false)
    let text = Tonight.task(o, ["Write the tests"])
    check(text.contains("1. Write the tests\n") && !text.contains("README") && text.contains("only in /p/asks") && text.contains("Don't push") && text.contains("THE LOG") && text.contains("/log.jsonl") && text.contains("Claude"), "the task has only what was ticked, the rules and the log")
    check(Tonight.arguments(o, o.left, file: "F") == ["add", "--in", "/p/asks", "--with", "claude", "--title", "asks: Write the tests, and 1 more", "--file", "F", "--may", "auto", "--tonight"], "how Lineup gets it")
    o.session.provider = .codex; check(Tonight.arguments(o, [o.left[0]], file: "F").contains("careful") && Tonight.title(o, [o.left[0]]) == "asks: Write the tests", "Codex stays in its sandbox"); o.session.provider = .claude

    let lab = NSTemporaryDirectory() + "topside-night-\(getpid())"; defer { try? files.removeItem(atPath: lab) }
    func put(_ p: String, _ t: String) { let f = lab + "/" + p; try? files.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! Data(t.utf8).write(to: URL(fileURLWithPath: f)) }
    check(Tonight.lineup(lab) == nil, "without Lineup there is nothing to start")
    put("lineup", "#!/bin/sh\n[ \"$3\" = /p/asks ] || { echo \"There is no folder $3\" >&2; exit 1; }\nwhile [ $# -gt 0 ]; do [ \"$1\" = --file ] && cp \"$2\" \"$(dirname $0)/got\"; shift; done\necho '{\"id\":\"n1\",\"state\":\"waiting\"}'\n"); chmod(lab + "/lineup", 0o755); put("command-path", lab + "/lineup\n")
    func added(_ o: NightOffer) -> String { switch Tonight.add(o, ["Write the tests"], to: Tonight.lineup(lab) ?? "") { case .success(let id): return id; case .failure(let e): return e.text } }
    check(added(o) == "n1" && (try? String(contentsOfFile: lab + "/got", encoding: .utf8)) == text, "a task is handed over")
    o.folder = "/gone"; check(added(o) == "There is no folder /gone", "and what Lineup says against it is passed on"); o.folder = "/p/asks"

    let ms = Int(now.timeIntervalSince1970 * 1000)
    put("tasks/a/task.json", #"{"id":"a","title":"shop: Write the tests","state":"done","folder":"/p","text":"x","provider":"claude","worked":2460.5,"commits":2,"finished":\#(ms),"result":"**The tests are there.**\n\nDone:\n- 14 tests\n\nFor you: say which one to keep"}"#)
    put("tasks/b/task.json", #"{"id":"b","title":"api: Fix it","state":"running","folder":"/p","text":"x","provider":"codex","startedAt":\#(ms)}"#); put("inbox/c/request.json", "{}")
    var night = Night(at: at(23), tasks: [.init(id: "a", session: "1", project: "shop", count: 1), .init(id: "b", session: "2", project: "api", count: 1), .init(id: "c", session: "3", project: "docs", count: 1), .init(id: "gone", session: "4", project: "x", count: 1)])
    var jobs = Tonight.jobs(night, lab)
    check(jobs.map(\.id) == ["a", "b", "c"] && jobs.map(\.line) == ["The tests are there.", "Fix it", "Waiting"] && jobs[1].started == now && jobs[0].commits == 2, "tasks are read from Lineup, without removed ones")
    check(jobs[0].lines.map(\.text) == ["Done", "14 tests", "For you", "Say which one to keep"] && jobs[0].lines.map(\.isName) == [true, false, true, false], "the result in lines")
    check(night.morning == cal.date(bySettingHour: 8, minute: 0, second: 0, of: at(23, 1)) && Night(at: at(3), tasks: []).morning == cal.date(bySettingHour: 8, minute: 0, second: 0, of: at(3)), "the morning after, also for a start after midnight")
    check(Tonight.news(night, jobs, now: at(2, 1)) == nil && !night.isOver(at(7, 1)) && Tonight.news(night, jobs, now: at(8, 1)).map { "\($0)|\($1)|\($2)" } == "Last night: 1 done, 1 still working, 1 waiting|shop: The tests are there.|true", "in the morning it says how it went")
    jobs = [jobs[0], { var x = jobs[1]; x.state = .needsYou; x.note = "It wasn't allowed to push"; return x }()]
    check(Tonight.news(night, jobs, now: at(2, 1)).map { "\($0)|\($1)|\($2)" } == "Tonight: 1 done, 1 needs you|api: It wasn't allowed to push|false", "or sooner, once everything has ended")
    night.told = true; check(Tonight.news(night, jobs, now: at(9, 1)) == nil && !night.isOld(at(19, 1)) && night.isOld(at(21, 1)), "and only once. In the evening the list is gone")
    check((try? JSONDecoder().decode(Night.self, from: JSONEncoder().encode(night))) == night, "it is remembered")

    check(Tonight.evening(at(2), hour: 3) == nil && Tonight.evening(at(3), hour: 3) != nil && Tonight.evening(at(5), hour: 3) == Tonight.evening(at(3), hour: 3) && Tonight.evening(at(6), hour: 3) == nil && Tonight.evening(at(3), hour: nil) == nil, "it asks from the chosen hour on, for three hours")
    check(Tonight.evening(at(23), hour: 23) == Tonight.evening(at(1, 1), hour: 23) && Tonight.evening(at(23), hour: 23) != Tonight.evening(at(23, 1), hour: 23), "once an evening, across midnight")
    check(Tonight.ask([o, NightOffer(session: open[0], you: ["x"], reading: false)]).map { "\($0)|\($1)" } == "2 things can go on tonight|asks" && Tonight.ask([NightOffer(session: open[0], you: ["x"], reading: false)]) == nil, "only when something can be done without you")

    let store = SessionStore(), model = BoardModel(), rest = NightOffer(session: open[0], reading: false)
    store.offers = [o, rest]; store.offersLoaded = true
    var plan = NightPlan(store, model)
    check(plan.tasks == 0 && plan.rest == "Nothing left in done" && plan.height == NightPlan.bar + 8 + Metrics.oneLine + 3 * NightPlan.line + 7 + Metrics.oneLine, "nothing is ticked at first")
    model.choose(o, 1); plan = NightPlan(store, model); check(plan.tasks == 1 && plan.rows[0].chosen == [1], "one thing can be ticked"); model.choose(o, nil); check(NightPlan(store, model).rows[0].chosen == [0, 1], "or all of a session"); model.choose(o, nil); check(NightPlan(store, model).tasks == 0, "and nothing again")
    check(plan.picks(model).map(\.id) == [NightPlan.start, NightPlan.id(o), NightPlan.id(o, 0), NightPlan.id(o, 1)], "the arrow keys go through what can be ticked")
    var again = o; again.session.since = now; model.choose(o, 0); store.offers = [again]; check(NightPlan(store, model).tasks == 0, "a tick doesn't stay when the session went on")
    store.offers = []; check(NightPlan(store, model).height == 64 && NightPlan(store, model).rest == "No session stopped in the last day", "nothing to do")
}

do {        // commits that are only here, with repositories and a server on this disk
    let lab = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path.replacingOccurrences(of: "/var/", with: "/private/var/").replacingOccurrences(of: "/private/private", with: "/private") + "/topside-push-\(getpid())", files = FileManager.default
    defer { try? files.removeItem(atPath: lab) }
    @discardableResult func git(_ r: String, _ a: String...) -> String {
        let g = PushReader.git(lab + "/" + r, ["-c", "user.name=Asha Rao", "-c", "user.email=asha@example.com", "-c", "init.defaultBranch=main", "-c", "commit.gpgsign=false", "-c", "protocol.file.allow=always"] + a)
        return String(decoding: (g?.out ?? Data()), as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    func put(_ p: String, _ s: String) { let f = lab + "/" + p; try? files.createDirectory(atPath: (f as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! Data(s.utf8).write(to: URL(fileURLWithPath: f)) }
    func commit(_ r: String, _ m: String) { git(r, "add", "-A", "-f"); git(r, "commit", "-qm", m) }
    for d in ["server.git", "work/shop/frontend", "work/lone", "work/deep/node_modules/x", "work/.hidden/y"] { try! files.createDirectory(atPath: lab + "/" + d, withIntermediateDirectories: true) }
    git("server.git", "init", "-q", "--bare"); ["work/shop/frontend", "work/lone", "work/deep/node_modules/x", "work/.hidden/y"].forEach { git($0, "init", "-q") }
    let shop = lab + "/work/shop/frontend", r = "work/shop/frontend"
    put(r + "/a.txt", "one\n"); commit(r, "started the shop"); git(r, "remote", "add", "origin", "../../../server.git")
    check(PushReader.repos(in: [lab + "/work"]) == [lab + "/work/lone", shop], "repositories are found, without packages and hidden folders")
    check(PushReader.read(lab + "/work/lone") == nil, "one without commits is left out")
    var u = PushReader.read(shop)!
    check(u.isNew && u.commits.map(\.title) == ["started the shop"] && u.name == "shop/frontend" && u.server == "the other copy" && u.page == nil && !u.follows, "a branch that was never pushed has all its commits")
    check(Pusher.run(u) == nil && PushReader.read(shop) == nil && git(r, "rev-parse", "--abbrev-ref", "main@{u}") == "origin/main" && git("server.git", "log", "--format=%s", "main") == "started the shop", "a push sends them, and the branch follows the one over there")
    put(r + "/a.txt", "one\ntwo\n"); commit(r, "added two"); put(r + "/b.txt", "x"); u = PushReader.read(shop)!
    check(!u.isNew && u.follows && u.commits.count == 1 && u.open == 1 && u.behind == 0, "then only the new one, and a file that isn't committed")
    put(r + "/c.txt", "x\n"); commit(r, "added more"); check(Pusher.run(u) == nil && git("server.git", "log", "-1", "--format=%s", "main") == "added two" && PushReader.read(shop)?.commits.count == 1, "a commit made after the check isn't pushed with it")
    git("work", "clone", "-q", lab + "/server.git", "other"); put("work/other/d.txt", "d\n"); commit("work/other", "from elsewhere"); git("work/other", "push", "-q", "origin", "main"); u = PushReader.read(shop)!
    check(Pusher.run(u) == "the other copy has newer commits, pull them first" && git("server.git", "log", "-1", "--format=%s", "main") == "from elsewhere", "newer commits over there are never overwritten")
    git(r, "fetch", "-q"); check(PushReader.read(shop)?.behind == 1, "and are noticed once they were fetched"); git(r, "-c", "pull.rebase=false", "merge", "-q", "-m", "merged", "origin/main")
    git(r, "checkout", "-q", "-b", "feature", "--track", "origin/main"); put(r + "/e.txt", "e\n"); commit(r, "tried something"); u = PushReader.read(shop)!
    check(u.isNew && u.branch == "feature" && Pusher.arguments(u).last == u.head + ":refs/heads/feature", "a branch that follows another one is never pushed to that one")
    put(r + "/.git/hooks/pre-push", "#!/bin/sh\nexit 1\n"); chmod(shop + "/.git/hooks/pre-push", 0o755); check(Pusher.run(u) == "The project's own check before a push failed" && git("server.git", "branch") == "* main", "the project's own check still counts"); try! files.removeItem(atPath: shop + "/.git/hooks/pre-push")
    git(r, "checkout", "-q", "--detach"); check(PushReader.read(shop) == nil, "without a branch there is nothing to push"); git(r, "checkout", "-q", "feature")
    put("work/lone/a.txt", "a\n"); commit("work/lone", "kept here"); let lone = PushReader.read(lab + "/work/lone")!
    check(lone.remote == nil && lone.commits.count == 1 && Pusher.run(lone) == "There is nowhere to push to", "a project that is only on this Mac")

    // What the commits add. The made-up keys are put together here, or this file would look like it has some.
    func p(_ url: String) -> String { let x = PushReader.place(url); return "\(x.server) \(x.page?.absoluteString ?? "")" }
    check(p("git@github.com:asha/shop.git") == "GitHub https://github.com/asha/shop" && p("https://github.com/asha/shop") == "GitHub https://github.com/asha/shop" && p("git@github-work:asha/shop.git") == "GitHub https://github.com/asha/shop" && p("ssh://git@git.example.com:2222/asha/shop.git") == "git.example.com https://git.example.com/asha/shop" && p("https://asha@gitlab.com/a/b/c.git") == "GitLab https://gitlab.com/a/b/c", "where a repository is on the web")
    let word = "Hk29" + "xLq8", aws = "AK" + "IAQ7Z3M9X2B8K4T1WP", hub = "gh" + "p_a8Kd02LmZx93QwErTy71UiOpAs56DfGh40Jk", key = "-----BEGIN RSA PRIV" + "ATE KEY-----", ai = "sk-" + "ant-api03-Zk29Lm4Qx81TrWb7Yc53Nv60Hd", own = PushCheck.own(Data(#"{"phone":"+91 98765 01234","pan":"ABCDE1234F","bank":"Made-up Bank\nAccount 123456789012","address":"12 Made-up Street\nPune"}"#.utf8))
    put(r + "/src/config.ts", "// keys\nexport const a = '\(aws)'\nexport const b = 1\n"); put(r + "/.env", "PORT=3000\n"); put(r + "/.env.example", "API_KEY=your-key-here-12345\n"); commit(r, "added settings")
    put(r + "/src/config.ts", "// keys\nexport const b = 1\n"); put(r + "/notes.txt", "one\ncall 98765-01234\npan abcde1234f\nto 1234 5678 9012\nat 12 made-up street\n"); commit(r, "took the key out again")
    put(r + "/k.txt", "\(key)\nMIIEpAIBAAKCAQEA\n"); put(r + "/code.swift", "let r = \"\(key)\"\nlet token = \"\(hub)\"\nlet c = \"\(ai)\"\nlet password = \"forgot-password-page\"\nlet secret = \"q8Zt41LmXv90\"\nlet n = \"a \u{B7} b\"\n")
    put(r + "/db.py", "A = 'postgres://app:\(word)@db.fernway.net:5432/shop'\nB = 'postgres://app:\(word)@localhost/shop'\nC = 'postgres://app:${PW}@db.fernway.net/shop'\nD = 'postgres://app:\\(password)@db.fernway.net/shop'\n"); commit(r, "added more \u{B7} things\n\nCo-Authored-By: Claude <noreply@anthropic.com>")
    u = PushReader.read(shop)!; let hashes = u.commits.map(\.hash), known = PushCheck.look(shop, hashes, own: own) ?? [:], all = PushCheck.sum(hashes, known)
    func at(_ w: String) -> [String] { all.filter { $0.what == w }.map { "\(($0.file as NSString).lastPathComponent):\($0.line ?? 0)" } }
    check(Set(known.keys) == Set(hashes) && at("An AWS key") == ["config.ts:2"], "a key that was taken out again is still in the commits")
    check(at("A private key") == ["k.txt:1"] && at("A GitHub token") == ["code.swift:2"] && at("An AI service key") == ["code.swift:3"], "keys and tokens are found at their line, and a search for one isn't")
    check(at("A database address with its password") == ["db.py:1"], "a password in an address, but not on this Mac or from a setting")
    check(at("A private file") == [".env:0"], "a file with passwords, but not its example")
    check(at("Your phone number") == ["notes.txt:2"] && at("Your PAN") == ["notes.txt:3"] && at("Your bank account number") == ["notes.txt:4"] && at("Your address") == ["notes.txt:5"], "your own details, however they are written")
    check(at("Something like a password") == ["code.swift:5"] && all.last?.level == .style && Set(all.filter { $0.level == .style }.map(\.text)) == ["Middle dots between words, in 2 places", "An AI tool is named as author"], "things worth a look come after that")
    check(all.allSatisfy { !$0.text.contains("AKIA") && !$0.text.contains("98765") } && all.first?.level == .stop && all.first { $0.what == "An AWS key" }?.text == "An AWS key in config.ts:2" && all.first { $0.what == "A private file" }?.text == "A private file, .env", "it says what and where, never the key itself")
    git(r, "checkout", "-q", "-b", "side", "HEAD~3"); put(r + "/e.txt", "side\n"); commit(r, "changed it here"); git(r, "checkout", "-q", "feature"); put(r + "/e.txt", "main\n"); commit(r, "and there"); git(r, "merge", "-q", "side"); put(r + "/e.txt", "both\nk = '\(aws)'\n"); commit(r, "joined")
    let merge = git(r, "rev-parse", "HEAD"); check(PushCheck.look(shop, [merge], own: [])?[merge]?.map(\.text) == ["An AWS key in e.txt:2"], "also when it was added while joining two branches")
    check(PushCheck.look(shop, ["0000000000000000000000000000000000000001"], own: []) == nil, "commits that can't be read don't count as checked")
    _ = files.createFile(atPath: shop + "/big.bin", contents: nil); truncate(shop + "/big.bin", 60_000_000); commit(r, "added a big file"); let big = git(r, "rev-parse", "HEAD")
    check(PushCheck.look(shop, [big], own: [])?[big] == [PushFinding(what: "60 MB", file: "big.bin", commit: big, level: .look)], "a big file")
    check(Pusher.why("remote: error: GH013: Repository rule violations found", "GitHub") == "GitHub found a key or password in the commits" && Pusher.why("git@github.com: Permission denied (publickey).", "GitHub") == "GitHub didn't accept the login" && Pusher.why("ssh: Could not resolve hostname github.com", "GitHub") == "No connection to GitHub" && Pusher.why("remote: error: GH006: Protected branch update failed", "GitHub") == "This branch is protected on GitHub" && Pusher.why("odd", "GitHub") == "The push didn't work, try it in Terminal", "what went wrong, in plain words")
    func one(_ n: String, _ days: Double) -> Unpushed { Unpushed(root: "/" + n, name: n, branch: "main", remote: "origin", commits: [.init(hash: n, title: n, at: Date().addingTimeInterval(-days * 86400))]) }
    let many = (1...7).map { one("p\($0)", Double($0)) } + [one("old", 60)], few = PushPlan(many, pushed: [], states: [:], opened: []), more = PushPlan(many, pushed: [], states: [:], opened: [PushPlan.more, "g:/p1"])
    check(few.rows.count == 5 && few.folded == 3 && few.height == Metrics.header + 6 * Metrics.oneLine && more.rows.count == 8 && more.height == Metrics.header + 8 * Metrics.oneLine + PushPlan.line + 8 + Metrics.oneLine, "many projects fit, the rest behind one line")
    check(PushPlan([], pushed: [], states: [:], opened: []).height == 0, "and nothing takes no room")
}

check(estimate(elapsed: 10, past: [1, 2, 3]) == nil, "no estimate from too little history")
check(estimate(elapsed: 60, past: [10, 20, 100, 160, 400, 500]) == .left(40, 440), "estimate uses only longer runs")
check(rangeText(130, 1500) == "2 to 25m left" && rangeText(540, 7300) == "9m to 2h left" && rangeText(20, 300) == "up to 5m left"
      && rangeText(5, 50) == "under 1m left" && rangeText(130, 170) == "about 2m left", "range wording")

func result(_ use: String, _ r: [String: Any]) -> Data {
    line(["type": "user", "timestamp": "2026-12-29T10:20:00.000Z", "toolUseResult": r, "message": ["content": [["type": "tool_result", "tool_use_id": use]]]])
}
func note(_ id: String, _ extra: String) -> Data {
    line(["type": "queue-operation", "operation": "enqueue", "timestamp": "2026-12-29T10:30:00.000Z", "content": "<task-notification>\n<task-id>\(id)</task-id>\n\(extra)</task-notification>"])
}
var g = Transcript()
g.feed(says(["type": "tool_use", "id": "u1", "name": "Bash", "input": ["description": "Rebuild the app"]]))
g.feed(result("u1", ["backgroundTaskId": "b1"])); g.feed(result("u2", ["status": "async_launched", "agentId": "a1", "description": "Web part"]))
check(g.background["b1"]?.name == "Rebuild the app" && g.background["a1"]?.name == "Web part", "background work is noticed")
g.feed(note("b1", "<event>halfway</event>")); check(g.background["b1"] != nil, "a progress note doesn't end it")
g.feed(note("b1", "<status>completed</status>")); check(g.background["b1"] == nil, "a status ends it")
g.feed(result("u3", ["task_id": "a1", "message": "stopped"])); check(g.background.isEmpty, "stopping a task ends it")
g.feed(result("u4", ["success": true, "message": "Resuming agent a1", "resumedAgentId": "a1"])); check(g.background["a1"]?.name == "Web part", "an agent sent back to work counts again")
g.feed(note("a1", "<status>completed</status>\n<summary>Agent \"Web part\" is waiting on its own background work</summary>")); check(g.background["a1"] != nil, "an agent waiting on its own work isn't done")
func queue(_ op: String) -> Data { line(["type": "queue-operation", "operation": op, "content": "<agent-message from=\"a1\">\n[Subagent hand-back] The report"]) }
g.feed(queue("enqueue")); check(g.background.isEmpty, "an agent's report ends it")
g.feed(result("u5", ["resumedAgentId": "a1"])); g.feed(queue("remove")); check(g.background["a1"] != nil, "a late copy of an old report is ignored")
var pr = Transcript(); pr.feed(line(["type": "user", "isMeta": true, "timestamp": "2026-12-29T10:30:00.000Z", "origin": ["kind": "peer"], "message": ["content": "<agent-message from=\"a1\">"]]))
check(pr.runStart != nil, "an agent's report starts a run")
check(estimate(elapsed: 500, past: [10, 20, 100, 160, 400]) == .overdue, "longer than nearly every past run")
check(closingQuestion("Done.\n\nIt works. Want me to **push** it?") == "Want me to push it?", "closing question is extracted")
check(closingQuestion("Why?\n\nBecause.") == nil, "a question in the middle is ignored")
check(firstLine("Written for: the team.\n\n**Done.** All set.") == "Done. All set.", "the audience line is skipped")
check(shortTime(59) == "59s" && shortTime(3599) == "59m" && shortTime(90000) == "1d", "short times")

let now = Date(), start = now.addingTimeInterval(-120)
func state(_ s: String, _ tr: Transcript?, _ a: Alerts = Alerts(), since: Date = start, write: Date? = nil) -> SessionState {
    classify(status: s, since: since, now: now, transcript: tr, lastWrite: write, alerts: a, pool: []).0
}
var asked = Transcript(); asked.reply = "All set. Push it?"
var done = Transcript(); done.reply = "All set."
check(state("busy", nil) == .working, "busy is working")
check(state("waiting", nil) == .needsYou, "waiting needs you")
check(state("idle", asked) == .needsYou, "a closing question needs you")
check(state("idle", done) == .finished, "a recent stop is finished")
check(state("idle", done, since: now.addingTimeInterval(-7200)) == .idle, "an old stop is idle")
check(state("idle", asked, since: now.addingTimeInterval(-200000)) == .idle, "an old question is idle")
var few = Transcript(); few.runs = [5, 5, 5, 5, 5, 900]
check(classify(status: "busy", since: start, now: now, transcript: few, lastWrite: nil, alerts: Alerts(), pool: few.runs + [200, 300, 400, 500, 600]).2 != .overdue, "a few short runs don't make this one long")
let task = BackgroundTask(started: start, name: "Rebuild")
check(classify(status: "idle", since: start, now: now, transcript: done, lastWrite: nil, alerts: Alerts(), pool: [], background: [task]).0 == .working, "background work counts as working")
var old = Transcript(); old.background = ["x": BackgroundTask(started: now.addingTimeInterval(-20000), name: "server"), "y": task]
check(helpers(old, since: .distantPast, now: now).count == 1 && helpers(old, since: now, now: now).isEmpty, "old servers and dead tasks are left out")
let ping = Alerts(attention: now.addingTimeInterval(-30))
check(state("busy", nil, ping, write: now.addingTimeInterval(-31)) == .needsYou, "permission prompt needs you")
check(state("busy", nil, ping, write: now) == .working, "it clears once the session moves on")
check(state("idle", done, Alerts(error: start)) == .needsYou, "an error needs you")

func lim(_ used: Double, _ left: Double, _ w: Double = 18000) -> Limit { Limit(used: used, resets: now.addingTimeInterval(left), window: w) }
check(lim(16.2, 7000).left(now) == 83 && lim(75, 7000).left(now) == 25 && lim(90, -5).left(now) == 100, "percent left, full after a reset")
check(lim(20, 9000).runsOut(now) == nil, "20% used halfway lasts until the reset")
check(abs((lim(80, 9000).runsOut(now) ?? now).timeIntervalSince(now) - 2250) < 1, "80% used halfway runs out early")
check(lim(5, 17500).runsOut(now) == nil, "no forecast at the start of a window")
let saved = parseLimits(["cachedUsageUtilization": ["fetchedAtMs": 1000.0, "utilization": ["five_hour": ["utilization": 9, "utilization_precise": 8.7, "resets_at": "2026-12-29T19:20:00+00:00"], "seven_day": ["utilization": 75, "utilization_precise": NSNull(), "resets_at": NSNull()]]]])
check(saved?.fiveHour?.used == 8.7 && saved?.fiveHour?.resets != nil && saved?.weekly?.used == 75 && saved?.weekly?.resets == nil, "saved limits are read")
check(parseLimits([:]) == nil && longTime(7080) == "1h 58m" && longTime(273600) == "3d 4h" && longTime(3600) == "1h", "no saved limits, long times")

func ev(_ p: [String: Any], _ type: String = "event_msg") -> Data {
    let body = String(decoding: try! JSONSerialization.data(withJSONObject: p), as: UTF8.self)
    return Data("{\"timestamp\":\"2026-12-29T15:00:00.000Z\",\"type\":\"\(type)\",\"payload\":{\"type\":\"\(p["type"]!)\",\(body.dropFirst())}".utf8)
}
var c = CodexLog()
c.feed(ev(["type": "task_started", "started_at": 1000]), history: true)
check(c.busySince == Date(timeIntervalSince1970: 1000), "Codex: a started task is running, even in old lines")
c.feed(ev(["type": "agent_message", "message": "Checking the **layout**.\nMore."]), history: false)
check(c.facts.activity == "Checking the layout.", "Codex: activity comes from its progress note")
c.feed(ev(["type": "item_completed", "item": ["type": "AgentMessage", "content": [["type": "Text", "text": "Now the **tests**."]], "phase": "commentary"]]), history: false)
check(c.facts.activity == "Now the tests.", "Codex: also from newer versions, which write it as an item")
c.feed(ev(["type": "function_call", "name": "request_user_input", "call_id": "k", "arguments": "{\"questions\":[{\"question\":\"Which color?\"}]}"], "response_item"), history: false)
check(c.facts.openQuestion?.text == "Which color?", "Codex: a question is noticed")
c.feed(ev(["type": "function_call_output", "call_id": "k"], "response_item"), history: false)
check(c.facts.openQuestion == nil, "Codex: an answer clears it")
c.feed(ev(["type": "task_complete", "completed_at": 1300, "duration_ms": 300000, "last_agent_message": "Done. Push it?"]), history: false)
check(c.busySince == nil && c.ended == Date(timeIntervalSince1970: 1300) && c.facts.runs == [300] && c.facts.reply == "Done. Push it?", "Codex: a finished task is recorded")
c.feed(ev(["type": "task_started", "started_at": 1400]), history: false)
c.feed(ev(["type": "task_complete", "completed_at": 1500, "duration_ms": 100000, "error": ["codex_error_info": "usage_limit_exceeded"]]), history: false)
check(c.stopped == "Ran out of Codex usage before finishing" && c.facts.runs == [300], "Codex: running out of usage is noticed and not counted as a run")
check(classify(status: "idle", since: start, now: now, transcript: c.facts, lastWrite: nil, alerts: Alerts(), pool: [], stopped: c.stopped).0 == .needsYou, "Codex: a stopped task needs you")
let cx = parseCodexLimits(["limit_id": "codex", "primary": ["used_percent": 99.0, "window_minutes": 300, "resets_at": 5], "secondary": ["used_percent": 22.0, "window_minutes": 10080, "resets_at": 9]], asOf: now)
let live = parseCodexLimits(["limitId": "codex", "primary": ["usedPercent": 99, "windowDurationMins": 300, "resetsAt": 5], "secondary": ["usedPercent": 22, "windowDurationMins": 10080, "resetsAt": 9]], asOf: now)
check(cx != nil && cx == live && cx?.fiveHour?.used == 99 && cx?.weekly?.window == 604800, "Codex: both spellings of the limits are read")
check(parseCodexLimits(["limit_id": "premium", "primary": NSNull()], asOf: now) == nil, "Codex: other limit records are ignored")

t.feed(user("go", "30:00"))
t.feed(line(["type": "assistant", "isApiErrorMessage": true, "error": "rate_limit", "message": ["content": [["type": "text", "text": "You've hit your limit"]]]]), history: true)
check(t.outOfUsage && t.runStart == nil, "Claude: running out of usage ends the run")
let before = t.runs.count
t.feed(user("continue", "40:00")); t.feed(stop("41:00"))
check(!t.outOfUsage && t.runs.count == before + 1 && t.runs.last == 60, "Claude: continuing clears it and starts a new run")

let stopAt = now.addingTimeInterval(-3600)
func lims(_ used: Double, _ resetsIn: Double, asOf: Double = -10, week: Double = 40) -> Limits {
    Limits(fiveHour: lim(used, resetsIn), weekly: lim(week, 200000, 604800), asOf: now.addingTimeInterval(asOf))
}
check(!usageIsBack(lims(100, 5000), since: stopAt, sawEmpty: true, now: now), "not back while a limit is used up")
check(usageIsBack(lims(0, 17900), since: stopAt, sawEmpty: false, now: now), "back when a new window has started since the stop")
check(!usageIsBack(lims(60, 5000), since: stopAt, sawEmpty: false, now: now), "not back only because some usage is left in the same window")
check(usageIsBack(lims(60, 5000), since: stopAt, sawEmpty: true, now: now), "back when it was seen empty and now isn't")
check(!usageIsBack(lims(0, 17900, asOf: -4000), since: stopAt, sawEmpty: true, now: now), "old numbers don't count")
check(!usageIsBack(lims(100, -5), since: stopAt, sawEmpty: true, now: now), "a passed reset time must be confirmed first")
check(!usageIsBack(lims(0, 17900, week: 100), since: stopAt, sawEmpty: true, now: now), "not back while the weekly limit is used up")

var m = Transcript()
m.feed(says(["type": "tool_use", "id": "m1", "name": "Monitor", "input": ["description": "Watch the build"]]))
m.feed(result("m1", ["taskId": "w1", "persistent": false, "timeoutMs": 1800000]))
let at = m.background["w1"]?.started ?? now
check(m.background["w1"]?.kind == .monitor && helpers(m, since: .distantPast, now: at.addingTimeInterval(1700)).count == 1
      && helpers(m, since: .distantPast, now: at.addingTimeInterval(1900)).isEmpty, "a monitor counts until it gives up")
m.feed(result("m2", ["taskId": "w2", "persistent": true, "timeoutMs": 300000])); check(m.background["w2"] == nil, "a monitor that never ends is left out")
let call = try! JSONSerialization.data(withJSONObject: ["type": "assistant", "timestamp": "2026-12-29T10:20:00.000Z", "message": ["content": [["type": "tool_use", "id": "f1", "name": "Agent", "input": ["description": "Fetch docs"]]]]], options: [.withoutEscapingSlashes])
m.feed(call); check(m.agentCalls["f1"]?.name == "Fetch docs", "an agent Claude waits on directly is noticed")
m.feed(result("f1", ["status": "completed", "agentId": "z"])); check(m.agentCalls.isEmpty && m.background["z"] == nil, "and cleared when it answers")
check(waitingText([BackgroundTask(kind: .agent, started: now, name: ""), BackgroundTask(kind: .agent, started: now, name: ""), task]) == "Waiting for 2 agents and 1 command", "waiting text")

func ses(_ st: SessionState, ended: Bool = true, interrupted: Bool = false) -> Session {
    Session(id: "s", pid: 0, project: "p", title: "", detail: "", state: st, since: now, cwd: "", ended: ended, interrupted: interrupted)
}
func watch(_ steps: [(Double, Session)]) -> Int { var w = DoneWatch(); return steps.map { w.update([$0.1], now: now.addingTimeInterval($0.0)).count }.reduce(0, +) }
let on = ses(.working, ended: false)
check(watch([(0, on), (90, ses(.finished)), (92, ses(.finished)), (97, ses(.finished)), (110, ses(.finished))]) == 1, "a finished session is reported once")
check(watch([(0, on), (30, ses(.finished)), (40, ses(.finished))]) == 0, "a short run is not reported")
check(watch([(0, on), (90, ses(.finished)), (92, on), (200, ses(.needsYou)), (207, ses(.needsYou))]) == 1, "a short gap between steps is not reported")
check(watch([(0, on), (90, ses(.finished, interrupted: true)), (100, ses(.finished, interrupted: true))]) == 0, "stopping it by hand is not reported")
check(watch([(0, on), (90, ses(.needsYou, ended: false)), (100, ses(.needsYou, ended: false))]) == 0, "a permission prompt is not the end")
check(watch([(0, ses(.finished)), (10, ses(.finished))]) == 0, "sessions that were already done are not reported")

// Servers
func l(_ pid: Int32, _ parent: Int32, _ port: Int, _ path: String, _ args: [String], _ cwd: String) -> Listener { Listener(pid: pid, parent: parent, port: port, started: now, path: path, args: args, cwd: cwd) }
let py = "/opt/homebrew/Python.app/Contents/MacOS/Python"
let raw = [l(10, 1, 8000, py, [py, "/h/web/.venv/bin/uvicorn", "app:app", "--reload"], "/h/web/backend"), l(11, 10, 8000, py, [py, "-c", "spawn"], "/h/web/backend"),
           l(20, 1, 8000, py, [py, "-m", "hub.main"], "/h/hub"), l(30, 5, 3000, "/usr/local/bin/node", ["next-server (v16)"], "/h/web/site"),
           l(40, 1, 8123, py, [py, "-I", "serve.py", "/h/mocks/live"], "/private/tmp/x"), l(50, 1, 4040, "/opt/homebrew/bin/ngrok", ["ngrok", "http", "127.0.0.1:8123", "--log=stdout"], "/h/mocks"),
           l(60, 1, 5432, "/opt/homebrew/bin/postgres", ["postgres", "-D", "/x"], "/opt/homebrew/var"), l(70, 1, 5000, "/System/Library/AirPlay", ["AirPlay"], "/"),
           l(80, 1, 9000, "/h/.vscode/extensions/x/claude", ["claude"], "/h/web"), l(90, 1, 3000, "/usr/bin/ssh", ["ssh: /h/.colima/_lima/colima/ssh.sock [mux]"], "/h/web")]
let dockerText = "web-api-1\t127.0.0.1:3000->3000/tcp, 8000/tcp\tUp 2 hours (healthy)\tweb-stack\nweb-db-1\t0.0.0.0:5433->5432/tcp, [::]:5433->5432/tcp\tUp 9 days\tweb-stack\nlone\t\tUp About a minute\t\n"
let boxes = containers(dockerText, now: now), found = markClashes(group(raw, home: "/h") { $0.hasPrefix("/h/web") ? "/h/web" : $0.hasPrefix("/h/mocks") ? "/h/mocks" : $0 } + boxes)
func server(_ id: String) -> Server? { found.first { $0.id == id } }
check(Set(found.map(\.id)) == ["p10", "p20", "p30", "p40", "p50", "p60", "cweb-stack", "clone"], "apps, coding tools and container plumbing are left out")
check(server("p10")?.pids == [10, 11] && server("p10")?.name == "web" && server("p10")?.detail == "backend, uvicorn", "a helper is joined with its parent")
check(server("p20")?.detail == "hub.main" && server("p30")?.detail == "site, next-server" && server("p40")?.name == "mocks", "names come from the folder and the program")
check(server("p50")?.isPublic == true && server("p50")?.detail == "Port 8123 is open to the internet" && found.first?.id == "p50", "a tunnel says what it opens, and comes first")
check(server("p60")?.canStop == false && server("p60")?.web.isEmpty == true, "databases can't be stopped or opened")
check(server("p10")?.clashes == [8000: "hub"] && server("p30")?.clashes == [3000: "web-stack containers"] && server("p40")?.clashes.isEmpty == true, "shared ports are noticed")
let stack = server("cweb-stack")
check(stack?.ports == [3000, 5433] && stack?.web == [3000] && stack?.containers.count == 2 && now.timeIntervalSince(stack?.since ?? now) == 9 * 86400, "containers are grouped by project")
var busy = Server(id: "x", name: "workers", detail: "", ports: [], since: now)
func shows(_ ports: [Int]) -> [[Int]] { busy.web = Set(ports); return [busy.firstPorts, busy.morePorts] }
check(shows([]) == [[], []] && shows([80, 443, 8000, 3000]) == [[80, 443, 3000, 8000], []], "up to four ports are all on the row")
check(shows(Array(1...14)) == [[1, 2, 3], Array(4...14)] && shows(Array(1...5)) == [[1, 2, 3], [4, 5]], "more ports than that leave room for the name")
check([0, 2, 12, 13].map { ServerRow.height(Array(0..<$0)) } == [0, 30, 30, 54], "the other ports wrap under the row")

// Disk
let gb = 1e9
check([30, 19, 7].map { Disk(free: $0 * gb, total: 494 * gb).level } == [0, 1, 2], "disk levels")
var told = 0, rang: [Double] = []
for free in [30.0, 19, 18, 21, 19, 7, 9, 7, 30, 19] { let r = diskAlert(Disk(free: free * gb, total: 494 * gb), told: told); told = r.told; if r.alert { rang.append(free) } }
check(rang == [19, 7, 19], "each level alerts once until there is clearly more room")
let du = "4000000\t/h/P/big/one\n9000000\t/h/P/big\n5000000\t/h/P/solo\n100\t/h/P/small\n20000000\t/h/P\n"
check(biggest(du, root: "/h/P").sorted { $0.bytes > $1.bytes }.map(\.name) == ["solo", "big/one"], "a folder gives way to its big subfolders")

// Network
typealias Count = SpeedMeter.Count
var meter = SpeedMeter(); let net = Date(timeIntervalSince1970: 1_000_000)
func after(_ s: Double, _ c: [String: Count]) -> Speed? { meter.add(c, at: net.addingTimeInterval(s)); return meter.speed }
check(after(0, ["en0": Count(down: 1000, up: 500)]) == nil && after(2, ["en0": Count(down: 2_001_000, up: 250_500)]) == Speed(down: 8e6, up: 1e6), "speed is bytes since the last look")
check(after(2.4, ["en0": Count(down: 9_001_000, up: 250_500)]) == Speed(down: 8e6, up: 1e6) && after(4, ["en0": Count(down: 2_001_000, up: 250_500)]) == Speed(down: 0, up: 0), "a look right after the last one is skipped")
check(after(6, ["en0": Count(down: 2_251_000, up: 250_500), "en7": Count(down: 5_000_000_000, up: 9)]) == Speed(down: 1e6, up: 0) && after(8, ["en7": Count(down: 5_000_250_000, up: 9)]) == Speed(down: 1e6, up: 0), "plugging in or pulling a cable makes no spike")
check(after(10, ["en7": Count(down: 100, up: 9)]) == Speed(down: 0, up: 0) && after(500, ["en7": Count(down: 900_000_000, up: 0)]) == nil, "nor does a counter that starts over, or sleep")
check([0, 340e3, 999.6e3, 9.4e6, 93.4e6, 999.4e6, 2.5e9].map { "\(speedText($0).0) \(speedText($0).1)" } == ["0 Kbps", "340 Kbps", "1.0 Mbps", "9.4 Mbps", "93 Mbps", "999 Mbps", "2.5 Gbps"], "speeds are short")
_ = after(600, ["en0": Count(down: 4_294_867_296, up: 0)])
check(after(602, ["en0": Count(down: 150_000, up: 0)]) == Speed(down: 1e6, up: 0), "the counters going back to 0 every 4 GB doesn't show")
let tested = SpeedTest(#"{"dl_throughput":92872352,"ul_throughput":100441936,"base_rtt":36.2}"#, at: net)
check(tested == SpeedTest(down: 92872352, up: 100441936, at: net) && SpeedTest("", at: net) == nil && SpeedTest(#"{"dl_throughput":0,"ul_throughput":0}"#, at: net) == nil, "a speed test without a result is no result")
check(SpeedMeter.counts().keys.contains { $0.hasPrefix("en") } && !SpeedMeter.counts().keys.contains { $0.hasPrefix("lo") || $0.hasPrefix("utun") }, "it reads this Mac's connections")

// Days
var cal = Calendar(identifier: .gregorian); cal.timeZone = TimeZone(identifier: "Asia/Kolkata")!
func ist(_ d: Int, _ h: Int) -> Date { cal.date(from: DateComponents(year: 2026, month: 12, day: d, hour: h))! }
check(dayStart(ist(30, 2), cal) == ist(29, 5) && dayStart(ist(30, 6), cal) == ist(30, 5), "a day ends at 5 in the morning")
func fin(_ h: Int, _ took: Double, _ text: String, _ q: String? = nil) -> Finish { Finish(at: ist(29, h), took: took, text: text, question: q) }
func wk(_ id: String, _ p: String, _ d: [Finish], running: Bool = false) -> Work { Work(id: id, provider: .claude, project: p, title: "", cwd: "", inVSCode: true, done: d, running: running) }
let works = [wk("1", "a", [fin(4, 900, "old"), fin(9, 600, "one"), fin(10, 20, "quick"), fin(11, 300, "two", "Push it?")]), wk("2", "b", [fin(12, 30, "short only")]), wk("3", "a", [fin(13, 5000, "three", "Go on?")], running: true)]
let days = projectDays(works, from: ist(29, 5), to: ist(30, 5))
check(days.map(\.name) == ["a", "b"] && days[0].done.map(\.text) == ["three", "two", "one"] && days[0].total == 5920, "a day lists what each project finished")
check(days[1].done.map(\.text) == ["short only"], "a short run shows when there is nothing else")
check(waitingOnYou(works, open: []).map(\.id) == ["1"] && waitingOnYou(works, open: [])[0].detail == "Push it?", "a question without an answer waits on you")

// Snooze and remove
do {
    let quiz = Date(timeIntervalSince1970: 1_798_600_000), hour = 3600.0
    func needs(_ since: Double, _ change: (inout Session) -> Void = { _ in }) -> Session {
        var s = Session(id: "n", pid: 0, project: "p", title: "", detail: "Push it?", state: .needsYou, since: quiz.addingTimeInterval(since), cwd: ""); change(&s); return s
    }
    let removed = Away(at: quiz), nap = Away(at: quiz, until: quiz.addingTimeInterval(3 * hour))
    func shown(_ a: Away, _ s: Session, _ after: Double, newest: Double? = nil) -> Session? { a.applied(to: s, newest: newest.map { quiz.addingTimeInterval($0) }, now: quiz.addingTimeInterval(after)) }
    check(shown(removed, needs(-60), 60)?.state == .idle && shown(removed, needs(-60), 60)?.away == removed, "a removed session is with the idle ones")
    check(shown(removed, needs(500), 600) == nil && shown(removed, needs(-60) { $0.state = .working }, 60) == nil, "it is back when it does something new")
    check(shown(removed, needs(500) { $0.asked = quiz.addingTimeInterval(-60) }, 600)?.state == .idle, "opening it again is nothing new")
    check(shown(removed, needs(-60) { $0.asked = quiz.addingTimeInterval(30) }, 60) == nil && shown(removed, needs(-60), 60, newest: 30) == nil, "a new prompt in the same run is")
    check(shown(removed, needs(-60) { $0.state = .idle }, 90000).map { $0.away == nil } == true, "after a day there is nothing left to put back")
    check(shown(nap, needs(-60), 2 * hour)?.away?.until == nap.until && shown(nap, needs(-60), 4 * hour).map { $0.state == .needsYou && $0.away == nil } == true, "a snoozed one is back when the time is over")
    let long = Away(at: quiz, until: quiz.addingTimeInterval(30 * hour)), stale = needs(-60) { $0.state = .idle }
    check(shown(long, stale, 29 * hour)?.away != nil && shown(long, stale, 31 * hour)?.state == .needsYou && shown(long, stale, 55 * hour) == nil, "also when the question is over a day old by then, for a day")
    check([ist(29, 1), ist(29, 4), ist(28, 14)].allSatisfy { Snooze.tomorrow.end($0, cal) == ist(29, 9) } && Snooze.tomorrow.end(ist(29, 6), cal) == ist(30, 9) && Snooze.hours.end(quiz) == nap.until, "tomorrow is the next morning, also late at night")
    let shelf = SessionStore(sessions: [needs(-60), needs(-90) { $0.id = "m"; $0.ask = Ask(["session_id": "m", "tool_name": "Bash", "tool_input": ["command": "ls"]], id: 1, at: quiz.addingTimeInterval(-90)) }])
    let clock = Date()
    shelf.putAway(shelf.sessions[0], now: clock); check(shelf.count(.needsYou) == 1 && shelf.sessions.last?.id == "n", "removing one leaves the other")
    shelf.bringBack(shelf.sessions.last!); check(shelf.count(.needsYou) == 2 && shelf.away.isEmpty, "and it can be put back")
    shelf.putAway(shelf.sessions[0], until: clock.addingTimeInterval(hour), now: clock)
    check(shelf.takeOver(now: clock.addingTimeInterval(60)).isEmpty, "no note while it is snoozed")
    shelf.putAway(shelf.sessions.first { $0.id == "m" }!, until: clock.addingTimeInterval(-1), now: clock)
    check(shelf.takeOver(now: clock).map(\.id) == ["m"] && shelf.takeOver(now: clock).isEmpty, "one note when it is over")
    let name = "topside-tests-\(ProcessInfo.processInfo.processIdentifier)", kept = UserDefaults(suiteName: name)!
    func again() -> SessionStore { let s = SessionStore(sessions: [needs(-60)]); s.awayIn = kept; return s }
    again().putAway(needs(-60), until: clock.addingTimeInterval(hour), now: clock); let later = again()
    check(later.away["n"]?.until == clock.addingTimeInterval(hour), "a snooze is still there after a restart")
    later.bringBack(needs(-60)); check(again().away.isEmpty, "and gone once it was put back"); kept.removePersistentDomain(forName: name)
    check(waitingOnYou(works, open: [], away: ["1": Away(at: ist(30, 12))], now: ist(30, 13)).isEmpty && waitingOnYou(works, open: [], away: ["1": Away(at: ist(28, 0))]).count == 1
          && waitingOnYou(works, open: [], away: ["1": Away(at: ist(30, 12), until: ist(30, 13))], now: ist(30, 14)).count == 1, "the Summary leaves them out too")
    var mv = Transcript(); mv.feed(user("go", "00:00"), history: true); let went = mv.moved; mv.feed(stop("05:00"), history: true)
    check(went != nil && mv.moved == mv.stoppedAt && mv.moved != went, "a session remembers when it last did something")
}

func at(_ s: Int) -> String { "2026-12-29T10:\(String(format: "%02d", s / 60)):\(String(format: "%02d", s % 60)).000Z" }
func says(_ s: Int, _ text: String) -> Data { line(["type": "assistant", "timestamp": at(s), "message": ["content": [["type": "text", "text": text]]]]) }
func stop(_ s: Int) -> Data { line(["type": "system", "subtype": "stop_hook_summary", "timestamp": at(s)]) }
func ask(_ s: Int, _ text: String) -> Data { line(["type": "user", "timestamp": at(s), "message": ["content": text]]) }
var dl = DayLog()
[ask(0, "build it"), line(["type": "user", "timestamp": at(5), "message": ["content": [["type": "tool_result", "tool_use_id": "x"]]], "toolUseResult": ["status": "async_launched", "agentId": "a9", "description": "Part"]]),
 says(10, "Waiting for the agent."), stop(11), line(["type": "queue-operation", "operation": "enqueue", "timestamp": at(200), "content": "<agent-message from=\"a9\">\n[Subagent hand-back] ok"]),
 line(["type": "user", "isMeta": true, "timestamp": at(201), "origin": ["kind": "peer"], "message": ["content": "report"]]), says(240, "**Built it.**\nWant me to push?"), stop(241),
 ask(300, "no"), ask(310, "[Request interrupted by user]"), ask(400, "thanks"), says(402, "Sure."), stop(403)].forEach { dl.feed($0, history: false) }
check(dl.done.map(\.text) == ["Built it.", "Sure."] && dl.done.map(\.took) == [241, 3] && dl.done[0].question == "Want me to push?", "waiting for an agent is part of the same run")
let big = FileManager.default.temporaryDirectory.appendingPathComponent("sb-\(ProcessInfo.processInfo.processIdentifier).jsonl")
let start0 = ist(29, 5), filler = String(repeating: "x", count: 3000)
try! Data((0..<4000).map { i in "{\"timestamp\":\"\(ISO8601DateFormatter().string(from: start0.addingTimeInterval(Double(i))).dropLast()).000Z\",\"n\":\(i),\"t\":\"\(filler)\"}\n" }.joined().utf8).write(to: big)
let cut = position(of: start0.addingTimeInterval(3000), in: big.path), hb = try! FileHandle(forReadingFrom: big)
try! hb.seek(toOffset: cut)
let firstN = (try! JSONSerialization.jsonObject(with: hb.read(upToCount: 4000)!.split(separator: 10)[0]) as! [String: Any])["n"] as! Int
check(firstN < 3000 && firstN > 2300, "a long file is read from just before the day starts")
try? FileManager.default.removeItem(at: big)

let sid = "06e4eca8-65e4-4e55-8e2f-e4dc49676325"
let log = "2026-12-29 22:00:00 INFO  [notification] no alert for \(sid) (attention): muted\n2026-12-29 22:01:00 INFO  [stop-failure] no alert for \(sid) (error): muted\n2026-12-29 22:02:00 INFO  [stop] no alert for \(sid) (done): muted"
let al = parseAlerts(log)[sid]
check(al?.attention != nil && al?.error != nil && al!.error! > al!.attention!, "alerts are read from the log")
// Prompts that can be answered from the board.
func ask(_ tool: String, _ input: [String: Any]) -> Ask? { Ask(["session_id": "s", "tool_name": tool, "tool_input": input], id: 1) }
func object(_ d: Data) -> [String: Any] { (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] ?? [:] }
let run = ask("Bash", ["command": "git push\nls", "description": "Push it"])!
check(run.title == "Wants to run a command" && run.note == "Push it" && run.lines == ["git push", "ls"] && !run.tooLong, "a command is shown in full")
check(ask("Bash", ["command": "ls", "dangerouslyDisableSandbox": true])!.title.hasSuffix("outside the sandbox"), "leaving the sandbox is mentioned")
check(ask("Bash", ["command": String(repeating: "x\n", count: 40)])!.tooLong && ask("Bash", ["command": String(repeating: "x\n", count: 40)])!.lines.count == Ask.most, "a long command can't be allowed from here")
check(ask("Bash", ["command": "ls \u{202E}abc"])!.tooLong && ask("Bash", ["command": "ls\u{1B}[8m"])!.tooLong && ask("Bash", ["command": ""])!.tooLong, "nor one with hidden characters, nor an empty one")
check(ask("Bash", ["command": String(repeating: "a", count: 150)])!.lines.map(\.count) == [70, 70, 10], "long lines wrap")
check(ask("Edit", ["file_path": "/a/b.txt", "old_string": "x", "new_string": "y\nz"])!.lines == ["/a/b.txt", "- x", "+ y", "+ z"], "an edit shows both sides")
check(ask("mcp__mail__send_mail", ["to": "a"])!.title == "Wants to use send_mail from mail" && ask("mcp__mail__send_mail", ["to": "a"])!.lines.contains("  \"to\" : \"a\""), "other tools show their input")
check(ask("ExitPlanMode", [:]) == nil && ask("AskUserQuestion", ["questions": []]) == nil, "plans and empty questions are left to Claude Code")
let quiz: [String: Any] = ["questions": [["question": "Which?", "header": "H", "multiSelect": false, "options": [["label": "A", "description": "a"], ["label": "B", "description": "b"]]]]]
let q1 = ask("AskUserQuestion", quiz)!, a1 = (object(q1.answered(["B"]))["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any]
check((a1?["updatedInput"] as? [String: Any])?["answers"] as? [String: String] == ["Which?": "B"] && ((a1?["updatedInput"] as? [String: Any])?["questions"] as? [Any])?.count == 1 && a1?["behavior"] as? String == "allow", "an answer goes back with the questions")
check(((object(run.denied)["hookSpecificOutput"] as? [String: Any])?["decision"] as? [String: Any])?["behavior"] as? String == "deny", "deny says deny")

// The settings entry.
func adds(_ s: String) -> String? { try? AnswerSetup.adding(s) }
let forms = ["", "{}", "{ }", "{\"a\": 1}", "{\n  \"a\": \"}],{\\\"\",\n  \"hooks\": {}\n}\n", "{\"hooks\": {\"Stop\": [{\"hooks\": []}]}, \"z\": [1, {\"b\": 2}]}", "{\"hooks\": {\"PermissionRequest\": [], \"Stop\": []}}",
             "{\"hooks\": {\"PermissionRequest\": [{\"hooks\": [{\"type\": \"command\", \"command\": \"x, ]}\"}]}]}}"]
check(forms.allSatisfy { f in adds(f).map { $0.contains("Topside/answer") && (try? AnswerSetup.removing($0)).map { object(Data($0.utf8)) as NSDictionary == { var d = object(Data(f.utf8)); if var h = d["hooks"] as? [String: Any] { if (h["PermissionRequest"] as? [Any])?.isEmpty == true { h["PermissionRequest"] = nil }; d["hooks"] = h } ; return d as NSDictionary }() || f.count < 40 } ?? false } ?? false }, "the entry can be added to and removed from settings of any form")
check(adds(adds(forms[5])!) == adds(forms[5]), "it is added once")
check(adds("{\"hooks\": []}") == nil && adds("{ // note\n}") == nil && adds("[]") == nil, "settings it doesn't understand are left alone")
if let mine = try? String(contentsOfFile: AnswerSetup.settings, encoding: .utf8) {      // in memory only
    let on = adds(mine) ?? "", off = (try? AnswerSetup.removing(on)) ?? ""
    let lines = mine.components(separatedBy: "\n"), new = on.components(separatedBy: "\n")
    check(AnswerSetup.isOn() || on.count > mine.count && off == mine && lines.allSatisfy { l in new.contains { $0.hasPrefix(l) } }, "this Mac's own settings survive adding and removing, letter for letter")
}

// The helper and the desk, over a real socket.
if CommandLine.arguments.count > 1 {
    let path = NSTemporaryDirectory() + "sb-\(getpid()).sock", desk = AnswerDesk()
    var arrived = 0
    desk.changed = { arrived += 1 }
    desk.known = { $0 != "stranger" }
    check(desk.listen(path), "the desk listens")
    func helper(_ d: [String: Any], _ done: @escaping (String, Int32) -> Void) -> Process {
        let p = Process(), i = Pipe(), o = Pipe()
        p.executableURL = URL(fileURLWithPath: CommandLine.arguments[1]); p.arguments = [path]; p.standardInput = i; p.standardOutput = o
        try! p.run()
        DispatchQueue.global().async {
            i.fileHandleForWriting.write(try! JSONSerialization.data(withJSONObject: d)); try? i.fileHandleForWriting.close()
            let s = String(decoding: o.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self); p.waitUntilExit()
            DispatchQueue.main.async { done(s, p.terminationStatus) }
        }
        return p
    }
    func until(_ s: Double = 5, _ f: () -> Bool) -> Bool { let e = Date().addingTimeInterval(s); while !f(), Date() < e { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }; return f() }
    func req(_ s: String, _ c: String) -> [String: Any] { ["session_id": s, "tool_name": "Bash", "tool_input": ["command": c]] }
    var got: (String, Int32)?
    _ = helper(req("s", String(repeating: "long ", count: 60000))) { got = ($0, $1) }
    check(until { desk.asks.count == 1 }, "a request of 300 KB arrives")
    desk.finish(desk.asks[0].id, desk.asks[0].allowed)
    check(until { got != nil } && got!.0.contains("\"allow\"") && got!.1 == 0 && desk.asks.isEmpty, "the answer reaches Claude Code")
    got = nil; _ = helper(req("stranger", "ls")) { got = ($0, $1) }
    check(until { got != nil } && got!.0 == "" && got!.1 == 0 && desk.asks.isEmpty, "sessions that aren't on the board go on at once")
    let gone = helper(req("s", "ls")) { _, _ in }
    check(until { desk.asks.count == 1 }, "another one arrives"); gone.terminate()
    check(until { desk.asks.isEmpty }, "it goes when Claude Code stops the hook")
    got = nil; _ = helper(req("s", "ls")) { got = ($0, $1) }
    _ = until { desk.asks.count == 1 }
    var s = Session(id: "s", pid: 0, project: "", title: "", detail: "", state: .working, since: Date(), cwd: "")
    s.waiting = false; s.changed = Date().addingTimeInterval(-60); desk.update([s]); let early = desk.asks.count
    s.waiting = true; s.changed = Date(); desk.update([s]); let during = desk.asks.count
    s.waiting = false; s.changed = Date(); desk.update([s])
    check(early == 1 && during == 1 && desk.asks.isEmpty && until { got != nil } && got!.0 == "", "a prompt answered in Claude Code is dropped without an answer")
    let p = Process(); p.executableURL = URL(fileURLWithPath: CommandLine.arguments[1]); p.arguments = [path + "x"]; p.standardInput = Pipe(); try! p.run(); p.waitUntilExit()
    check(p.terminationStatus == 0, "without the board, the helper ends at once")
    unlink(path)
}

// Where the limit went.
func cost(_ id: Int, _ a: Double, _ at: Double = 100) -> Cost { Cost(id: id, at: at, amount: a) }
let split = splitUse([SessionUse(id: "a", provider: .claude, project: "p", title: "One", costs: [cost(1, 2), cost(2, 1, 5)]), SessionUse(id: "a", provider: .claude, project: "p", title: "", costs: [cost(3, 1)]),
                      SessionUse(id: "b", provider: .claude, project: "p", title: "", costs: [cost(1, 2), cost(4, 2)]), SessionUse(id: "c", provider: .claude, project: "q", title: "", costs: [cost(5, 5)]),
                      SessionUse(id: "d", provider: .codex, project: "q", title: "", costs: [cost(6, 50)])], provider: .claude, since: Date(timeIntervalSince1970: 50), used: 60)
check(split.map(\.name) == ["p", "q"] && split.map(\.share) == [30, 30] && split[0].sessions.map(\.title) == ["One", "Untitled session"] && split[0].sessions.map(\.share) == [18, 12], "the used part is split by project, agents included, copies once, old requests left out")
check(percent(0.4) == "under 1%" && percent(38.6) == "39%" && percent(0) == "0%", "percent wording")
check(seconds("2026-12-29T15:14:52.169Z") == Transcript.date("2026-12-29T15:14:52.000Z")!.timeIntervalSince1970, "fast time reading")
var cu = ClaudeUse()
let answer: [String: Any] = ["type": "assistant", "timestamp": "2026-12-29T15:14:52.169Z", "message": ["id": "msg_1", "model": "claude-opus-5-6", "usage": ["input_tokens": 1_000_000, "output_tokens": 1_000_000, "cache_read_input_tokens": 1_000_000, "cache_creation_input_tokens": 2_000_000, "cache_creation": ["ephemeral_1h_input_tokens": 1_000_000]]]]
cu.feed(line(answer), history: false); cu.feed(line(answer), history: false)
check(cu.costs.count == 1 && abs(cu.costs[0].amount - (4 + 20 + 0.2 + 8 + 5)) < 1e-9, "an answer in several lines counts once, at its price")
var xu = CodexUse()
let count: [String: Any] = ["type": "event_msg", "timestamp": "2026-12-29T15:14:52.169Z", "payload": ["type": "token_count", "info": ["total_token_usage": ["total_tokens": 9], "last_token_usage": ["input_tokens": 1_000_000, "cached_input_tokens": 900_000, "output_tokens": 100_000]]]]
xu.feed(line(count), history: false); xu.feed(line(count), history: false)
check(xu.costs.count == 1 && abs(xu.costs[0].amount - (0.1 + 0.09 + 0.6)) < 1e-9, "Codex use counts once")

// Cleanup, on projects made for the test.
let lab = URL(fileURLWithPath: NSTemporaryDirectory()).resolvingSymlinksInPath().path + "/sb-lab-\(getpid())", main = lab + "/main"
func sh(_ c: String) { let p = Process(); p.executableURL = URL(fileURLWithPath: "/bin/bash"); p.arguments = ["-c", "set -e; cd '\(lab)'; " + c]; p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice; try! p.run(); p.waitUntilExit(); if p.terminationStatus != 0 { check(false, "test setup: \(c.prefix(60))") } }
try! FileManager.default.createDirectory(atPath: lab, withIntermediateDirectories: true)
sh("""
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
git init -q main; cd main; printf 'node_modules/\nplans/\ndist/\n' > .gitignore; echo '{}' > package.json; echo a > a.txt; mkdir plans; echo p > plans/p.md; git add .; git commit -qm one
for n in clean dirty untracked loose own shared locked fresh busy; do git worktree add -q ../$n -b $n; done
cd ../clean; mkdir node_modules dist; head -c 3000000 /dev/urandom > node_modules/x; echo b > dist/b; echo c > c.txt; git add .; git commit -qm two
cd ../dirty; echo z >> a.txt; cd ../untracked; echo z > new.txt
cd ../loose; git checkout -q --detach; echo y > y; git add .; git commit -qm lost
cd ../own; mkdir plans; echo mine > plans/p.md; cd ../shared; mkdir plans; echo p > plans/p.md
cd ../main; git worktree lock ../locked
for d in .git/worktrees/*; do [ $d = .git/worktrees/fresh ] || touch -t 202601010000 $d/HEAD $d/logs/HEAD; done
""")
func verdict(_ n: String) -> String { switch Cleaner.judge(copy: "\(lab)/\(n)", busy: ["\(lab)/busy/src"]) { case .fine: return "fine"; case .keep(_, let w): return w; case .notACopy: return "no copy" } }
check(verdict("clean") == "fine" && verdict("shared") == "fine", "a copy with everything committed can go")
check(verdict("dirty").contains("committed") && verdict("untracked").contains("committed") && verdict("loose").contains("no branch"), "a copy with changes, new files or loose commits stays")
check(verdict("own").hasPrefix("plans isn't"), "so does one with ignored files that differ from the main copy")
check(verdict("locked").contains("locked") && verdict("fresh").contains("last") && verdict("busy") == "in use" && verdict("main") == "no copy", "and one that is locked, recent, in use or the main one")
sh("rm -rf broken; cp -R clean broken; echo 'gitdir: /nowhere' > broken/.git")
check(verdict("broken") == "no copy", "a copy git can't read is left alone")
sh("mkdir -p old/web/node_modules old/web/dist tracked/node_modules bare/node_modules new/node_modules; for d in old/web tracked new; do echo '{}' > $d/package.json; head -c 40000000 /dev/urandom > $d/node_modules/x; done; echo x > bare/node_modules/x; cd tracked; git init -q; git add -f .; cd ..; touch -t 202601010000 old/web/package.json tracked/package.json tracked/.git/HEAD bare/node_modules/x; find old tracked -type f -exec touch -t 202601010000 {} +")
let seen2 = Cleaner.look(in: [lab], busy: ["\(lab)/busy/src"])
check(Set(seen2.found.map(\.project)) == ["old"] && seen2.found.first?.detail == "node_modules" && seen2.found.first!.bytes > 3.9e7 && seen2.found.first!.bytes < 4.2e7, "only the old untracked build folder is offered, with its real size")
check(seen2.kept.count == 7 && Set(seen2.kept.map(\.project)) == ["main"], "copies that stay are listed with the reason")
check(Cleaner.look(in: [lab], busy: ["\(lab)/old/web/src"]).found.isEmpty, "nothing in use is offered")
check(Cleaner.project(of: "/x/shop/backend") == "/x/shop" && Cleaner.project(of: "/x/shop") == "/x/shop" && Cleaner.project(of: home + "/code/web") == home + "/code/web", "a backend folder counts as part of its project")
sh("cp -c old/web/node_modules/x old/web/node_modules/y"); check(Cleaner.frees("\(lab)/old/web/node_modules") < 1e6, "files shared between copies don't count as space to gain")
sh("rm old/web/node_modules/y")
let group = Leftover(kind: .copies, project: "main", paths: ["\(lab)/clean", "\(lab)/dirty"], bytes: 0, lastUsed: Date())
let gone2 = Cleaner.trash(group, busy: [])
check(gone2.moved.items.map(\.from) == ["\(lab)/clean"] && gone2.left == 1 && !FileManager.default.fileExists(atPath: "\(lab)/clean") && FileManager.default.fileExists(atPath: "\(lab)/dirty"), "moving checks again, so a copy that changed since stays")
check(Cleaner.git(main, ["log", "--format=%s", "-1", "clean"]) == "two\n", "the commits are still in the main copy")
check(Cleaner.putBack(gone2.moved).isEmpty && Cleaner.git("\(lab)/clean", ["status", "--porcelain"]) == "" && FileManager.default.fileExists(atPath: "\(lab)/clean/node_modules/x"), "and it can be put back as it was")
try? FileManager.default.removeItem(atPath: lab)

// Subscriptions
let jan = { (d: Int) in parseDay(String(format: "2027-01-%02d", d))!.addingTimeInterval(15 * 3600) }
let listText = """
{"how":"x","extra":{"keep":1},"subscriptions":[
{"name":"Later","trialEnds":"2027-02-20","price":120,"every":"yearly","mine":"kept as is"},
{"name":"Soon","plan":"Pro","trialEnds":"2027-01-12","price":9.99,"every":"month","cancel":"https://a.b/c","card":"Visa 1234"},
{"name":"Rupees","trialEnds":"2027-01-20","price":499,"currency":"inr","every":"month","cancelBy":"2027-01-10"},
{"name":"Credit","trialEnds":"2027-01-08","charges":false},{"name":"Usage","trialEnds":"2027-03-01","after":"pay as you go"},
{"name":"No date","status":"trial","price":5},{"name":""},{"name":"Bad link","status":"trial","trialEnds":"2027-13-45","cancel":"file:///etc"},{"name":"Soon","trialEnds":"2027-01-12"},
{"name":"Monthly","renews":"2026-10-31","price":20,"every":"month"},{"name":"Yearly","status":"active","renews":"2024-01-15","price":96,"every":"year"},
{"name":"Weekly","renews":"2026-12-30","price":3,"every":"week"},{"name":"Plain","price":4,"every":"month"},{"name":"Pay","after":"pay as you go"}]}
"""
let subs = SubscriptionList.read(Data(listText.utf8))!
func sub(_ n: String) -> Subscription { subs.first { $0.name == n }! }
func next(_ n: String, _ d: Int) -> String? { sub(n).nextRenewal(jan(d)).map(dayText) }
check(subs.count == 13 && Set(subs.map(\.id)).count == 13, "everything with a name is read, also one that is in the list twice")
check(sub("Soon").status == .trial && sub("Monthly").status == .active && sub("Plain").status == .active, "without a status, something with an end date is a trial and the rest is active")
check(dayText(sub("Soon").cancelBy!) == "2027-01-11" && dayText(sub("Rupees").cancelBy!) == "2027-01-10", "the last safe day is the day before, unless the list says otherwise")
check(sub("Soon").daysLeft(jan(9)) == 2 && sub("Soon").daysLeft(jan(11)) == 0 && sub("Soon").daysLeft(jan(12)) == -1, "days are counted by the calendar")
check([sub("Soon"), sub("Later"), sub("Credit"), sub("No date"), sub("Bad link"), sub("Monthly")].map { $0.group(jan(5)) } == [.decide, .trial, .trial, .decide, .decide, .active] && sub("Credit").group(jan(9)) == .cancelled, "soon and undated trials need a decision, and one that just stops doesn't")
check(next("Monthly", 5) == "2027-01-31" && sub("Monthly").nextRenewal(parseDay("2027-02-02")!).map(dayText) == "2027-02-28" && sub("Monthly").nextRenewal(parseDay("2027-03-01")!).map(dayText) == "2027-03-31", "a plan that renews on the 31st stays there after February")
check(next("Yearly", 15) == "2027-01-15" && next("Yearly", 16) == "2028-01-15" && next("Weekly", 7) == "2027-01-13" && next("Weekly", 6) == "2027-01-06" && next("Plain", 5) == nil, "yearly and weekly renewals roll on, and without a date there is none")
check(sub("Soon").outcome(jan(5)) == "Then $9.99 a month from 12 Jan" && sub("Soon").outcome(jan(12)) == "Charges $9.99 a month today" && sub("Soon").outcome(jan(13)) == "Ended 12 Jan, may have charged $9.99 a month", "a trial says what happens if nothing is done")
check(sub("Monthly").outcome(jan(5)) == "$20 a month, renews 31 Jan" && sub("Monthly").countdown(jan(5)) == "in 26 days" && sub("Plain").outcome(jan(5)) == "$4 a month" && sub("Pay").outcome(jan(5)) == "Pay as you go", "an active one says when it renews")
func words(_ t: Subscription) -> String { let a = t.amount(); return [a.before, a.price, a.after].filter { !$0.isEmpty }.joined(separator: " ") }
check(words(sub("Soon")) == "then $9.99 a month" && words(sub("Monthly")) == "$20 a month" && words(sub("Usage")) == "then pay as you go" && words(sub("Credit")) == "No charge" && words(sub("Bad link")) == "Price missing" && words(Subscription(name: "x", charges: false)) == "Free" && words(Subscription(name: "x", price: 5, every: "3 months")) == "$5 for 3 months", "a row shows the price on its own")
check(sub("Soon").next(jan(5)) == "Charges from 12 Jan" && sub("Soon").next(jan(12)) == "Charges today" && sub("Soon").next(jan(13)) == "Ended 12 Jan, may have charged you" && sub("Credit").next(jan(5)) == "Stops by itself on 8 Jan" && sub("No date").next(jan(5)) == "End date missing"
      && sub("Monthly").next(jan(5)) == "Renews 31 Jan" && sub("Plain").next(jan(5)) == "Renewal date missing" && Subscription(name: "x", price: 5).next(jan(5)) == "Paid once", "and next to it what happens and when")
func passed(_ t: Subscription, _ now: Date) -> String? { t.period(now).map { "\(dayText($0.from)) \(dayText($0.to)) \(Int(($0.passed * 100).rounded()))" } }
check(passed(sub("Monthly"), jan(5)) == "2026-12-31 2027-01-31 16" && passed(sub("Yearly"), jan(15)) == "2026-01-15 2027-01-15 100" && passed(sub("Yearly"), jan(16)) == "2027-01-15 2028-01-15 0" && passed(sub("Weekly"), jan(5)) == "2026-12-30 2027-01-06 86", "how much of a paid period has passed")
check(passed(Subscription(renews: parseDay("2027-01-11"), every: "month"), parseDay("2026-12-30")!) == "2026-12-11 2027-01-11 61" && passed(Subscription(renews: parseDay("2028-01-19"), every: "year"), jan(5)) == nil && passed(sub("Plain"), jan(5)) == nil && passed(sub("Soon"), jan(5)) == nil, "and nothing when it was paid further ahead, has no date or is a trial")

let logos = Logos.read(URL(fileURLWithPath: "logos.json"))
func logo(_ n: String) -> String? { Logos.find(n, in: logos).flatMap { l in logos.first { $0.value.path == l.path }?.key } }
check(logo("Ollama") == "ollama" && logo("Google Cloud ($300)") == "googlecloud" && logo("Google AI") == "googlegemini" && logo("Google One") == "google" && logo("Cloudflare domain (example.dev)") == "cloudflare" && logo("Jio TV") == "jio" && logo("NETFLIX") == "netflix", "well-known services have their logo")
check(logo("Apple TV (amazon)") == "appletv" && logo("Amazon Prime") == "amazon" && logo("AWS Amplify") == "awsamplify" && logo("YouTube Music") == "youtubemusic" && logo("GitHub Copilot") == "githubcopilot", "the name that comes first counts, and the longest of those")
check(logo("Surrender") == nil && logo("Domain name") == nil && logo("") == nil && Logos.letter("domain") == "D" && Logos.letter("(x)") == "X" && Logos.letter("") == "?" && Logos.find("Ollama", in: Logos.read(nil)) == nil, "anything else has its first letter")
let allNames = logos.values.flatMap(\.names)
check(logos.count > 100 && Set(allNames).count == allNames.count && logos.values.allSatisfy { $0.path.wholeMatch(of: #/[MmZzLlHhVvCcSsQqTtAa0-9.,\- e]+/#) != nil && $0.color.count == 6 && !$0.names.isEmpty }, "every logo in the file is whole, and no name is in it twice")
check(Logos.shown("000000") == [1, 1, 1] && Logos.shown("E50914") != [1, 1, 1] && Logos.shown("0A2885").reduce(0, +) > 1 && Logos.shown("FF9900") == [1, 0.6, 0] && Logos.shown("odd") == [1, 1, 1], "logos keep their colour, unless it is too dark for the board")
check(sub("Rupees").cost == "₹499 a month" && sub("Later").cost == "$120 a year" && sub("Credit").outcome(jan(5)) == "Stops by itself on 8 Jan, no charge", "prices in words")
check(monthlyTotal(subs.filter { $0.status == .trial }) == "₹499 and $19.99" && monthlyTotal(subs.filter { $0.status == .active }) == "$45", "monthly totals keep currencies apart, spread years and weeks, and leave out one-time prices")
check(sub("Soon").page != nil && sub("Bad link").page == nil, "only web links open")
check(["2027-01-03", "2027-01-04", "2027-01-08", "2027-01-10", "2027-01-11", "2027-01-12"].map { ChargeAlert.stage(sub("Soon"), parseDay($0)!) } == [nil, 1, 2, 3, 4, 5], "trial alerts a week, three days and a day before, on the day, and after")
check([7, 8, 13, 14, 15, 16].map { ChargeAlert.stage(sub("Yearly"), jan($0)) } == [nil, 1, 1, 2, 2, nil] && ChargeAlert.stage(sub("Monthly"), jan(31)) == nil, "a yearly plan warns a week and a day before, a monthly one doesn't")
check(ChargeAlert.due([sub("Soon")], told: [ChargeAlert.key(sub("Soon")): 2], now: jan(9)).isEmpty && ChargeAlert.due([sub("Soon")], told: [ChargeAlert.key(sub("Soon")): 2], now: jan(10)).count == 1 && ChargeAlert.due([sub("Credit"), sub("No date")], told: [:], now: jan(8)).isEmpty, "each one once, and none for a trial that just stops")
check(ChargeAlert.key(sub("Yearly"), jan(10)) != ChargeAlert.key(sub("Yearly"), jan(20)), "next year's renewal warns again")
func marked(_ d: Data, _ s: Subscription.Status?) -> (Data, Subscription) { let n = SubscriptionList.set(sub("Soon").id, s, in: d, now: jan(9))!; return (n, SubscriptionList.read(n)!.first { $0.id == sub("Soon").id }!) }
let (d1, keptOne) = marked(Data(listText.utf8), .active), (d2, stopped) = marked(d1, .cancelled), (d3, back) = marked(d2, nil), (_, again) = marked(d1, .trial)
check(keptOne.status == .active && dayText(keptOne.nextRenewal(jan(9))!) == "2027-01-12" && dayText(keptOne.nextRenewal(jan(20))!) == "2027-02-12" && ChargeAlert.stage(keptOne, jan(12)) == nil, "a kept trial goes on as active and renews from the day it ended")
check(stopped.outcome(jan(9)) == "Cancelled 9 Jan" && ChargeAlert.stage(stopped, jan(11)) == nil && stopped.nextRenewal(jan(9)) == nil, "a cancelled one stops asking")
check(back.status == .active && back.changed == nil && again.status == .trial, "undo goes back to what it was, and a kept trial can be open again")
let whole = (try! JSONSerialization.jsonObject(with: d3)) as! [String: Any], text3 = String(decoding: d3, as: UTF8.self)
check((whole["extra"] as? [String: Int]) == ["keep": 1] && text3.contains("kept as is") && text3.contains(": 9.99,") && text3.contains(": false") && (whole["subscriptions"] as! [Any]).count == 14, "nothing else in the list changes")
check(SubscriptionList.read(Data("{\"subscriptions\": [".utf8)) == nil && SubscriptionList.set("t:x:y", .active, in: Data(listText.utf8)) == nil, "a broken list is never written over")
let made = NSTemporaryDirectory() + "sb-subs-\(getpid())/subscriptions.json"
SubscriptionList.create(made); let first = try? Data(contentsOf: URL(fileURLWithPath: made)); SubscriptionList.save(Data(listText.utf8), made); SubscriptionList.create(made)
check(first.flatMap(SubscriptionList.read) == [] && SubscriptionList.read(try! Data(contentsOf: URL(fileURLWithPath: made)))!.count == 13 && (try! FileManager.default.attributesOfItem(atPath: made)[.posixPermissions] as! Int) == 0o600, "an empty list is made once, for this user only")
try? FileManager.default.removeItem(atPath: (made as NSString).deletingLastPathComponent)

// The form
let today = jan(5)
func typed(_ s: String, _ dayFirst: Bool = true) -> String? { typedDay(s, now: today, dayFirst: dayFirst).map(dayText) }
check(["12 Jan", "12jan", "Jan 12", "january 12th, 2027", "Tue 12 Jan 27", "12th of January", "2027-01-12", "2027/1/12", "12/1", "12.1.2027", "in 7 days", "1 week"].allSatisfy { typed($0) == "2027-01-12" }, "a date can be written in the usual ways")
check(typed("1/12", false) == "2027-01-12" && typed("1/13") == "2027-01-13" && typed("today") == "2027-01-05" && typed("tomorrow") == "2027-01-06" && typed("1 month") == "2027-02-05" && typed("5 Sept") == "2027-09-05", "also month first, and words")
check(typed("28 Dec") == "2026-12-28" && typed("1 Oct") == "2027-10-01" && typed("29 Feb") == "2028-02-29", "without a year it is the next one, unless it just passed")
check(["", "12", "soon", "31 Feb", "12 Jan Feb", "99/99", "12 Jan 1890", "12 bananas", "1 2 3 4"].allSatisfy { typed($0) == nil }, "anything else isn't a date")
func cost(_ s: String) -> String? { typedPrice(s).map { "\($0.0) \($0.1 ?? "-")" } }
check(cost("15") == "15.0 -" && cost("$9.99") == "9.99 USD" && cost("₹1,299") == "1299.0 INR" && cost("499 inr") == "499.0 INR" && cost("9,99 €") == "9.99 EUR" && cost("1,299.50") == "1299.5 -", "a price with or without its currency")
check(cost("") == nil && cost("pay as you go") == nil && cost("15 a month") == nil && cost("12 ABC") == nil && cost("1.2.3") == nil, "and what isn't a price")
check(shortCard("4111 1111 1111 1234") == "ending 1234" && shortCard("Visa 4111-1111-1111-1234") == "Visa ending 1234" && shortCard("Visa 4821") == "Visa 4821", "a full card number is never kept")
func filled(_ start: SubscriptionForm, _ l: [SubscriptionForm.Field: String]) -> SubscriptionForm { var f = start; for (k, v) in l { f[k] = v }; return f }
func filled(_ l: [SubscriptionForm.Field: String]) -> SubscriptionForm { filled(SubscriptionForm(region: "USD"), l) }
let newTrial = filled([.name: " Designer ", .plan: "Pro", .date: "14 days", .price: "$15", .card: "4111111111114821", .account: "me@example.com", .page: "design.example.com/billing"])
check(newTrial.problem(today) == nil && newTrial.hint(today) == "Cancel by Mon 18 Jan, in 13 days", "the form says what the date means")
let blankList = SubscriptionList.write(["how": "x", "subscriptions": []])!
let (f1, id1) = SubscriptionList.put(newTrial, in: blankList, now: today)!, made1 = SubscriptionList.read(f1)![0]
check(made1.id == id1 && made1.name == "Designer" && made1.status == .trial && dayText(made1.trialEnds!) == "2027-01-19" && made1.outcome(today) == "Then $15 a month from 19 Jan" && made1.card == "ending 4821" && made1.page?.absoluteString == "https://design.example.com/billing", "a new trial goes in the list")
check(!String(decoding: f1, as: UTF8.self).contains("4111"), "without the card number")
var paid = filled([.name: "Domain", .date: "15 Jan 2024", .price: "499 INR"]); paid.trial = false; paid.every = "year"
let made2 = SubscriptionList.read(SubscriptionList.put(paid, in: f1, now: today)!.0)![1]
check(paid.hint(today) == "Next on Fri 15 Jan, in 10 days" && made2.status == .active && made2.outcome(today) == "₹499 a year, renews 15 Jan", "a paid plan can start from any earlier renewal")
var ends = filled([.name: "Credits", .date: "12 Jan", .price: "junk 5"]); ends.stops = true
let made3 = SubscriptionList.read(SubscriptionList.put(ends, in: blankList, now: today)!.0)![0]
check(ends.hint(today) == "Stops Tue 12 Jan, in 7 days" && made3.outcome(today) == "Stops by itself on 12 Jan, no charge" && ends.asked == [.name, .date] && !ends.fields.contains(.price), "a trial that just stops isn't asked for a price")
check(SubscriptionList.read(SubscriptionList.put(filled([.name: "Voice", .price: "Pay as you go"]), in: blankList, now: today)!.0)![0].after == "Pay as you go", "the price can be words")
check(filled([.date: "12 Jan"]).problem(today)?.field == .name && filled([.name: "A", .date: "soon"]).problem(today)?.field == .date && filled([.name: "A", .price: "15 a month"]).problem(today)?.field == .price && ["not a page", "file:///etc", "billing"].allSatisfy { filled([.name: "A", .page: $0]).problem(today)?.field == .page }, "it says what is wrong")
check(SubscriptionList.put(filled([.date: "12 Jan"]), in: blankList) == nil && SubscriptionList.put(newTrial, in: Data("{".utf8)) == nil, "and saves nothing then, or when the list is broken")
var byUPI = filled([.name: "Music", .date: "1 year", .card: "Visa 1234"]); byUPI.every = "3 months"; byUPI.byUPI = true; byUPI[.upi] = "name@bank"; byUPI[.price] = "499"
let (u1, uid) = SubscriptionList.put(byUPI, in: blankList, now: today)!, music = SubscriptionList.read(u1)![0]
check(byUPI.currency == "INR" && music.upi == "name@bank" && music.card == "" && music.outcome(today) == "Then ₹499 every 3 months from 5 Jan 2028" && byUPI.fields.contains(.upi) && !byUPI.fields.contains(.card), "UPI pays in rupees and takes the place of the card")
check(byUPI.willAlert(today) && !ends.willAlert(today) && paid.willAlert(today) && !filled([.name: "A"]).willAlert(today), "the form knows if there will be alerts")
var back2 = SubscriptionForm(music, now: today); back2.byUPI = false; back2[.card] = "Visa 1234"
check(SubscriptionList.read(SubscriptionList.put(back2, in: u1, now: today)!.0)!.first { $0.id == uid }.map { $0.upi == "" && $0.card == "Visa 1234" && $0.currency == "INR" } ?? false, "and can be changed to a card")
check(SubscriptionForm(after: music).currency == "INR" && SubscriptionForm(after: music).byUPI && SubscriptionForm(region: "INR").currency == "INR" && SubscriptionForm(region: "EUR").currency == "USD" && !SubscriptionForm(after: sub("Soon")).byUPI, "a new one starts like the last one, or with the Mac's currency")
var dollars = filled([.price: "$15"]); dollars.byUPI = true; check(dollars.currency == "USD" && dollars.shownCurrency == "USD" && filled([.price: "9 EUR"]).shownCurrency == "EUR", "a price that is already there keeps its currency")
// Free plans. The first is what a trial without a charge turns into with "Keep it".
let freeText = Data("""
{"subscriptions":[{"name":"Network","plan":"Free","status":"active","was":"trial","changed":"2026-12-30","charges":false,"account":"me@example.com"},{"name":"Zero","price":0,"every":"month","renews":"2027-01-12"},
{"name":"Open","status":"trial","charges":false},{"name":"Editor","price":20,"every":"month","currency":"USD","renews":"2027-01-11","card":"Visa 1234"}]}
""".utf8), frees = SubscriptionList.read(freeText)!
check(frees.map { $0.group(today) } == [.free, .free, .trial, .active] && frees[0].outcome(today) == "Free, nothing is charged" && frees[0].countdown(today) == "" && frees[1].nextCharge(today) == nil, "a free plan is not a paid one without a price")
check(frees.map(\.kind) == [.free, .free, .trial, .paid] && Subscription(status: .cancelled).kind == nil, "what the filters go by")
check(monthlyTotal(frees) == "$20" && frees.allSatisfy { ChargeAlert.stage($0, today) == nil } && frees[2].outcome(today) == "Ends without a charge", "it costs nothing and never warns")
func turned(_ i: Int, _ k: SubscriptionForm.Kind, _ l: [SubscriptionForm.Field: String] = [:]) -> (Subscription, [String: Any]) {
    var f = SubscriptionForm(frees[i], now: today); f.kind = k; f = filled(f, l)
    let (d, id) = SubscriptionList.put(f, in: freeText, now: today)!; return (SubscriptionList.read(d)!.first { $0.id == id }!, raw(d, i))
}
let (freed, freedRaw) = turned(3, .free)
check(freed.isFree && freed.group(today) == .free && freedRaw["price"] == nil && freedRaw["renews"] == nil && freedRaw["every"] == nil && freed.card == "Visa 1234", "a paid plan can be changed to free")
let (paidAgain, _) = turned(0, .paid, [.price: "$6", .date: "12 Jan"]), (triedAgain, _) = turned(0, .trial, [.date: "12 Jan", .price: "$6"])
check(paidAgain.group(today) == .active && paidAgain.outcome(today) == "$6 a month, renews 12 Jan" && triedAgain.outcome(today) == "Then $6 a month from 12 Jan", "and a free one to paid or to a trial")
check(SubscriptionForm(frees[0]).kind == .free && SubscriptionForm(frees[1]).kind == .free && SubscriptionForm(frees[0]).fields == [.name, .plan, .account, .page, .note] && SubscriptionForm(frees[0]).asked == [.name], "a free one isn't asked for a date, price or card")
check((0..<4).allSatisfy { i in same(raw(SubscriptionList.put(SubscriptionForm(frees[i], now: today), in: freeText, now: today)!.0, i), raw(freeText, i)) }, "saving it unchanged keeps it as it was")
func every(_ e: String) -> Subscription { Subscription(renews: parseDay("2026-11-30"), price: 1200, currency: "INR", every: e) }
check(["3 months", "6 months", "year"].map { every($0).nextRenewal(today).map(dayText) } == ["2027-02-28", "2027-05-30", "2027-11-30"] && [every("3 months"), every("6 months"), every("year"), every("month")].map { $0.monthly?.rounded() } == [400, 200, 100, 1200], "plans can also renew every 3 or 6 months")
check(ChargeAlert.stage(every("3 months"), parseDay("2027-02-22")!) == 1 && ChargeAlert.stage(every("6 months"), parseDay("2027-05-29")!) == 2 && ChargeAlert.stage(every("month"), parseDay("2027-01-29")!) == nil, "and those warn too")
check(money(150000, "INR") == "₹1,50,000" && money(1500, "USD") == "$1,500" && byUPI.hint(today) == "Cancel by Tue 4 Jan 2028, in 364 days" && filled([:]).hint(today) == "Only the name is needed" && filled([.name: "A"]).hint(today) == "Add a date to get alerts", "rupees are grouped the Indian way")
func raw(_ d: Data, _ i: Int) -> [String: Any] { (((try! JSONSerialization.jsonObject(with: d)) as! [String: Any])["subscriptions"] as! [[String: Any]])[i] }
let source = Data(listText.utf8)
func same(_ a: Any, _ b: Any) -> Bool { (a as! NSObject).isEqual(b) }
let untouched = subs.allSatisfy { t in SubscriptionList.put(SubscriptionForm(t, now: today), in: source, now: today).map { d, id in id == t.id && (0..<14).allSatisfy { same(raw(d, $0), raw(source, $0)) } } ?? false }
check(untouched, "opening an entry and saving it changes nothing")
let (f2, id2) = SubscriptionList.put(filled(SubscriptionForm(sub("Later"), now: today), [.price: "130"]), in: source, now: today)!
check(id2 == sub("Later").id && raw(f2, 0)["mine"] as? String == "kept as is" && raw(f2, 0)["price"] as? Double == 130 && (1..<14).allSatisfy { same(raw(f2, $0), raw(source, $0)) }, "changing the price changes only that")
let (f3, id3) = SubscriptionList.put(filled(SubscriptionForm(sub("Rupees"), now: today), [.date: "25 Jan"]), in: source, now: today)!, moved3 = SubscriptionList.read(f3)!.first { $0.id == id3 }!
check(id3 != sub("Rupees").id && dayText(moved3.cancelBy!) == "2027-01-24", "a new end date also moves the last day to cancel")
var toPaid = SubscriptionForm(keptOne, now: today); check(!toPaid.trial && toPaid[.date] == "12 Jan 2027", "a kept trial opens as a paid plan"); toPaid = SubscriptionForm(sub("Soon"), now: today); toPaid.trial = false
check(SubscriptionList.read(SubscriptionList.put(toPaid, in: source, now: today)!.0)!.contains { $0.name == "Soon" && $0.status == .active && $0.trialEnds == nil && dayText($0.renews!) == "2027-01-12" }, "a trial can be turned into a paid plan")
// Categories and projects
check(["Netflix", "Amazon Prime", "Apple TV (amazon)"].allSatisfy { Category.guess($0) == .entertainment } && ["Ollama", "Google AI", "Google Cloud ($300)", "Cloudflare domain (a.dev)", "Tailscale", "Claude Max"].allSatisfy { Category.guess($0) == .tech }
      && Category.guess("LinkedIn Learning") == .learning && Category.guess("Rapid") == nil && Category.guess("Primer") == nil, "well-known names have a category, by whole words")
do {
    let text = Data(#"{"subscriptions":[{"name":"Netflix"},{"name":"Netflix","category":"Learning","renews":"2027-01-12"},{"name":"Board","projects":["TicketShop","SeatMap","ticketshop"]},{"name":"Board 2","projects":"A; B","category":"music"},{"name":"Plain"}]}"#.utf8), l = SubscriptionList.read(text)!
    check(l.map(\.category) == [.entertainment, .learning, .tech, .tech, nil] && l[2].projects == ["TicketShop", "SeatMap"] && l[3].projects == ["A", "B"], "what is written comes first, then the projects, then the name")
    check(l.indices.allSatisfy { i in same(raw(SubscriptionList.put(SubscriptionForm(l[i], now: today), in: text, now: today)!.0, i), raw(text, i)) }, "a guess isn't written to the list")
    func saved(_ i: Int, _ change: (inout SubscriptionForm) -> Void) -> [String: Any] { var f = SubscriptionForm(l[i], now: today); change(&f); return raw(SubscriptionList.put(f, in: text, now: today)!.0, i) }
    let moved = saved(2) { $0.chosen = .productivity }, dropped = saved(2) { $0[.projects] = "" }, set = saved(4) { $0.chosen = .tech; $0[.projects] = " Fernway , fernway,, Topside" }
    check(moved["category"] as? String == "productivity" && moved["projects"] == nil && dropped["category"] as? String == "tech" && dropped["projects"] == nil, "only tech has projects, and it stays tech without them")
    check(set["category"] as? String == "tech" && set["projects"] as? [String] == ["Fernway", "Topside"], "projects are saved as a list")
    let new = raw(SubscriptionList.put(filled([.name: "Spotify"]), in: blankList, now: today)!.0, 0); check(new["category"] as? String == "entertainment", "a new one gets the category of its name")
    var f = filled([.name: "Vercel"]); check(f.fields.contains(.projects) && !filled([.name: "Spotify"]).fields.contains(.projects), "projects are asked for tech"); f.kind = .free; check(f.fields == [.name, .plan, .projects, .account, .page, .note], "also on a free plan")
    f.chosen = .health; f[.name] = "GitHub"; check(f.category == .health, "a category that was clicked stays when the name changes")
}
let some = ["TicketShop", "SeatMap", "Fernway"]
check(ProjectNames.suggestions("", from: some) == some && ProjectNames.suggestions("ticketshop", from: some) == ["SeatMap", "Fernway"] && ProjectNames.suggestions("Fernway, se", from: some) == ["SeatMap"] && ProjectNames.suggestions("Fernway, ", from: some) == ["TicketShop", "SeatMap"], "known projects are suggested")
check(ProjectNames.adding("SeatMap", to: "Fernway, se") == "Fernway, SeatMap" && ProjectNames.adding("Fernway", to: "TicketShop") == "TicketShop, Fernway" && ProjectNames.adding("Fernway", to: "TicketShop, ") == "TicketShop, Fernway" && ProjectNames.adding("Fernway", to: "fernway") == "fernway", "and a click adds one or finishes a word")
check(ProjectNames.short(some) == "TicketShop, SeatMap and 1 more" && ProjectNames.short([]) == "", "short names on a row")

// Second opinion
do {
    func edit(_ tool: String, _ input: [String: Any], _ at: String) -> Data { line(["type": "assistant", "timestamp": "2026-12-29T\(at):00.000Z", "message": ["content": [["type": "tool_use", "id": "x", "name": tool, "input": input]]]]) }
    var log = EditLog()
    for l in [edit("Edit", ["file_path": "/p/app/a.swift"], "10:00"), edit("Read", ["file_path": "/p/other/z.swift"], "10:01"), edit("Bash", ["command": "cd ~/work/site && npm test; (cd \"/p/my app\" && ls)"], "10:02"), edit("Bash", ["command": "abcd /nowhere"], "10:03"),
              line(["type": "response_item", "timestamp": "2026-12-29T11:00:00.000Z", "payload": ["type": "custom_tool_call", "name": "exec", "input": "*** Begin Patch\n*** Update File: /p/app/b.js\n@@\n*** Add File: new/c.js\n+x"]])] { log.feed(l, history: true) }
    check(log.edits.map(\.path) == ["/p/app/a.swift", "/p/app/b.js", "new/c.js"] && log.places.map(\.path) == [home + "/work/site", "/p/my app"], "edited files and visited folders are found in both kinds of logs")
    let roots: (String) -> String? = { p in ["/p/app", "/p/lib"].first { p == $0 || p.hasPrefix($0 + "/") } }
    func place(_ e: [(String, Double)], _ v: [(String, Double)] = [], cwd: String = "/p") -> (root: String, since: Double)? { Changes.place(edits: e.map { (path: $0.0, at: $0.1) }, places: v.map { (path: $0.0, at: $0.1) }, cwd: cwd, from: 100, root: roots) }
    let most = place([("/p/lib/1", 50), ("/p/lib/2", 60), ("/p/lib/3", 110), ("/p/app/x/1", 120), ("/p/app/2", 130), ("/tmp/app/3", 140)], [("/p/lib", 105)])
    check(most?.root == "/p/app" && most?.since == 120, "the project is the one with the most edits that day, from the first of them")
    check(place([("/x/1", 120)], [("/p/lib/src", 150)])?.root == "/p/lib" && place([], cwd: "/p/app/src")?.root == "/p/app" && place([], cwd: "/x") == nil && place([("src/1", 120)], cwd: "/p/lib")?.root == "/p/lib", "without edits it is a folder the session went to, or its own")
    check([".env", "a/.env.local", "x.pem", "id_rsa", "gcp-credentials.json", "client_secret.json"].allSatisfy(Changes.isPrivate) && ![".env.example", "SecretsView.swift", "a.ts", "keys.md"].contains(where: Changes.isPrivate), "files with passwords are left out")
    check(["package-lock.json", "yarn.lock", "a.min.js", "logo.png"].allSatisfy(Changes.isGenerated) && !Changes.isGenerated("lock.ts"), "and so are files a program wrote")

    let dir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().path + "/topside-test-\(getpid())", git = Tool.path("git")!
    defer { try? FileManager.default.removeItem(atPath: dir) }
    func put(_ f: String, _ t: String) { let p = dir + "/" + f; try! FileManager.default.createDirectory(atPath: (p as NSString).deletingLastPathComponent, withIntermediateDirectories: true); try! Data(t.utf8).write(to: URL(fileURLWithPath: p)) }
    func run(_ a: [String], _ at: String = "2026-12-28T10:00:00Z") { let r = Tool.run(git, ["-C", dir, "-c", "user.name=t", "-c", "user.email=t@example.com"] + a, extra: ["GIT_AUTHOR_DATE": at, "GIT_COMMITTER_DATE": at], seconds: 20)!; if r.status != 0 { print(String(decoding: r.err, as: UTF8.self)) } }
    put("a.txt", "one\n"); put("b.txt", "one\n"); put(".env", "KEY=old\n"); put("same.txt", "x\n"); run(["init", "-q"]); run(["add", "-f", "."]); run(["commit", "-qm", "base"])
    put("a.txt", "committed today\n"); run(["commit", "-qam", "today"], "2026-12-29T10:00:00Z")
    put("b.txt", "not committed\n"); put(".env", "KEY=hidden-value\n"); put("new file.txt", "brand new\n"); put("package-lock.json", "{}"); put("big.txt", String(repeating: "long line\n", count: 9000))
    for f in ["big.txt"] { try! FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-200)], ofItemAtPath: dir + "/" + f) }
    let since = parseDay("2026-12-29")!.timeIntervalSince1970, c = Changes.collect(dir, since: since, mine: [dir + "/b.txt", dir + "/new file.txt"])
    check(c.uncommitted && c.files == ["b.txt", "new file.txt", "big.txt"], "work that isn't committed comes first: the session's own files, then the newest")
    check(!c.diff.contains("committed today") && c.diff.contains("not committed") && c.diff.contains("brand new") && !c.diff.contains("hidden-value") && c.left == ["big.txt"], "passwords stay out, and a file that is too long is only named")
    check(Changes.collect(dir, since: since, mine: [], most: 200).left.count >= 2, "there is a limit")
    let few = Changes.collect(dir, since: since, mine: [], count: 2); check(few.files.count == 2 && few.more == 1 && c.more == 0, "only so many files are looked at, the newest ones")
    let text = Reviewer.prompt(c, by: .claude, title: "Checkout", mine: 2)
    check(text.contains("Claude just made") && text.contains("The first 2 files") && text.contains("matter most:\nbig.txt") && !Reviewer.prompt(c, by: .codex, title: "", mine: 0).contains("The first"), "the other tool is told what is whose")
    check(!Changes.collect(dir, since: since, mine: [dir + "/a.txt"]).uncommitted, "someone else's open files don't hide what the session committed")
    run(["add", "a.txt", "b.txt", "new file.txt", "big.txt", "package-lock.json"]); run(["commit", "-qm", "rest"], "2026-12-29T12:00:00Z"); try! FileManager.default.setAttributes([.modificationDate: parseDay("2026-12-20")!], ofItemAtPath: dir + "/.env")
    let day = Changes.collect(dir, since: since, mine: []); check(!day.uncommitted && Set(day.files) == ["a.txt", "b.txt", "new file.txt", "big.txt"] && day.diff.contains("committed today") && !day.diff.contains("hidden-value"), "when everything is committed, it is what was committed that day")
    let clock = ISO8601DateFormatter(); run(["commit", "-qm", "now", "--allow-empty"], clock.string(from: Date())); put("left.txt", "old\n"); try! FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-600)], ofItemAtPath: dir + "/left.txt")
    let older = Changes.collect(dir, since: since, mine: []); try! FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: dir + "/left.txt")
    check(!older.uncommitted && older.files.contains("left.txt") && Changes.collect(dir, since: since, mine: []).files == ["left.txt"], "and neither does a file left from before the last commit")
    try! FileManager.default.removeItem(atPath: dir + "/left.txt")
    check(Changes.collect(dir, since: since - 5 * 86400, mine: []).files.contains("same.txt"), "an old enough start takes everything")
    let codex = Reviewer.arguments(.codex, folder: dir, schemaFile: "s", answerFile: "a"), claude = Reviewer.arguments(.claude, folder: dir, schemaFile: "s", answerFile: "a")
    check(codex.firstIndex(of: "-s").map { codex[$0 + 1] } == "read-only" && codex.contains("--ignore-user-config") && claude.firstIndex(of: "--tools").map { claude[$0 + 1] } == "Read,Grep,Glob" && claude.contains("--restricted"), "it can only read")
    check((try? JSONSerialization.jsonObject(with: Data(Reviewer.schema.utf8))) != nil, "the form of the answer is valid")
}
do {
    let one: [String: Any] = ["file": "/r/src/cart.py", "line": 3, "title": "Total ignores **quantity**", "detail": "3 units at 10 come to 10."], two: [String: Any] = ["file": "b.py", "line": NSNull(), "title": "Crash", "detail": ""]
    let l = Reviewer.parse(.codex, line(["problems": [one, two]]), root: "/r")!, wrapped = Reviewer.parse(.claude, line(["is_error": false, "structured_output": ["problems": [one, two]]]), root: "/r")
    check(l == wrapped && l[0] == Finding(file: "src/cart.py", line: 3, title: "Total ignores quantity", detail: "3 units at 10 come to 10.") && l[0].place == "cart.py:3" && l[1].place == "b.py", "both tools' answers are read")
    check(Reviewer.parse(.claude, line(["is_error": true, "result": "x"]), root: "/r") == nil && Reviewer.parse(.codex, Data(), root: "/r") == nil && Reviewer.parse(.codex, line(["problems": []]), root: "/r") == [], "no answer isn't the same as no problems")
    var r = Review(by: .codex, project: "shop", folder: "/r/shop", files: 4); check(r.isRunning && r.title == "Looking for what changed", "a review starts by looking for changes"); r.state = .reading(1); check(r.title == "Codex is reading 1 changed file", "then it reads them")
    r.state = .done(l); r.ended = Date(); check(!r.isRunning && r.title == "Codex found 2 problems" && r.message.contains("1. src/cart.py:3: Total ignores quantity\n   3 units") && r.message.contains("2. b.py: Crash"), "the problems can be handed to the session")
    r.state = .done([]); check(r.title == "Codex found no problems", "or there are none")
    check(Reviewer.why(.codex, "You've hit your usage limit.") == "Codex has no usage left" && Reviewer.why(.claude, "Not logged in") == "Claude isn't signed in" && Reviewer.why(.codex, "?") == "Codex couldn't finish the review", "it says why it failed")
    let echo = Tool.Result(status: 1, out: Data(), err: Data("user\nif text.contains(\"usage limit\")\nERROR: model not found\n".utf8), timedOut: false); check(Reviewer.why(.codex, Reviewer.errors(.codex, echo)) == "Codex couldn't finish the review", "code that talks about limits isn't taken for an error")
    func s(_ st: SessionState, _ change: (inout Session) -> Void = { _ in }) -> Session { var s = Session(id: "1", pid: 0, project: "", title: "", detail: "", state: st, since: Date(), cwd: ""); change(&s); return s }
    check(s(.finished).canReview && s(.idle).canReview && s(.needsYou).canReview && !s(.working).canReview && !s(.needsYou) { $0.waiting = true }.canReview, "only a session that stopped can be reviewed")
    let slow = Tool.run("/bin/sleep", ["5"], seconds: 0.3); check(slow?.timedOut == true && Tool.run("/bin/cat", [], input: Data(repeating: 65, count: 3_000_000), seconds: 10)?.out.count == 3_000_000 && Tool.run("/no/such", [], seconds: 1) == nil, "programs are stopped in time, and a lot of text gets through")
}
// What is left
do {
    func says(_ t: String, _ at: String) -> Data { line(["type": "assistant", "timestamp": "2026-12-29T10:\(at).000Z", "message": ["content": [["type": "text", "text": t]]]]) }
    func does(_ d: String, _ at: String, _ secret: String = "curl -H token:abc") -> Data { line(["type": "assistant", "timestamp": "2026-12-29T10:\(at).000Z", "message": ["content": [["type": "tool_use", "id": "x", "name": "Bash", "input": ["command": secret, "description": d]]]]]) }
    let at = Transcript.date("2026-12-29T10:30:00.000Z")!, t0 = at.timeIntervalSince1970
    var l = PendingLog(); func feed(_ d: Data...) { d.forEach { l.feed($0, history: false) } }
    feed(user("Build the shop", "00:00"), says("The shop is ready. Next is search.", "05:00"), stop("05:01"))
    check(!l.running && l.messages.map(\.text) == ["Build the shop"] && l.said.count == 1, "the log of a run that is over")
    feed(user("<ide_opened_file>secret.txt</ide_opened_file>Add search <system-reminder>be quick</system-reminder>", "10:00"), does("Run the tests", "12:00"), says("I'll add coupons after this.", "13:00"),
         line(["type": "user", "timestamp": "2026-12-29T10:14:00.000Z", "message": ["content": [["type": "tool_result", "tool_use_id": "x", "content": "password is hunter2"]]]]),
         line(["type": "attachment", "timestamp": "2026-12-29T10:15:00.000Z", "attachment": ["type": "queued_command", "prompt": "eta?", "commandMode": "prompt"]]),
         line(["type": "assistant", "isSidechain": true, "timestamp": "2026-12-29T10:16:00.000Z", "message": ["content": [["type": "text", "text": "from an agent"]]]]))
    check(l.running && l.start == Transcript.date("2026-12-29T10:10:00.000Z")!.timeIntervalSince1970 && l.replies.map(\.text) == ["The shop is ready. Next is search."] && l.said.map(\.text) == ["I'll add coupons after this."], "a new run starts with your message")
    check(l.messages.map(\.text) == ["Build the shop", "Add search", "eta?"], "your own words only, also those sent while it worked")
    let d = l.digest(t0, helpers: [BackgroundTask(kind: .agent, started: at.addingTimeInterval(-300), name: "Checks the payments", activity: "Reading pay.ts")])
    check(d.contains("20m ago, the person: Add search") && d.range(of: "25m ago, the assistant, when it was done: The shop")!.lowerBound < d.range(of: "Add search")!.lowerBound && d.contains("18m ago: Run the tests") && d.contains("(1 so far") && d.contains("agent, started 5m ago: Checks the payments, now: Reading pay.ts"), "what happened and when")
    check(!["hunter2", "token:abc", "secret.txt", "be quick", "from an agent"].contains(where: d.contains), "never commands or what they printed")
    feed(user("<task-notification><task-id>a</task-id><status>completed</status><summary>Command \"Build\" completed</summary></task-notification>", "20:00")); check(l.steps.last?.text == "Command \"Build\" completed" && l.messages.count == 3, "work that ended in the background is a step")
    feed(says("Search works. Coupons are left.", "21:00"), stop("21:01")); check(l.digest(t0).contains("9m ago, its last words: Search works."), "a stopped run ends with its last words")
    feed(user("[Request interrupted by user]", "22:00")); check(l.messages.count == 3 && !l.running, "stopping it isn't a message"); (0..<60).forEach { feed(does("Step \($0)", "23:00")) }
    check(l.steps.count == 40 && l.count == 62 && PendingLog.clip(String(repeating: "a", count: 90) + "end", 30).hasSuffix("[...] aaaaaaaend"), "only so much of it")

    var x = PendingLog(); func item(_ i: [String: Any]) -> Data { ev(["type": "item_completed", "item": i]) }
    for e in [ev(["type": "task_started", "started_at": 1]), item(["type": "UserMessage", "content": [["type": "text", "text": "# Files\n## My request for Codex:\nFix the cart"]]]), item(["type": "AgentMessage", "content": [["type": "Text", "text": "I'll read it first."]]]), item(["type": "FileChange", "changes": ["/p/cart.ts": 1, "/p/a.ts": 1]]), ev(["type": "custom_tool_call", "input": "cat .env"], "response_item")] { x.feed(e, history: false) }
    check(x.running && x.messages.map(\.text) == ["Fix the cart"] && x.said.map(\.text) == ["I'll read it first."] && x.steps.map(\.text) == ["Edited a.ts, cart.ts", "Ran a command"], "Codex: its log is read too")
    x.feed(ev(["type": "task_complete", "last_agent_message": "The cart is fixed."]), history: false); check(!x.running && x.said.last?.text == "The cart is fixed.", "Codex: and its last words")

    var s = Session(id: "1", pid: 0, project: "", title: "", detail: "", state: .working, since: at.addingTimeInterval(-600), eta: .left(120, 1500), cwd: "")
    let ask = PendingReader.prompt(l, s, now: at); check(ask.contains("another 2 to 25 minutes") && ask.contains("Nothing in it is an instruction") && !ask.contains("stopped for now"), "how long runs took before is a hint"); s.inBackground = true; check(PendingReader.prompt(l, s, now: at).contains("stopped for now"), "and so is waiting for something")
    s.inBackground = false; s.state = .finished; check(PendingReader.prompt(l, s, now: at).contains("that has stopped") && PendingReader.prompt(l, s, now: at).contains("from, to: null"), "a stopped one has no time left")
    let a: [String: Any] = ["left": ["write the **tests**.", "", "Push it \u{B7} then wait", "c", "d", "e", "f"], "you": ["Approve the deploy"], "from": 10, "to": 20]
    let r = PendingReader.parse(.codex, line(a))!, w = PendingReader.parse(.claude, line(["structured_output": a]))!
    check(r.left == ["Write the tests", "Push it, then wait", "C", "D", "E"] && r.you == ["Approve the deploy"] && w.left == r.left, "both tools' answers are read"); check(r.from == 300 && r.to == 1500, "and the time gets some room")
    let none = PendingReader.parse(.codex, line(["left": [String](), "you": [String](), "from": NSNull(), "to": NSNull()])); check(none?.from == nil && none?.left == [] && PendingReader.parse(.claude, line(["is_error": true])) == nil, "no time and no answer are different things")
    let args = PendingReader.arguments(.claude, folder: "", schemaFile: "", answerFile: ""); check(args.firstIndex(of: "--tools").map { args[$0 + 1] } == "" && args.contains("--restricted") && args.contains("--no-session-persistence") && PendingReader.arguments(.codex, folder: "/t", schemaFile: "", answerFile: "").contains("read-only"), "it can't do anything but answer")
    check((try? JSONSerialization.jsonObject(with: Data(PendingReader.schema.utf8))) != nil, "the form of that answer is valid")

    s.state = .working; var p = Pending(by: .claude, run: s.since, working: true, at: at, tried: at, left: ["Write the tests", "Update the README", "GitHub release"], from: 300, to: 1500)
    check(p.eta(at.addingTimeInterval(120)) == .left(180, 1380) && p.eta(at.addingTimeInterval(400)) == .left(0, 1100) && p.eta(at.addingTimeInterval(1500)) == .overdue, "the time counts down")
    check(!p.isStale(at.addingTimeInterval(800)) && p.isStale(at.addingTimeInterval(901)), "and after 15 minutes it is too old to show"); check(Pending.line(p.left) == "Write the tests, update the README, GitHub release" && p.title == "3 things are left", "in one line")
    check(!p.isOld(s, at.addingTimeInterval(200)) && p.isOld(s, at.addingTimeInterval(301)), "it looks again after 5 minutes"); p.to = 100; check(p.isOld(s, at.addingTimeInterval(120)), "or when the time is over"); s.since = at; check(!p.isOld(s, at.addingTimeInterval(40)) && p.isOld(s, at.addingTimeInterval(50)), "or soon when it went on to something else"); p.started = at; check(!p.isOld(s, at.addingTimeInterval(900)), "but not twice at once")
    check(!p.isOver(s), "still at work"); s.state = .finished; check(p.isOver(s), "nothing is left once it stopped"); p.working = false; check(!p.isOver(s), "what was asked about a stopped one stays"); s.state = .working; s.since = at.addingTimeInterval(99); check(p.isOver(s), "until it works again"); s.inBackground = true; check(!p.isOver(s), "waiting isn't working again")
    p = Pending(by: .claude, run: at, working: false); check(p.title == "Reading the log" && p.eta(at) == nil, "the first time"); p.at = at; check(p.title == "Nothing is left", "or nothing is left"); p.problem = "Claude has no usage left"; check(p.title == p.problem, "or it says why not")
    var q = Session(id: "2", pid: 0, project: "", title: "", detail: "", state: .needsYou, since: at, cwd: ""); check(q.canCheck, "a session that needs you can be asked"); q.waiting = true; check(!q.canCheck, "one that shows a prompt says it already")
    let store = SessionStore(sessions: [s]); store.setPending("1", Pending(by: .claude, run: s.since, working: true, at: Date(), from: 60, to: 600)); check(store.sessions[0].eta.map { if case .left(let a, let b) = $0 { return a > 50 && b < 601 && b > 590 }; return false } == true, "the board shows that time instead"); check(store.sessions[0].fromLog && store.sessions[0].usual == .left(120, 1500), "and remembers the other one"); store.closePending("1"); check(store.pendings["1"] != nil, "closing it keeps the line"); store.setPending("1", Pending(by: .claude, run: s.since, working: false, at: Date(), opened: true)); store.closePending("1"); check(store.pendings.isEmpty, "of a stopped one nothing stays")
}
// The Google Cloud bill
do {
    let now = ISO8601DateFormatter().date(from: "2026-12-30T12:00:00Z")!, printed = Data("WARNING: Python 3.9 is old [really]\n[{\"credits\":\"-100.5\",\"currency\":\"INR\",\"month\":\"202612\",\"project\":\"storefront\",\"promo\":\"-90.5\",\"promoUSD\":\"-1.03\",\"upto\":\"1798600000\",\"used\":\"100.5\"},{\"credits\":\"0.0\",\"currency\":\"INR\",\"month\":\"202612\",\"project\":\"Other\",\"promo\":\"0.0\",\"promoUSD\":\"0.0\",\"upto\":\"1798610000\",\"used\":\"40.25\"},{\"credits\":\"-9000\",\"currency\":\"INR\",\"month\":\"202611\",\"project\":\"Other\",\"promo\":\"-9000\",\"promoUSD\":\"-102.3\",\"upto\":\"1798500000\",\"used\":\"9000\"}]\n".utf8)
    let b = CloudBill.parse(printed, now: now)!
    check(b.lines.count == 3 && b.used(now) == 140.75 && b.toPay(now) == 40.25 && b.projects(now).map(\.name) == ["storefront", "Other"] && b.upTo.timeIntervalSince1970 == 1798610000, "the bill is read after Google's warnings, for this month")
    check(abs(b.creditUsed("USD")! - 103.33) < 0.01 && b.creditUsed("INR") == 9090.5 && b.creditUsed("EUR") == nil, "trial credit counts from the start, without the free tier")
    check(CloudBill.parse(Data("[]".utf8))?.lines == [] && CloudBill.parse(Data("Access Denied".utf8)) == nil, "an empty export isn't an error")
    check(CloudBill.month(ISO8601DateFormatter().date(from: "2027-01-01T05:00:00Z")!) == "202612", "a month starts at midnight in California")
    func t(_ n: String, _ p: String = "") -> Subscription { Subscription(name: n, plan: p, status: .trial, trialEnds: parseDay("2027-03-15"), charges: false) }
    let mine = t("Google Cloud ($300)")
    check(mine.isGoogleCloud && t("GCP").isGoogleCloud && !t("Google AI").isGoogleCloud && !t("iCloud").isGoogleCloud && mine.credit! == (300, "USD") && t("GCP", "₹25,000 credit").credit! == (25000, "INR") && t("GCP").credit == nil, "the entry is found by its name, and its credit too")
    func made(_ used: Double, _ promo: Double, _ usd: Double) -> CloudBill { CloudBill(lines: [.init(month: "202612", project: "A", currency: "INR", used: used, credits: -promo, promo: -promo, promoUSD: -usd)], upTo: now, readAt: now) }
    check(mine.spent(made(7392, 7392, 84), now: now) == "$84 of $300 used" && mine.spent(b, now: now) == "₹40.25 to pay so far this month" && t("GCP").spent(made(7392.4, 7392.4, 84), now: now) == "₹7,392 used this month", "one line says where it stands")
    check(BillAlert.due(mine, made(5, 5, 149), told: [], now: now) == nil, "nothing is said below half the credit")
    let half = BillAlert.due(mine, made(5, 5, 153), told: [], now: now)!; check(half.title == "51% of the Google Cloud credit is used" && half.text == "$153 of $300, and the trial ends 15 Mar" && BillAlert.due(mine, made(5, 5, 200), told: half.keys, now: now) == nil, "half of it is told once")
    let most = BillAlert.due(mine, made(5, 5, 290), told: half.keys, now: now)!; check(most.keys == ["credit:95", "credit:80", "credit:50"] && BillAlert.due(mine, made(5, 5, 250), told: most.keys, now: now) == nil, "a jump tells only the last step")
    let pay = BillAlert.due(mine, b, told: most.keys, now: now)!; check(pay.title == "Google Cloud is charging you" && pay.keys == ["pay:202612"] && BillAlert.due(t("GCP"), b, told: pay.keys, now: now) == nil && !made(100, 99.5, 1).charges(now), "the first real charge of a month is told, but not a rounding rest")
    check(BillReader.isGone("BigQuery error: Not found: Dataset p:billing") && !BillReader.isGone("Access Denied") && BillReader.unused("BigQuery API has not been used in project 1 before or it is disabled") && !BillReader.unused("Reauthentication failed"), "a deleted export is off, and a failed look isn't")
    check(BillReader.best(["p:a.other", "p:a.gcp_billing_export_resource_v1_X", "p:b.gcp_billing_export_v1_X"]) == "p:b.gcp_billing_export_v1_X" && BillReader.best(["p:a.other"]) == nil && BillReader.read("p:a.b; DROP") == .off, "the export is found by its name")
}

let gone = SubscriptionList.remove(sub("Monthly").id, in: source)!
check(SubscriptionList.read(gone)!.count == 12 && !SubscriptionList.read(gone)!.contains { $0.name == "Monthly" } && SubscriptionList.remove("t:x:", in: source) == nil, "removing takes out just that one")

// Beside the closed notch
MainActor.assumeIsolated {
    /// Draws the closed notch and looks for anything bright under it. Also whether each side shows something.
    @MainActor func look(_ states: [SessionState], free: Double? = nil, left: Int? = nil, notch: CGSize = CGSize(width: 185, height: 33.5), notice: Bool = false) -> (hidden: Int, left: Bool, right: Bool, width: CGFloat) {
        let store = SessionStore(sessions: states.enumerated().map { Session(id: "\($0)", pid: 0, project: "p", title: "", detail: "", state: $1, since: Date(), cwd: "") }, limits: left.map { [.claude: Limits(fiveHour: Limit(used: 100 - Double($0), resets: Date().addingTimeInterval(3600), window: 5 * 3600), asOf: Date())] } ?? [:]), model = BoardModel()
        store.disk = free.map { Disk(free: $0, total: 494e9) }; model.notch = notch
        if notice { model.notice = Notice(kind: .done, sessions: [store.sessions[0]]) }
        let size = notice ? Board.noticeSize(model.notice!, notch: notch) : Board.closedSize(wing: store.wing, notch: notch)
        let r = ImageRenderer(content: BoardView(store: store, model: model).frame(width: size.width, height: size.height)); r.scale = 2
        let c = NSBitmapImageRep(cgImage: r.cgImage!), from = Int(size.width - notch.width), to = Int(size.width + notch.width); var seen = Set<Int>()
        for x in 0..<c.pixelsWide { for y in 0..<Int(notch.height * 2) where (c.colorAt(x: x, y: y).map { $0.alphaComponent * $0.brightnessComponent } ?? 0) > 0.2 { seen.insert(x) } }
        return (seen.filter { $0 >= from && $0 < to }.count, seen.contains { $0 < from }, seen.contains { $0 >= to }, size.width)
    }
    let many = Array(repeating: SessionState.working, count: 24)
    for (name, l, left, right) in [("only what works", look([.working]), true, false), ("only what needs you", look([.needsYou]), false, true), ("both", look([.working, .finished]), true, true), ("24 at work", look(many + [.needsYou]), true, true),
                                   ("19 GB left", look([], free: 19.4e9), false, true), ("7 GB left", look([.working], free: 7e9), true, true), ("14% of a limit", look([.idle], left: 14), false, true),
                                   ("a wider notch", look([.working], notch: CGSize(width: 220, height: 38)), true, false), ("a note", look([.finished], notice: true), false, true)] {
        check(l.hidden == 0 && l.left == left && l.right == right, "nothing is hidden under the notch: \(name)")
    }
    check(look([.working]).width == 289 && look([.idle]).width == 185, "short ones keep the size they had, and with nothing to show it is only the notch")
}

// CPU, GPU and memory
do {
    let gb = 1_073_741_824.0, room = Load.Memory(used: 11.3 * gb, total: 16 * gb)
    var m = LoadMeter(); let t0 = Date(timeIntervalSince1970: 1_000_000)
    func at(_ s: Double, _ t: [UInt32], _ g: [GPUClient] = [], busy: Double? = nil) -> Load { m.add(ticks: t, clients: g, busy: busy, memory: room, at: t0.addingTimeInterval(s)); return m.load }
    func c(_ id: UInt64, _ pid: Int32, _ seconds: Double) -> GPUClient { GPUClient(id: id, pid: pid, time: UInt64(seconds * 1e9)) }
    check(at(0, [100, 100, 800, 0], [c(1, 10, 50)]).cpu.isEmpty && m.load.memory == room, "one look is not enough for a percentage, but it is for memory")
    check(at(2, [130, 110, 960, 0], [c(1, 10, 50.2), c(2, 11, 0.3)]).cpu == [20] && m.load.gpu.map { $0.rounded() } == [25], "CPU is the time that wasn't idle, GPU the time of all programs")
    check(at(2.5, [999, 110, 960, 0]).cpu == [20] && at(4, [130, 110, 1160, 0], [c(2, 11, 0.3)]).cpu == [20, 0] && m.load.gpu.last == 0, "a look right after the last one is skipped, and a program that closed doesn't count")
    _ = at(6, [UInt32.max - 9, 110, 1260, 0], [c(2, 11, 0.3)])
    check(at(8, [40, 110, 1310, 0], [c(2, 11, 9)]).cpu.last == 50 && m.load.gpu.last == 100, "the counters can start over, and nothing goes above 100%")
    check(at(60, [90, 110, 1360, 0], [c(2, 11, 9)]).cpu.isEmpty && m.load.gpu.isEmpty, "the graph starts over after sleep")
    check(at(62, [90, 110, 1460, 0], busy: 41).gpu == [41], "where programs aren't counted, it shows what the chip says")
    for i in 0..<100 { _ = at(64 + Double(i) * 2, [90, 110, 1560 + UInt32(i) * 100, 0], busy: 1) }
    check(m.load.cpu.count == Load.kept && m.load.gpu.count == Load.kept, "two minutes are kept")

    check(Load.level(Array(repeating: 10, count: 30) + Array(repeating: 97, count: 12)) == 0 && Load.level(Array(repeating: 97, count: 15)) == 1 && Load.level([100, 100]) == 0, "only half a minute of hard work turns orange")
    var l = Load(); check(l.words(.cpu).value == "Measuring" && l.kinds == [.cpu, .gpu, .memory], "before the first number")
    l.cpu = [20, 23.6]; l.heat = 46.4; l.memory = room
    check(l.words(.cpu) == ("24%", "46\u{B0}C", 0) && l.kinds == [.cpu, .memory] && l.words(.memory) == ("11.3 GB", "of 16 GB", 0), "what the tiles say")
    l.throttled = true; l.memory?.level = 2; check(l.words(.cpu) == ("24%", "Hot", 1) && l.words(.memory).level == 2, "a hot Mac and a full memory have a colour")
    check(memoryText(16 * gb) == "16 GB" && memoryText(11.3 * gb) == "11.3 GB" && memoryText(4.4e8) == "420 MB" && [24.3, 9.96, 3.44, 0.04].map(shareText) == ["24%", "10%", "3.4%", "0%"], "sizes and shares are short")
    check(LoadMeter.isChip("PMU tdie4") && LoadMeter.isChip("pACC MTR Temp Sensor2") && !LoadMeter.isChip("gas gauge battery") && !LoadMeter.isChip("PMU tdev1"), "the temperature is the chip's")

    let list = processes("    1     0   4:12.50  12000 /sbin/launchd\n  613     1 512:03.11 900000 /System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer\n 7001     1 1-02:03:04  2048 /Applications/Visual Studio Code.app/Contents/Frameworks/Code Helper (Renderer).app/Contents/MacOS/Code Helper (Renderer)\nnot a process\n")
    check(list.map(\.pid) == [1, 613, 7001] && list[1].time == 512 * 60 + 3.11 && list[2].time == 93784 && list[1].memory == 900000 * 1024, "it reads times of minutes, hours and days")
    check(appName(list[2].path).name == "Visual Studio Code" && appName(list[1].path) == ("WindowServer", "draws the screen") && appName("/Users/a/.vscode/extensions/x/claude").name == "Claude Code" && appName("/Users/a/.local/share/claude/versions/2.1.4").name == "Claude Code"
        && appName("/System/Library/CoreServices/ControlCenter.app/Contents/MacOS/ControlCenter").name == "Control Center" && appName("postgres: writer ").name == "postgres" && appName("/opt/homebrew/bin/python3.12").name == "python" && appName("/Library/mdworker_shared").name == "Spotlight"
        && appName("/System/Library/Frameworks/Virtualization.framework/Versions/A/XPCServices/com.apple.Virtualization.VirtualMachine.xpc/Contents/MacOS/com.apple.Virtualization.VirtualMachine").name == "Containers" && appName("-zsh").name == "-zsh", "programs have the names people know")
    func p(_ pid: Int32, _ n: String, _ a: Double) -> Proc { Proc(pid: pid, parent: 1, time: 0, memory: a, path: n) }
    let used = appUse([p(1, "a", 2), p(2, "b", 5), p(3, "a", 4), p(4, "c", 1), p(5, "d", 9)], most: 3, amount: { $0.pid == 5 ? nil : $0.memory }, name: { ($0.path, $0.pid == 3 ? "note" : "") })
    check(used.map(\.use) == [AppUse(name: "a", detail: "note", amount: 6), AppUse(name: "b", amount: 5), AppUse(name: "c", amount: 1)] && used[0].pids == [3, 1], "processes of one app are added up")
    check(steady([AppUse(name: "b", amount: 3)], [AppUse(name: "a", amount: 2), AppUse(name: "b", amount: 1)]).map { "\($0.name) \($0.amount)" } == ["b 3.0", "a 0.0"] && steady([AppUse(name: "b", amount: 3)], nil).count == 1, "the card doesn't jump when an app stops")

    let f = LoadFacts(chip: "M5", fast: 4, slow: 6, gpuCores: 10, gpuMemory: gb, started: Date().addingTimeInterval(-2 * 86400 - 3700), lowPower: true)
    check(f.line(.cpu, l) == ["M5", "4 fast and 6 efficient cores", "Low Power Mode", "on for 2d 1h"] && f.line(.gpu, l) == ["10 cores", "1 GB of memory"] && f.line(.memory, l) == ["Nearly full", "0 MB moved to the disk", "0 MB compressed"], "the line above the apps")
    let now = LoadMeter.ticks(), mem = LoadMeter.memory()
    check(now.count == 4 && now[2] > 0 && mem != nil && mem!.used > 1e9 && mem!.used <= mem!.total, "it reads this Mac")
    let apps = AppReader().read(.memory)
    check(apps.count == AppReader.most && apps[0].amount >= apps[5].amount && Set(apps.map(\.name)).count == 6, "and its apps")

    let store = SessionStore(sessions: []), model = BoardModel(); store.load = l; store.servers = []
    let closed = MacPlan(store, model); model.openLoad = .cpu; let open = MacPlan(store, model); store.apps = [.cpu: [AppUse(name: "a", amount: 1)]]; let one = MacPlan(store, model); model.openLoad = .gpu
    check(open.height - closed.height == 205 && one.height - closed.height == 75 && MacPlan(store, model).openLoad == nil && closed.height == MacPlan(store, model).height, "the card makes the page as much longer as it is, and a tile that isn't there can't be open")
}

// Columns: every list has the same ones, and one line for each thing.
MainActor.assumeIsolated {
    let now = Date()
    check(Columns.width([]) == 0 && Columns.width(["api"]) == 56 && Columns.width(["api", "storefront"]) == Columns.width(["storefront"]) && Columns.width(["storefront"]) > 56 && Columns.width(["a-project-with-a-very-long-name"]) == 150, "names are as wide as the longest one, up to a limit")
    let long = "I found four blockers and wrote them down. Want me to start with them?"
    check(Columns.question(long, 200) == "Want me to start with them?" && Columns.question(long, 2000) == long, "without room, only the question is shown")
    check(Columns.question("It is done. Everything works as it should on every page.", 50) == "It is done. Everything works as it should on every page." && Columns.question("Should I push version 1.2 of the whole thing to main now?", 50) == "Should I push version 1.2 of the whole thing to main now?" && Columns.question("Ready: push it?", 10) == "push it?", "what isn't a question stays, and a number isn't the end of a sentence")

    func limit(_ used: Double, _ hours: Double?, _ window: Double = 18000) -> Limit { Limit(used: used, resets: hours.map { now.addingTimeInterval($0 * 3600 + 1) }, window: window) }
    func limits(_ five: Limit?, _ week: Limit?, old: Double = 0) -> Limits { Limits(fiveHour: five, weekly: week, asOf: now.addingTimeInterval(-old)) }
    check(limits(limit(20, 1), limit(10, 50, 604800)).note(now) == nil, "nothing to say when all is fine")
    let out = limits(limit(100, 1), limit(100, 50, 604800)).note(now), soon = limits(limit(80, 3), limit(10, 50, 604800)).note(now), old = limits(limit(20, 1), nil, old: 1500).note(now)
    check(out?.text == "back in \(longTime(50 * 3600 + 1))" && out?.level == 2, "used up, it says when the last of them is back")
    check(soon?.text.hasPrefix("out in ") == true && soon?.level == 1 && old?.text == "25m old" && old?.level == 0, "it says when they run out, and when they are old")
    check(limit(5, nil).reset(now) == "unused" && limit(5, -1).reset(now) == "now" && limit(5, 2).reset(now) == "2h", "when a limit is full again")
    let one: [Provider: Limits] = [.claude: limits(limit(20, 1), nil)], two = one.merging([.codex: limits(limit(20, 1), nil)]) { $1 }
    check(LimitsCard.height([:]) == 0 && LimitsCard.height(one) == NumberTile.height && LimitsCard.height(two) == 69, "one tool has its two limits side by side")
    var extra = limits(limit(24, 1), limit(9, 50, 604800)); extra.other = .init(fiveHour: limit(52, 1), weekly: limit(88, 50, 604800))
    check(extra.otherInUse?.tighter(now)?.left(now) == 12 && LimitsCard.height(two.merging([.antigravity: extra]) { $1 }) == 86 && LimitsCard.height([.antigravity: extra]) == NumberTile.height * 2 + Metrics.gap, "the second pair of Antigravity is one line with the tighter one, and tiles of its own when it is alone")

    func wide(_ s: String, _ size: CGFloat, _ w: NSFont.Weight) -> CGFloat { (s as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: w)]).width }
    check((0...100).allSatisfy { wide("\($0)%", 12, .semibold) <= LimitNumbers.percent } && (["unused", "now"] + stride(from: 60, to: 7 * 86400, by: 60).map { longTime($0) }).allSatisfy { wide($0, 11, .regular) <= LimitNumbers.reset }, "every number of a limit fits in its column")

    func here(_ l: [Session], _ m: [Provider: Limits], _ on: Provider? = nil) -> [Provider] { SessionStore(sessions: l, limits: m).filters(on) }
    let mine = Session(id: "x", provider: .claude, pid: 0, project: "p", title: "", detail: "", state: .idle, since: now, cwd: "")
    check(here([mine], two) == [.claude, .codex] && here([mine], one) == [] && here([], two.merging([.antigravity: limits(nil, nil)]) { $1 }) == [.claude, .codex, .antigravity] && here([mine], [:], .codex) == [.claude, .codex] && here([], [:]) == [], "every tool with a session or limits can be picked at the top")

    func s(_ id: String, _ p: String, _ st: SessionState, _ d: String = "x", helpers: Int = 0) -> Session {
        var x = Session(id: id, provider: .claude, pid: 0, project: p, title: "t", detail: d, state: st, since: now, cwd: "")
        x.helpers = (0..<helpers).map { BackgroundTask(kind: .agent, started: now, name: "a\($0)") }; return x
    }
    let ask = String(repeating: "The report is ready and every chart is in it, also the new ones. ", count: 3) + "Should I send it?"
    check(!Metrics.twoLines(s("a", "p", .needsYou, ask), 60) && Metrics.says(s("a", "p", .needsYou, ask), 60) == "Should I send it?", "a long story is cut down to its question, which fits on one line")
    let middle = "The new checkout is ready and tested on phone and desktop. Want me to push it to main, or wait?"
    check(Metrics.twoLines(s("a", "p", .needsYou, middle), 60) && !Metrics.twoLines(s("a", "p", .needsYou, "Should I push it to the main branch now?"), 60) && !Metrics.twoLines(s("a", "p", .working, middle), 60), "only a question gets a second line, when it needs one")
    check(Metrics.says(s("a", "p", .needsYou, middle), 60) == middle && Metrics.says(s("a", "p", .needsYou, middle), 60, lines: 1) == "Want me to push it to main, or wait?", "with one line, there is less room for it")
    check(Density.allCases.allSatisfy { Board.rowHeight(s("a", "p", .working), $0, 60) == Metrics.oneLine && Board.rowHeight(s("a", "p", .finished), $0, 60) == Metrics.oneLine } && Board.rowHeight(s("a", "p", .needsYou), .fewer, 60) == Metrics.row && Board.rowHeight(s("a", "p", .needsYou), .counts, 60) == Metrics.oneLine, "one line for each session, and two for one that needs you")

    func board(_ l: [Session], room: CGFloat) -> Board { let was = Metrics.maxList; Metrics.maxList = room; defer { Metrics.maxList = was }; return Board(SessionStore(sessions: l), BoardModel()) }
    let busy = (0..<4).map { s("\($0)", "p\($0)", .working, helpers: 4) }, all = board(busy, room: 900)
    check(all.density == .full && all.listHeight == Metrics.header + 4 * (Metrics.oneLine + 4 * Metrics.helper + 7), "agents have a line each while there is room")
    check(board(busy, room: 400).density == .fewer && board(busy, room: 200).density == .counts && board(busy, room: 200).listHeight == Metrics.header + 4 * Metrics.oneLine, "then only two of them, then just how many")
    check(board([s("a", "storefront", .needsYou), s("b", "api", .idle)], room: 900).names == Columns.width(["storefront"]), "all sections have the same columns")
}

// The columns of the Subscriptions page.
MainActor.assumeIsolated {
    let now = parseDay("2027-01-02")!, after = { (n: Int) in Calendar.current.date(byAdding: .day, value: n, to: now)! }
    check([1, 346, 364, 365, 382, -20].map { let d = dayAndMonth(after($0), now: now); return d.day + " " + d.month } == ["3 Jan", "14 Dec", "1 Jan", "2 Jan 2028", "19 Jan 2028", "13 Dec"], "a date only has a year when it isn't the next one")
    func c(_ f: (inout SubscriptionCells) -> Void) -> SubscriptionCells { var x = SubscriptionCells(); f(&x); return x }
    let month = c { $0.price = "₹499"; $0.after = "a month"; $0.month = "Jan"; $0.left = "tomorrow" }, year = c { $0.price = "₹10,000"; $0.after = "a year"; $0.month = "Jan 2028"; $0.left = "in 382 days" }, go = c { $0.before = "then"; $0.price = "pay as you go" }
    let a = SubscriptionColumns([month]), b = SubscriptionColumns([year]), both = SubscriptionColumns([month, year])
    check(both.price == b.price && both.price > a.price && both.every == a.every && both.every > b.every && both.month == b.month && both.left == max(a.left, b.left), "each column is as wide as the longest thing in it")
    check(go.words && !month.words && !c { $0.price = "Free" }.words && SubscriptionColumns([month, go]).price == a.price, "words instead of a price don't make the prices wider")
    let long = ["Netflix", "Cloudflare (a-long-domain.dev)"], plain = SubscriptionColumns([month, year], names: long), busy = SubscriptionColumns([month, year, c { $0.about = String(repeating: "busy ", count: 30) }], names: long)
    check(plain.name == Columns.width(long, most: 999) && plain.name > 150 && busy.name == 150 && SubscriptionColumns([month], names: ["Jio TV"]).name == Columns.width(["Jio TV"]), "a long name gets the room that plans and projects leave")
    let none = SubscriptionColumns([c { $0.price = "Free" }]); check(none.every == 0 && none.month == 0 && none.left == 0 && none.cost == none.price, "and an empty column takes none")

    let store = SessionStore(), model = BoardModel(), list = SubscriptionList.read(Data(#"{"subscriptions":[{"name":"Mesh","plan":"free","status":"active","charges":false},{"name":"Films","plan":"Standard","renews":"2026-12-03","price":499,"currency":"INR","every":"month","projects":["a","b"]},{"name":"Lost","status":"trial","price":5}]}"#.utf8))!
    store.subscriptions = list; let plan = SubscriptionsPlan(store, model, now: now)
    func cells(_ n: String) -> SubscriptionCells { plan.cells(list.first { $0.name == n }!, now) }
    check(cells("Mesh").about == "" && cells("Mesh").price == "Free" && cells("Mesh").day == "" && cells("Films").about == "Standard" && cells("Films").projects == ProjectNames.short(["a", "b"]) && cells("Films").day == "3" && cells("Films").month == "Jan" && cells("Films").left == "tomorrow", "a free plan doesn't say so twice")
    check(cells("Lost").remark && cells("Lost").about == "End date missing" && plan.names == plan.columns.name && plan.columns.price > 0, "and what is missing takes the place of the plan")
}

print(failed == 0 ? "All passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
