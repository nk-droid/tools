import AppKit
import Carbon.HIToolbox

// Run as: tests <folder with the fake programs>. It also plays the app and the command line for some tests.
setvbuf(stdout, nil, _IOLBF, 0)
let args = Array(CommandLine.arguments.dropFirst())
if Command.names.contains(args.first ?? "") { exit(Command.run(args)) }

var failed = 0, passed = 0
var lastCheck = Date()
func check(_ ok: Bool, _ name: String) { if -lastCheck.timeIntervalSinceNow > 1.5 { print(String(format: "      %.1fs", -lastCheck.timeIntervalSinceNow)) }; lastCheck = Date(); print(ok ? "ok    \(name)" : "FAIL  \(name)"); if ok { passed += 1 } else { failed += 1 } }
func line(_ o: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: o, options: [.withoutEscapingSlashes]) }

let fakes = args.last!
/// An engine with the fake programs and short waits.
func engine(_ place: Place) -> Engine {
    setenv("LINEUP_CLAUDE", fakes + "/fake-claude.py", 1); setenv("LINEUP_CODEX", fakes + "/fake-codex.py", 1)
    let e = Engine(place)
    e.timing = Timing(retries: [0.2, 0.3], afterReset: 0.1, unknownReset: [0.6], polite: 0.6, tick: 0.05, limitsAge: 0.2)
    e.searchPath = "/usr/bin:/bin:/made/up"
    e.binary = CommandLine.arguments[0].hasPrefix("/") ? CommandLine.arguments[0] : fm.currentDirectoryPath + "/" + CommandLine.arguments[0]
    e.readLimits = { _, _, _ in Limits(fiveHour: Limit(used: 10, resets: Date().addingTimeInterval(3600)), weekly: nil, asOf: Date()) }
    return e
}
if args.first == "app" {                                   // the app, until it is killed
    let e = engine(Place(root: args[1]))
    guard e.open() else { print("busy"); exit(3) }
    print("open"); RunLoop.main.run()
}

// One task with the real programs, to check by hand: tests real <data folder> <folder> claude|codex careful|auto <text> [allow]
if args.first == "real" {
    let e = Engine(Place(root: args[1])), more = ProcessInfo.processInfo.environment["MORE_ARGUMENTS"]?.split(separator: " ").map(String.init) ?? []
    e.binary = CommandLine.arguments[0]; e.extra = [.claude: more, .codex: more]
    guard e.open(), e.add(args[5], folder: args[2], provider: Provider(rawValue: args[3])!, permission: Permission(rawValue: args[4])!) == nil else { print("can't"); exit(1) }
    func run() {
        let id = e.jobs.last!.id; e.setStarted(true)
        while [.waiting, .running].contains(e.job(id)!.state) { RunLoop.main.run(until: Date().addingTimeInterval(0.2)) }
        let j = e.job(id)!
        print("\(j.state) \(j.problem?.rawValue ?? "") | \(j.note) | \(j.program ?? "") | \(j.session ?? "")\nrefused: \(j.refused.map { ($0.tool, $0.text, $0.cannotAllow ?? "can be allowed") })\nresult: \(j.result)\nfiles: \(j.files) commits: \(j.commits ?? -1) took: \(shortTime(j.worked))\nlimits: \(e.holds) unread: \(e.unread)\n")
    }
    run(); if args.last == "allow" { e.allow(e.jobs.last!.id); run() }
    exit(0)
}

let temp = FolderRule.real(NSTemporaryDirectory())! + "/lineup-tests-\(getpid())"
try! fm.createDirectory(atPath: temp, withIntermediateDirectories: true)
var places = 0
func newPlace() -> Place { places += 1; return Place(root: "\(temp)/data-\(places)") }
func newFolder(_ n: String) -> String { let p = "\(temp)/\(n)"; try! fm.createDirectory(atPath: p, withIntermediateDirectories: true); return p }
func put(_ s: String, _ p: String) { try! Data(s.utf8).write(to: URL(fileURLWithPath: p)) }
func get(_ p: String) -> String { fm.contents(atPath: p).map { String(decoding: $0, as: UTF8.self) } ?? "" }
func wait(_ seconds: Double = 12, _ done: () -> Bool) -> Bool {
    let end = Date().addingTimeInterval(seconds)
    while Date() < end { if done() { return true }; RunLoop.main.run(until: Date().addingTimeInterval(0.02)) }
    return done()
}

// MARK: Reading Claude

func read(_ p: Provider, _ lines: [Data]) -> RunLog { var l = RunLog(p); lines.forEach { l.feed($0) }; return l }
func use(_ id: String, _ n: String, _ i: [String: Any], agent: String? = nil) -> Data {
    line(["type": "assistant", "parent_tool_use_id": agent as Any? ?? NSNull(), "message": ["content": [["type": "tool_use", "id": id, "name": n, "input": i]]]])
}
func say(_ t: String, _ more: [String: Any] = [:]) -> Data { line(["type": "assistant", "parent_tool_use_id": NSNull(), "message": ["content": [["type": "text", "text": t]]]].merging(more) { $1 }) }
func result(_ t: String, _ more: [String: Any] = [:]) -> Data { line(["type": "result", "subtype": "success", "is_error": false, "result": t, "session_id": "s1"].merging(more) { $1 }) }
let start = line(["type": "system", "subtype": "init", "session_id": "s1"])
let curl: [String: Any] = ["command": "curl -s http://127.0.0.1:9/; echo \"exit=$?\"", "description": "Ask the server"]
func denied(_ id: String, _ why: String = "asyncAgent") -> Data { line(["type": "system", "subtype": "permission_denied", "tool_name": "Bash", "tool_use_id": id, "decision_reason_type": why]) }
let limitInfo: [String: Any] = ["status": "allowed_warning", "resetsAt": 1798606800, "unifiedWindows": ["five_hour": ["utilization": 0.07, "resetsAt": 1798590000], "seven_day": ["utilization": 0.78, "resetsAt": 1798606800]]]

var log = read(.claude, [start, use("a", "Bash", ["command": "ls", "description": "List the files"])])
check(log.session == "s1" && log.activity == "List the files" && !log.ended, "a running Claude: its session and what it is doing")
log.feed(use("b", "Grep", ["pattern": "x"], agent: "a")); check(log.activity == "List the files", "what its agents do isn't shown as its own")
log.feed(use("c", "Edit", ["file_path": "/x/cart.ts"])); check(log.activity == "Editing cart.ts", "an edit names the file")
log = read(.claude, [start, use("a", "Bash", curl), denied("a"), say("It was refused."), result("It was refused.", ["permission_denials": [["tool_name": "Bash", "tool_use_id": "a", "tool_input": curl]]])])
check(log.ended && log.failure == nil && log.refused.count == 1 && log.refused[0].text == curl["command"] as! String, "a refused command is kept word for word, once")
check(outcome(log, stopping: nil, exit: 0, errors: "") == .refused, "a run with a refused action needs the owner, although it says success")
log = read(.claude, [start, use("a", "Bash", curl), denied("a", "rule"), result("No.")])
check(log.refused.first?.cannotAllow != nil, "what the owner's own rules block can't be allowed")
log = read(.claude, [start, use("a", "Bash", curl), denied("a")]); check(log.refused.first?.text == curl["command"] as? String, "a refusal is known before the end")
check(outcome(log, stopping: nil, exit: nil, errors: "") == .interrupted, "output that just stops means interrupted")
log = read(.claude, [start, line(["type": "rate_limit_event", "rate_limit_info": limitInfo]), result("**Done.** Yes.\n\nMore")])
check(log.limits?.fiveHour?.used == 7 && log.limits?.weekly?.used == 78 && log.limits?.weekly?.resets == Date(timeIntervalSince1970: 1798606800) && !log.limitReached, "limit events are read")
check(outcome(log, stopping: nil, exit: 0, errors: "") == .done && firstLine(log.said) == "Done. Yes.", "a finished run and its first line")
var hit = limitInfo; hit["status"] = "rejected"
log = read(.claude, [start, line(["type": "rate_limit_event", "rate_limit_info": hit]), say("You've hit your weekly limit", ["error": "rate_limit"]), result("You've hit your weekly limit", ["is_error": true, "api_error_status": 429])])
check(outcome(log, stopping: nil, exit: 1, errors: "") == .trouble(.limit, "You've hit your weekly limit") && log.limitResets == Date(timeIntervalSince1970: 1798606800), "a used up limit, and when it is back")
func claudeError(_ text: String, _ kind: String?, _ status: Int? = nil) -> Trouble? {
    let l = read(.claude, [start, say(text, kind.map { ["error": $0] } ?? [:]), result(text, ["is_error": true].merging(status.map { ["api_error_status": $0] } ?? [:]) { $1 })])
    if case .trouble(let t, _) = outcome(l, stopping: nil, exit: 1, errors: "") { return t }
    return nil
}
check(claudeError("API Error: 529 Overloaded", "overloaded", 529) == .temporary && claudeError("API Error: 500", nil, 500) == .temporary && claudeError("Unable to connect to API (ECONNRESET)", nil) == .temporary, "server and network errors are temporary")
check(claudeError("This request would exceed your organization's rate limit", "rate_limit", 429) == .temporary, "too many requests at once isn't a used up plan")
check(claudeError("Not logged in. Please run /login", "authentication_failed") == .login && claudeError("Invalid API key", nil, 401) == .login, "login errors")
check(claudeError("There's an issue with the selected model (x). It may not exist", "model_not_found", 404) == .model && claudeError("Prompt is too long", "invalid_request", 400) == .other, "model errors, and others")
log = read(.claude, [start, line(["type": "result", "subtype": "error_during_execution", "is_error": false, "errors": ["Something broke"]])])
check(outcome(log, stopping: nil, exit: 0, errors: "") == .trouble(.other, "Something broke") && outcome(log, stopping: .stopped, exit: 0, errors: "") == .stopped(.stopped), "an error without the error mark counts, and a stop comes first")
check(outcome(read(.claude, [start, result("Done")]), stopping: .stopped, exit: 0, errors: "") == .done, "it was done just before the stop")
check(outcome(read(.claude, []), stopping: nil, exit: 1, errors: "No conversation found with session ID: x") == .trouble(.noSession, "No conversation found with session ID: x"), "a session that is gone")
check(outcome(read(.claude, []), stopping: nil, exit: 1, errors: "") == .trouble(.other, "It ended with code 1 and gave no reason."), "an ending without any reason")
log = read(.claude, [Data("not json".utf8), Data([0xff, 0, 0x7b]), Data("{\"type\":".utf8), Data("[1,2]".utf8), Data("{\"type\":5}".utf8), result("Fine")])
check(log.ended && log.said == "Fine", "broken lines are passed over")
log = read(.claude, [start, result("First"), start, say("Going on")]); check(!log.ended, "it goes on after its agents report back")

// MARK: Reading Codex

func item(_ type: String, _ i: [String: Any]) -> Data { line(["type": type, "item": i]) }
let thread = line(["type": "thread.started", "thread_id": "c1"]), turn = line(["type": "turn.started"])
log = read(.codex, [thread, turn, item("item.started", ["type": "command_execution", "command": "/bin/zsh -lc \"printf 'hi' > \\\"a b\\\"\"", "status": "in_progress"])])
check(log.session == "c1" && log.activity == "Running printf 'hi' > \"a b\"", "a running Codex: its session and command")
log.feed(item("item.completed", ["type": "command_execution", "command": "x", "exit_code": 6, "status": "failed"]))
log.feed(item("item.completed", ["type": "agent_message", "text": "Created it."])); log.feed(line(["type": "turn.completed"]))
check(outcome(log, stopping: nil, exit: 0, errors: "") == .done && log.said == "Created it.", "a finished Codex. A failed command isn't a refusal")
let modelError = String(decoding: line(["type": "error", "status": 400, "error": ["message": "The 'x' model is not supported when using Codex with a ChatGPT account.", "code": "model_not_found"]]), as: UTF8.self)
log = read(.codex, [thread, item("item.completed", ["type": "error", "message": "Model metadata not found"]), turn, line(["type": "error", "message": modelError]), line(["type": "turn.failed", "error": ["message": modelError]])])
check(outcome(log, stopping: nil, exit: 1, errors: "") == .trouble(.model, "The 'x' model is not supported when using Codex with a ChatGPT account."), "a Codex model error, without the JSON around it")
log = read(.codex, [thread, turn, line(["type": "error", "message": "Reconnecting... 1/5"]), item("item.completed", ["type": "agent_message", "text": "Done"]), line(["type": "turn.completed"])])
check(outcome(log, stopping: nil, exit: 0, errors: "") == .done, "an error it got over doesn't count")
log = read(.codex, [thread, turn, line(["type": "turn.failed", "error": ["message": "You've hit your usage limit. To get more access now, try again at 4:30 PM."]])])
if case .trouble(.limit, _) = outcome(log, stopping: nil, exit: 1, errors: "") { check(true, "a used up Codex limit") } else { check(false, "a used up Codex limit") }
log = read(.codex, [thread, turn, item("item.completed", ["type": "command_execution", "id": "i", "command": "/bin/zsh -lc 'curl x'", "status": "declined"]), line(["type": "turn.completed"])])
check(log.refused.first?.text == "curl x" && log.refused.first?.cannotAllow != nil && outcome(log, stopping: nil, exit: 0, errors: "") == .refused, "what Codex declines is shown, without a button to allow it")

// MARK: Allowing

func bash(_ c: String, _ more: [String: Any] = [:]) -> Action { Action(tool: "Bash", input: ["command": c].merging(more) { $1 }) }
check(bash("npm test", ["description": "a", "timeout": 5]).isSame(as: bash("npm test")) && !bash("npm test").isSame(as: bash("npm test ")) && !bash("npm test").isSame(as: bash("npm test", ["dangerouslyDisableSandbox": true])), "the same action means the same to the last character")
check(bash("npm test", ["run_in_background": true]).text.contains("run_in_background"), "whatever changes an action is shown with it")
check(bash("echo * \\( `x` $(y)").cannotAllow == nil && bash("ls \u{202E}x").cannotAllow != nil && bash("ls\u{0}").cannotAllow != nil && bash("ls\u{A0}x").cannotAllow != nil && bash(String(repeating: "x", count: 3001)).cannotAllow != nil, "hidden characters and long commands can't be allowed")
check(Action(tool: "Write", input: ["file_path": "/x", "content": "y"]).cannotAllow != nil && Action(tool: "Bash", input: [:]).cannotAllow != nil && Action(tool: "A|.*", input: ["a": 1]).cannotAllow != nil && Action(tool: "WebFetch", input: ["url": "https://example.com", "prompt": "a"]).cannotAllow == nil, "file changes and unclear actions can't be allowed, web pages can")
let ac = newPlace(); try! ac.create(); let af = newFolder("allow"), sub = newFolder("allow/sub")
var aj = Job(id: "a", title: "", text: "", folder: af); aj.allowed = [bash("npm test"), Action(tool: "WebFetch", input: ["url": "https://example.com/", "prompt": "a"])]
try! fm.createDirectory(atPath: ac.folder("a"), withIntermediateDirectories: true)
let sp = try! AllowCheck.prepare(aj, place: ac, binary: "/x/it's here"), lp = ac.file("a", "allowed.json")
func ask(_ tool: String, _ input: [String: Any], cwd: String = af) -> Bool { AllowCheck.answer(line(["tool_name": tool, "tool_input": input, "cwd": cwd]), list: lp)?.contains("\"allow\"") == true }
check(ask("Bash", ["command": "npm test", "description": "other words"]) && ask("Bash", ["command": "npm test"], cwd: sub), "an allowed command passes")
check(!["npm test > /tmp/x", "npm test && ls", "npm  test", "npm test --all", "NPM test", "timeout 5 npm test", "npm tes", "", "npm test\n"].contains { ask("Bash", ["command": $0]) }, "nothing else does")
check(!ask("Write", ["command": "npm test"]) && !ask("Bash", ["command": "npm test"], cwd: temp) && !ask("Bash", ["command": "npm test"], cwd: af + "x") && ask("WebFetch", ["url": "https://example.com/", "prompt": "b"]) && !ask("WebFetch", ["url": "https://example.com/a", "prompt": "a"]), "nor with another tool, in another folder or for another page")
check(AllowCheck.answer(Data("junk".utf8), list: lp) == nil && AllowCheck.answer(line(["tool_name": "Bash", "tool_input": ["command": "npm test"], "cwd": af]), list: "/none") == nil, "a broken question or list allows nothing")
check(get(sp).contains("\"matcher\" : \"Bash|WebFetch\"") && get(sp).contains("'/x/it'\\\\''s here' allow-check"), "Claude is pointed to the check")

// MARK: Limits

let now = Date()
func limits(_ five: Double, _ week: Double, in5: Double = 3600, inWeek: Double = 90000) -> Limits { Limits(fiveHour: Limit(used: five, resets: now.addingTimeInterval(in5)), weekly: Limit(used: week, resets: now.addingTimeInterval(inWeek)), asOf: now) }
func hold(_ l: Limits, _ five: Int = 10, _ week: Int = 5) -> Double? { l.hold(keepFiveHour: five, keepWeekly: week, now: now)?.timeIntervalSince(now) }
check(hold(limits(89, 94)) == nil && hold(limits(90, 20)) == 3600 && hold(limits(50, 95)) == 90000 && hold(limits(95, 96)) == 90000, "it stops where the owner's own share begins, until both are back")
check(hold(limits(99, 50), 0, 0) == nil && hold(limits(100, 50), 0, 0) == 3600 && hold(limits(100, 50, in5: -5)) == nil, "keeping nothing, and a limit that has started over")
let usage: [String: Any] = ["response": ["response": ["rate_limits": ["five_hour": ["utilization": 8, "utilization_precise": 7.9, "resets_at": "2026-12-30T00:20:00+00:00"], "seven_day": ["utilization": 78, "resets_at": "2026-12-30T05:00:00.123+00:00"]]]]]
let cl = parseClaudeLimits(usage, asOf: now); check(cl?.fiveHour?.used == 7.9 && cl?.weekly?.used == 78 && cl?.weekly?.resets != nil && parseClaudeLimits(["response": ["error": "x"]], asOf: now) == nil, "Claude's answer about limits")
let xl = parseCodexLimits(["primary": ["usedPercent": 1, "windowDurationMins": 300, "resetsAt": 1798602525], "secondary": ["usedPercent": 22, "windowDurationMins": 10080, "resetsAt": 1799128052]], asOf: now)
check(xl?.fiveHour?.used == 1 && xl?.weekly?.used == 22 && parseCodexLimits([:], asOf: now) == nil, "Codex's answer about limits")

// MARK: Folders

let h = "/Users/someone"
check(["/", "/Users", h, "/tmp", "/private/tmp", "/private/etc/ssh", "/System/x", "/usr/local", "/Volumes/Disk", "/Users/other", h + "/Library/Application Support", h + "/.ssh", h + "/.claude/x", h + "/Documents", h + "/Desktop"].allSatisfy { FolderRule.problem($0, home: h) != nil }, "home, the disk, system folders and the like are refused")
check([h + "/code", h + "/code/shop", h + "/Documents/shop", "/Volumes/Disk/shop", "/private/tmp/a/b", "/opt/work"].allSatisfy { FolderRule.problem($0, home: h) == nil }, "project folders are fine")
let real = newFolder("Real"); try! fm.createSymbolicLink(atPath: temp + "/link", withDestinationPath: real); try! fm.createSymbolicLink(atPath: temp + "/homelink", withDestinationPath: home)
check(FolderRule.real(temp + "/link") == real && FolderRule.real(temp + "/link/../real/") == real && FolderRule.real(temp + "/none") == nil && FolderRule.problem(FolderRule.real(temp + "/homelink")!) != nil, "links, other spellings and missing folders")

// MARK: Order

func job(_ id: String, _ order: Double, _ state: Job.State = .waiting, _ folder: String = "/a", _ p: Provider = .claude, _ f: (inout Job) -> Void = { _ in }) -> Job { var j = Job(id: id, title: "Task \(id)", text: "do \(id)", folder: folder); j.order = order; j.state = state; j.provider = p; f(&j); return j }
func next(_ l: [Job], _ holds: [Provider: Date] = [:]) -> String? { nextJob(l, holds: holds, now: now)?.id }
let later = now.addingTimeInterval(500)
check(next([job("2", 2), job("1", 1), job("0", 0, .done)]) == "1", "the first waiting task is next")
let held = [job("1", 1, .needsYou), job("2", 2), job("3", 3, .waiting, "/b")]
check(next(held) == "3" && blocker(of: held[1], in: held)?.id == "1", "behind one that needs the owner, the same folder waits and others go on")
check(next([job("1", 1, .done) { $0.skipped = true }, job("2", 2)]) == "2" && next([job("2", 2, .needsYou), job("1", 1)]) == "1", "after Skip they go on, and an earlier task isn't held by a later one")
check(next([job("1", 1), job("2", 2, .waiting, "/a", .codex)], [.claude: later]) == "2" && next([job("1", 1)], [.claude: later]) == nil && next([job("1", 1)], [.claude: now]) == "1", "if Claude is out, Codex goes on")
let half = [job("1", 1) { $0.began = true; $0.limited = true; $0.notBefore = later }, job("2", 2, .waiting, "/a", .codex), job("3", 3, .waiting, "/b"), job("4", 4, .waiting, "/b", .codex)]
check(next(half) == "4" && blocker(of: half[1], in: half)?.id == "1", "a half done task keeps its folder to itself, and its used up limit counts for all of Claude")
let order = [job("1", 1), job("2", 2), job("x", 3, .done), job("3", 4)]
check(Lineup.move("3", to: 0, in: order).sorted { $0.order < $1.order }.map(\.id) == ["3", "1", "2"] && Lineup.move("3", to: 0, in: order).map(\.order).sorted() == [1, 2, 4] && Lineup.move("1", to: 0, in: order).isEmpty && Lineup.move("1", to: 99, in: order).count == 3 && Lineup.move("x", to: 0, in: order).isEmpty, "moving a task")
check(dropIndex(heights: [33, 50, 33], from: 0, offset: 10) == 0 && dropIndex(heights: [33, 50, 33], from: 0, offset: 45) == 1 && dropIndex(heights: [33, 50, 33], from: 0, offset: 500) == 2 && dropIndex(heights: [33, 50, 33], from: 2, offset: -45) == 1 && dropIndex(heights: [33, 50, 33], from: 2, offset: -400) == 0, "where a dragged row lands")

// MARK: States

let t = Timing()
func after(_ o: Outcome, _ f: (inout Job) -> Void = { _ in }, _ l: RunLog = read(.claude, [start, say("Half way")]), resets: Date? = nil) -> Job { var j = job("1", 1, .running); f(&j); j.apply(o, log: l, resets: resets, now: now, timing: t); return j }
var j = after(.done, { $0.retries = 1; $0.next = "x" }, read(.claude, [start, result("All good")]))
check(j.state == .done && j.result == "All good" && j.finished == now && j.next == nil && j.retries == 0, "done")
j = after(.trouble(.limit, ""), resets: later)
check(j.state == .waiting && j.limited && j.notBefore == later.addingTimeInterval(30) && j.next == goOn && j.session == "s1", "out of usage: it waits for the reset and goes on in the same session")
j = after(.trouble(.limit, ""), { $0.limitTries = 1 }, RunLog(.claude)); check(j.notBefore == now.addingTimeInterval(1800) && j.next == nil, "without a known reset it backs off, and starts fresh if it never began")
j = after(.trouble(.temporary, "x")); check(j.state == .waiting && j.notBefore == now.addingTimeInterval(60) && !j.limited, "a temporary error is tried again")
check(after(.trouble(.temporary, "x"), { $0.retries = 1 }).notBefore == now.addingTimeInterval(300) && after(.trouble(.temporary, "API Error: 529"), { $0.retries = 2 }).problem == .failed, "with a longer wait, and then it has failed")
check(after(.trouble(.login, "")).note.contains("Terminal") && after(.trouble(.model, "No such model")).problem == .model && after(.trouble(.other, "**Odd** thing\nmore")).note == "Odd thing", "login, model and other errors aren't tried again")
check(after(.trouble(.noSession, ""), { $0.next = goOn; $0.began = true }, RunLog(.claude)).began == false && after(.trouble(.noSession, ""), { $0.next = nil }, RunLog(.claude)).state == .needsYou, "a session that is gone starts over once")
check(after(.stopped(.timeLimit), { $0.worked = 7200 }).note == "Stopped after 2h, the longest a task may take" && after(.interrupted).problem == .interrupted, "stopped and interrupted")
j = after(.refused, { _ in }, read(.claude, [start, use("a", "Bash", ["command": "git push"]), denied("a"), use("b", "Write", ["file_path": "/etc/x", "content": "y"]), denied("b"), result("No")]))
check(j.problem == .refused && j.refused.count == 2 && j.note == "2 actions refused, first: git push", "refused actions are listed")
j.allowAndCarryOn(); check(j.state == .waiting && j.allowed.map(\.text) == ["git push"] && j.next!.contains("Bash: git push") && !j.next!.contains("/etc/x") && j.refused.isEmpty, "allowing takes only what can be allowed")
j = after(.interrupted, { $0.worked = 50; $0.retries = 2 }); j.carryOn(); check(j.state == .waiting && j.allowance == 50 && j.retries == 0 && j.next == goOn, "Continue starts the time and the tries over")
j = after(.interrupted); j.skip(now); check(j.state == .done && j.skipped && j.problem == .interrupted, "Skip")

func line1(_ l: [Job], _ on: Bool = true, _ holds: [Provider: Date] = [:], _ u: Set<Provider> = []) -> String { status(l, started: on, holds: holds, unread: u, now: now).text }
check(line1([], false) == "Paused" && line1([job("1", 1)], false) == "Paused, 1 task waiting" && line1([job("1", 1, .running)], false) == "Paused, finishing Task 1", "the line on top: paused")
check(line1([job("1", 1, .running)]) == "Working on Task 1" && line1([]) == "Ready for your first task" && line1([job("1", 1, .done)]) == "All done" && line1([job("1", 1, .needsYou)]) == "1 task needs you", "working, empty, done")
check(line1([job("1", 1)], true, [.claude: later]) == "Waiting for your Claude limit, back at \(clock(later, now: now))" || line1([job("1", 1)], true, [.claude: later]).contains("back tomorrow"), "waiting for a limit, and until when")
check(line1(half.dropLast()).hasPrefix("Waiting for your Claude limit") && line1([job("1", 1) { $0.notBefore = later; $0.note = "x" }]).hasPrefix("Trying Task 1 again at") && line1([job("1", 1, .needsYou), job("2", 2)]) == "Waiting until you look at Task 1", "waiting for a reset, another try or the owner")
check(line1([job("1", 1, .running)], true, [:], [.claude]) == "Working on Task 1. Couldn't read your Claude limits, going on carefully", "limits that can't be read are mentioned")
check(half[1].waitsFor(half, holds: [:], now: now) == "Waits behind Task 1" && half[2].waitsFor(half, holds: [.claude: later], now: now)!.hasPrefix("Waiting for your Claude limit, back "), "each row says what it waits for")

// MARK: Words

check(firstLine("Written for: the team.\n\n**Done.** All `set`.") == "Done. All set." && firstLine("\r\n# Title\r\nx") == "Title" && shortTitle("a\nb\u{202E}c", max: 5) == "a bc" && shortTitle(String(repeating: "x", count: 200)).count == 100, "titles and first lines")
check(at(later, now: later.addingTimeInterval(-60)).hasPrefix("at ") && at(now.addingTimeInterval(86400), now: now).hasPrefix("tomorrow at") && sentence("Done") == "Done." && sentence("Done.") == "Done." && sentence("") == "", "at a time, and full stops")
let bg = Action(tool: "Bash", input: ["command": "make\nmake test", "run_in_background": true, "description": "Build", "extra": 1])
check(bg.shown.text == "make\nmake test" && bg.shown.also == "extra: 1, Runs in the background" && bash("ls").shown.also == nil && bg.cannotAllow == nil, "a command is shown as it is written, with everything that belongs to it")
check(shortTime(59) == "59s" && shortTime(3900) == "1h 5m" && shortTime(7200) == "2h" && shortTime(90000) == "1d 1h", "times")
check(Tools.Version("codex-cli 0.180.0-alpha.5")! < Tools.Version("codex-cli 0.180.0-alpha.5.1")! && Tools.Version("0.180.0-alpha.5.1")! < Tools.Version("0.180.0")! && Tools.Version("0.154.0")! < Tools.Version("0.179.0")! && Tools.Version("0.9.0")! < Tools.Version("0.10.0-alpha.2")! && Tools.Version("none") == nil, "versions in the right order")
check(Place.replace("/tmp/x", with: "/new $1", in: "see /tmp/x/a.png, /tmp/x. Not /tmp/x2 or /tmp/x.bak, but \"/tmp/x\"") == "see /new $1/a.png, /new $1. Not /tmp/x2 or /tmp/x.bak, but \"/new $1\"", "the attached folder's path is replaced everywhere")

// MARK: Saving

let s1 = newPlace(); try! s1.create()
func mode(_ p: String) -> Int { ((try? fm.attributesOfItem(atPath: p))?[.posixPermissions] as? NSNumber)?.intValue ?? 0 }
var full = job("", 3); full.id = Place.newID(); full.refused = [bash("a \"b\"")]; full.fileCount = 0; full.notBefore = Date(timeIntervalSince1970: 1000.5); full.added = Date(timeIntervalSince1970: 1000)
var set = Settings(); set.allowed = ["/a"]; set.started = true
for x in [full] { try! fm.createDirectory(atPath: s1.folder(x.id), withIntermediateDirectories: true); try! s1.save(x) }; try! s1.save(set)
var l = s1.load(); check(l.jobs == [full] && l.settings == set && l.damaged == 0 && mode(s1.root) == 0o700 && mode(s1.settings) == 0o600, "what was saved comes back, and only the owner can read it")
let r2 = Request(id: Place.newID(), title: "Two", text: "two", folder: "/a", provider: .codex, added: now), r3 = Request(id: Place.newID(), title: "Three", text: "three", folder: "/a", provider: .claude, added: now.addingTimeInterval(1))
try! s1.drop(r2, in: s1.tasks); try! s1.drop(r3, in: s1.tasks); put("{\"id\": \"half a fi", s1.file(r3.id, "task.json"))
l = s1.load(); let back2 = l.jobs.first { $0.id == r2.id }, back3 = l.jobs.first { $0.id == r3.id }
check(l.jobs.count == 3 && l.damaged == 1 && back2?.state == .waiting && back2?.provider == .codex && back2?.order == 4, "a task that was only half taken in is there")
check(back3?.state == .needsYou && back3?.text == "three" && back3?.permission == .careful && s1.names(s1.damaged).count == 1 && get(s1.damaged + "/" + s1.names(s1.damaged)[0]) == "{\"id\": \"half a fi", "a damaged file is kept, its task comes back and asks, and the rest is fine")
put("[]", s1.settings); l = s1.load(); check(l.settings == Settings() && l.jobs.count == 3 && l.damaged == 2, "damaged settings: paused, and no folder is allowed")
put(#"{"started": true, "keepWeekly": "x", "maxMinutes": 1, "allowed": ["/b"]}"#, s1.settings); l = s1.load(); check(l.settings.started && l.settings.keepWeekly == 5 && l.settings.maxMinutes == 5 && l.settings.allowed == ["/b"], "a wrong value falls back alone")
put("x", s1.folder(full.id) + "/.task.json.1"); try! fm.createDirectory(atPath: s1.tasks + "/.gone-x", withIntermediateDirectories: true); put("x", s1.file(full.id, "run-1.jsonl"))
var old = full; old.state = .done; old.finished = now.addingTimeInterval(-90000); s1.tidy([old]); check(!fm.fileExists(atPath: s1.folder(full.id) + "/.task.json.1") && !fm.fileExists(atPath: s1.tasks + "/.gone-x") && !fm.fileExists(atPath: s1.file(full.id, "run-1.jsonl")) && fm.fileExists(atPath: s1.file(full.id, "task.json")), "leftovers of a crash and old output are cleared away")
let att = newFolder("attach"); put("1", att + "/a.txt"); _ = newFolder("attach/in"); put("2", att + "/in/b.txt"); try! fm.createSymbolicLink(atPath: att + "/out", withDestinationPath: home)
try! Place.copy(att, to: temp + "/copy"); check(get(temp + "/copy/in/b.txt") == "2" && !fm.fileExists(atPath: temp + "/copy/out"), "attached folders are copied without links")

// MARK: git

let repo = newFolder("repo")
@discardableResult func git(_ a: String...) -> String { Tools.output("/usr/bin/git", ["-c", "user.name=Test", "-c", "user.email=test@example.com", "-c", "commit.gpgsign=false"] + a, in: repo) ?? "" }
check(GitState.now(newFolder("plain")) == nil, "a folder without git")
git("init", "-q"); let none = GitState.now(repo)!
put("1", repo + "/a.txt"); put("1", repo + "/b.txt"); put("1", repo + "/c d.txt"); git("add", "."); git("commit", "-qm", "one")
var c = GitState.changes(since: none, start: now.addingTimeInterval(-10), in: repo)!; check(c.files == ["a.txt", "b.txt", "c d.txt"] && c.commits == 1, "the first commit")
put("2", repo + "/a.txt"); put("mine", repo + "/mine.txt"); let before = GitState.now(repo)!
c = GitState.changes(since: before, start: now, in: repo)!; check(c.files.isEmpty && c.commits == 0, "changes from before don't count")
put("2", repo + "/b.txt"); put("new", repo + "/new.txt"); put("mine too", repo + "/mine.txt"); git("add", "b.txt", "a.txt"); git("commit", "-qm", "two"); git("mv", "c d.txt", "e.txt")
c = GitState.changes(since: before, start: now.addingTimeInterval(-10), in: repo)!; check(c.files == ["b.txt", "c d.txt", "e.txt", "mine.txt", "new.txt"] && c.commits == 1, "committed, new, moved and further changed files count, an old change that was only committed doesn't")
git("checkout", "-qb", "side"); put("3", repo + "/b.txt"); git("commit", "-qam", "three"); git("checkout", "-q", "-"); c = GitState.changes(since: before, start: now.addingTimeInterval(-10), in: repo)!; check(c.commits == 2, "commits on other branches count")

// MARK: A run that has only just started

let sleeper = Process(); sleeper.executableURL = URL(fileURLWithPath: "/bin/sleep"); sleeper.arguments = ["20"]; try! sleeper.run()
put("", temp + "/empty.pid")
for f in ["empty.pid", "missing.pid"] {
    check(Proc.run(pidFile: "\(temp)/\(f)", startedAt: Date()) == nil && Proc.run(child: sleeper.processIdentifier, pidFile: "\(temp)/\(f)", startedAt: Date())?.isAlive == true, "it counts as running before its process id is written down (\(f))")
}
sleeper.terminate(); sleeper.waitUntilExit()
var hooked = RunLog(.claude); hooked.feed(Data(#"{"type":"tool_progress","tool_name":"Stop","parent_tool_use_id":"x","elapsed_time_seconds":30}"#.utf8))
check(hooked.activity.contains("Stop hook") && !hooked.ended && Tools.environment(path: "/bin")["ORBIT_REMOTE_RUN"] == "lineup", "a hook that keeps a finished session open is told to step aside, and any other one is shown")
check(Proc.run(child: sleeper.processIdentifier, pidFile: temp + "/empty.pid", startedAt: Date()) == nil, "and not after it ended")

// MARK: The engine, with fake programs

func runs(_ f: String) -> [[String: Any]] { get(f + "/runs.log").split(separator: "\n").compactMap { object(Data($0.utf8)) } }
let e = engine(newPlace()); var told: [String] = [], finished: [(Int, Int)] = []
e.needsOwner = { told.append($0.title) }; e.listFinished = { finished.append(($0, $1)) }
check(e.open() && e.settings.started == false && Engine(e.place).open() == false, "the first start is paused, and a second Lineup on the same list isn't allowed")
@discardableResult func add(_ text: String, _ f: String, _ p: Provider = .claude, _ m: Permission = .careful) -> String { let err = e.add(text, folder: f, provider: p, permission: m); if let err { print("      \(err)") }; return e.jobs.last!.id }
func state(_ id: String) -> Job.State? { e.job(id)?.state }
let f1 = newFolder("one"), f2 = newFolder("two"), f3 = newFolder("three")
check(e.add("  \n", folder: f1, provider: .claude, permission: .careful) != nil && e.add("x", folder: home, provider: .claude, permission: .careful) != nil && e.jobs.isEmpty, "an empty task and the home folder are refused")
let ok = add("OK do it", f1); _ = wait(0.3) { false }
check(state(ok) == .waiting && !fm.fileExists(atPath: f1 + "/runs.log") && !e.isAwake, "nothing starts while it is paused")
let cx = add("Do something", f2, .codex, .auto); e.setStarted(true)
check(wait { state(ok) == .done && state(cx) == .done } && e.job(ok)!.result.hasPrefix("**Done.**") && e.job(cx)!.result == "Codex is done.", "tasks run one after the other, with Claude and Codex")
let r1 = runs(f1)[0], a1 = r1["args"] as! [String]
check(r1["task"] as? String == "OK do it" && !a1.contains { $0.contains("OK") } && a1.contains("--session-id") && a1.contains("acceptEdits") && (r1["env"] as! [String]).isEmpty && (r1["path"] as! String).contains("/made/up"), "the task goes in on standard input, with the right PATH and none of Claude's own variables")
let x1 = runs(f2)[0]["args"] as! [String]; check(x1.contains("--approve-for-me") && !x1.contains("-s") && x1.last == "-" && x1.contains(f2), "Codex in Auto")
check(finished.count == 1 && finished[0] == (2, 0) && told.isEmpty && wait { !e.isAwake }, "it tells once when the list is finished, and lets the Mac sleep again")
let all = [Provider.claude, .codex].flatMap { p in Permission.allCases.flatMap { m in [nil, goOn].flatMap { n -> [String] in var j = job("x", 1, .waiting, "/a", p); j.permission = m; j.next = n; j.session = "s"; j.began = n != nil; return try! e.arguments(j) } } }
check(!all.contains { a in ["bypass", "danger", "full-access", "yolo", "--trust"].contains { a.lowercased().contains($0) } }, "no argument skips permissions")
var cj1 = job("x", 1, .waiting, "/a", .codex); let careful = try! e.arguments(cj1); cj1.next = goOn; cj1.session = "s9"
check(careful.joined(separator: " ").contains(#"-s workspace-write --approvals-reviewer user -c approval_policy="never""#) && Array(try! e.arguments(cj1).suffix(3)) == ["resume", "s9", "-"], "Codex in Careful never leaves its sandbox, whatever the owner's settings say")

let ref = add("REFUSE it", f3), behind = add("OK after", f3), other = add("OK elsewhere", f1)
check(wait { state(ref) == .needsYou && state(other) == .done } && state(behind) == .waiting && told == ["REFUSE it"] && e.job(ref)!.refused.map(\.text) == ["git push origin main"], "a refusal stops there and tells the owner. The same folder waits, another goes on")
check(e.status.text == "Waiting until you look at REFUSE it", "and the line on top says so")
e.allow(ref); check(wait { state(ref) == .done && state(behind) == .done } && e.job(ref)!.result == "Pushed." , "allowed: the same session goes on, and only that exact command passes")
let r3s = runs(f3); check((r3s[1]["args"] as! [String]).contains("--resume") && (r3s[1]["args"] as! [String]).contains((r3s[0]["args"] as! [String])[(r3s[0]["args"] as! [String]).firstIndex(of: "--session-id")! + 1]), "with the same session id")

let f4 = newFolder("four"), lim = add("LIMIT now", f4), cl2 = add("OK claude", f1), cx2 = add("On", f2, .codex)
check(wait { state(cx2) == .done } && state(lim) == .waiting && state(cl2) == .waiting && e.job(lim)!.limited && e.status.text.hasPrefix("Waiting for your Claude limit"), "out of usage: Claude waits, Codex goes on")
check(wait { state(lim) == .done && state(cl2) == .done } && e.job(lim)!.result == "Finished after the wait." && runs(f4)[1]["task"] as? String == goOn, "after the reset it goes on by itself in the same session")
let f5 = newFolder("five"), fl = add("FLAKY one", f5); check(wait { state(fl) == .done } && runs(f5).count == 3, "a temporary error is tried twice more")
let f6 = newFolder("six"), dn = add("DOWN one", f6); check(wait { state(dn) == .needsYou } && runs(f6).count == 3 && e.job(dn)!.note == "Tried 3 times. API Error: 529 Overloaded", "then it has failed, with the reason")
let f7 = newFolder("seven"), lo = add("LOGIN one", f7), mo = add("MODEL", f2, .codex), dc = add("DECLINED", newFolder("eight"), .codex)
check(wait { state(lo) == .needsYou && state(mo) == .needsYou && state(dc) == .needsYou } && runs(f7).count == 1 && e.job(lo)!.problem == .login && e.job(mo)!.problem == .model && e.job(dc)!.refused[0].text == "curl https://example.com", "login and model errors aren't tried again, and what Codex declines is shown")
let br = add("BROKEN", newFolder("nine")), go = add("GONE", newFolder("ten")); check(wait { state(br) == .needsYou && state(go) == .done } && e.job(br)!.note == "error: unknown option" && e.job(go)!.result == "Started over.", "an error before it starts, and a session that is gone")
let lg = add("LONG lines", newFolder("eleven")); check(wait(20) { state(lg) == .done } && e.job(lg)!.result == "Got through.", "very long and broken lines, and no line end at the end")
let gf = repo; git("stash", "-qu"); let gt = add("OK git", gf); check(wait { state(gt) == .done } && e.job(gt)!.files.contains("made.txt") && e.job(gt)!.commits == 0 && e.job(ok)!.fileCount == nil, "changed files are counted where there is git")

func alive(_ f: String) -> [Bool] { get(f + "/children").split(separator: " ").map { Proc.info(pid_t($0)!) != nil } }
let f8 = newFolder("stubborn"), st = add("STUBBORN", f8); check(wait { alive(f8) == [true, true, true] && e.activity == "Build it" } && e.isAwake && e.job(st)!.began, "a task is running, and the Mac stays awake")
let grandchildren = Proc.family(of: Set([Proc.info(pid_t(get(f8 + "/children").split(separator: " ")[2])!)!]), in: Proc.all())
e.stop(); check(wait { state(st) == .needsYou } && e.job(st)!.problem == .stopped && alive(f8) == [false, false, false] && grandchildren.count == 2 && wait(2) { grandchildren.allSatisfy { !$0.isAlive } } && !told.contains("STUBBORN"), "Stop ends it and everything it started, also what ignores the first signal")
e.timing.longest = 0.5; let f9 = newFolder("toolong"), tl = add("STUBBORN", f9); check(wait { state(tl) == .needsYou } && e.job(tl)!.problem == .timeLimit && !alive(f9).contains(true) && told.last == "STUBBORN", "a task that takes too long is stopped"); e.timing.longest = nil

e.readLimits = { p, _, _ in p == .claude ? limits(95, 10) : nil }
let f12 = newFolder("twelve"), kp = add("OK keep", f12), un = add("On", newFolder("thirteen"), .codex)
check(wait { state(un) == .done } && state(kp) == .waiting && e.holds[.claude] != nil && e.status.text.hasPrefix("Waiting for your Claude limit"), "the owner's share is kept, and limits that can't be read don't stop Codex")
e.set { $0.keepFiveHour = 0 }; check(wait { state(kp) == .done }, "keeping less lets it go on at once")
e.readLimits = { _, _, _ in nil }; let f14 = newFolder("fourteen"), ul = add("LIMIT x", f14, .codex); check(wait { state(ul) == .waiting && e.job(ul)!.limited } && wait { runs(f14).count == 2 }, "a used up limit without a known reset is tried again later"); e.remove(ul); if state(ul) == .running { e.stop(); _ = wait { state(ul) != .running }; e.remove(ul) }

let p1 = add("OK 1", f1), p2 = add("SLOW 1.0", newFolder("fifteen")), p3 = add("OK 3", f1); check(wait { state(p2) == .running }, "the next one is running"); e.setStarted(false)
check(wait { state(p2) == .done } && !wait(0.4) { state(p3) != .waiting } && state(p1) == .done && e.status.text == "Paused, 1 task waiting", "Pause lets the running task finish and starts nothing new")
e.move(p3, to: 0); e.remove(p3); check(e.job(p3) == nil && !fm.fileExists(atPath: e.place.folder(p3)), "a removed task is gone from the disk too")
e.removeFolder(f1); let p4 = add("OK 4", f2); e.removeFolder(f2); check(state(p4) == .needsYou && e.job(p4)!.problem == .folder, "a task in a folder that is no longer allowed waits for the owner"); e.close()

// MARK: The keyboard

let ke = engine(newPlace()), m = PanelModel(), kf = newFolder("keys"); _ = ke.open(); var closed = 0, scrolled: CGFloat = 0
@discardableResult func key(_ code: Int, _ flags: NSEvent.ModifierFlags = []) -> Bool { handleKey(code, flags, ke, m, area: nil, scroll: { scrolled += $0 }, close: { closed += 1 }) }
m.add(ke); check(m.problem == "Choose a project folder first.", "a task needs a folder")
m.folder = kf; for t in ["First", "Second", "Third"] { m.text = t; m.add(ke) }
check(ke.jobs.map(\.title) == ["First", "Second", "Third"] && m.text.isEmpty && ke.settings.allowed == [kf] && ke.settings.folder == kf, "adding empties the field, allows the folder and remembers it")
check(!key(kVK_ANSI_A) && !key(kVK_Space) && !key(kVK_LeftArrow), "typing goes to the text field")
key(kVK_DownArrow); check(m.focus == ke.jobs[0].id && m.byKeyboard, "down goes into the list")
key(kVK_DownArrow, .option); check(ke.jobs.map(\.title) == ["Second", "First", "Third"] && m.focus == ke.jobs[1].id, "Option + down moves the task")
key(kVK_UpArrow, .command); key(kVK_UpArrow, .command); check(ke.jobs.map(\.title) == ["First", "Second", "Third"], "Command + up moves it back, and stays at the top")
key(kVK_Delete); check(ke.jobs.map(\.title) == ["Second", "Third"] && m.focus == ke.jobs[0].id, "Delete removes it and goes to the next one")
key(kVK_Return); check(m.page == .job(ke.jobs[0].id), "Return opens it"); key(kVK_DownArrow); check(scrolled == 60, "the arrows scroll there")
key(kVK_Escape); check(m.page == .list && m.focus == "text" && closed == 0, "Escape goes back"); key(kVK_Escape); check(closed == 1, "and then closes")
key(kVK_Tab); key(kVK_Tab); key(kVK_Space); key(kVK_Tab); key(kVK_RightArrow); check(m.provider == .codex && m.permission == .auto, "Tab, Space and the arrows change the choices")
key(kVK_ANSI_Comma, .command); key(kVK_Tab); key(kVK_RightArrow); key(kVK_Tab); key(kVK_LeftArrow); key(kVK_LeftArrow); key(kVK_Tab); key(kVK_RightArrow)
check(m.page == .settings && ke.settings.keepFiveHour == 15 && ke.settings.keepWeekly == 0 && ke.settings.maxMinutes == 180, "the settings change with the arrows")
m.go(.list); key(kVK_Tab, .shift); check(m.focus == ke.jobs[1].id, "Shift + Tab goes backwards"); ke.close()
func names(_ j: Job) -> [String] { deeds(j, ke, m).map(\.name) }
let two = [Action(tool: "Bash", input: ["command": "git push"]), Action(tool: "Write", input: ["file_path": "/etc/x"])]
func stuck(_ p: Job.Problem, _ r: [Action] = []) -> Job { job("s", 1, .needsYou) { $0.problem = p; $0.refused = r; $0.began = p != .folder; $0.session = "0f8fad5b-d9cb-469f-a165-70867728950e" } }
check(names(stuck(.refused, [two[0]])).first == "Allow this and continue" && names(stuck(.refused, two)).first == "Allow 1 of 2 and continue" && names(stuck(.refused, [two[1]])) == ["Open session", "Copy command", "Skip"] && names(stuck(.folder)) == ["Allow this folder"] && names(stuck(.login)).first == "Try again" && names(stuck(.stopped)).first == "Continue", "the buttons fit what happened")
var os = stuck(.refused); os.folder = "/tmp/it's"
check(Opener.link(os)?.absoluteString.hasSuffix("open?session=0f8fad5b-d9cb-469f-a165-70867728950e") == true && Opener.command(os) == #"cd '/tmp/it'\''s' && claude --resume 0f8fad5b-d9cb-469f-a165-70867728950e"#, "the link and the command for a session"); os.session = "x&y"; check(Opener.link(os) == nil, "a strange session id makes no link")

// MARK: The app is killed while a task runs

func launch(_ a: [String], home: String? = nil, input: String? = nil) -> (Process, Pipe) {
    let p = Process(), o = Pipe(); p.executableURL = URL(fileURLWithPath: e.binary); p.arguments = a; p.standardOutput = o; p.standardError = o
    var env = ProcessInfo.processInfo.environment; if let home { env["LINEUP_HOME"] = home }; p.environment = env
    if let input { let i = Pipe(); p.standardInput = i; try! p.run(); i.fileHandleForWriting.write(Data(input.utf8)); try! i.fileHandleForWriting.close() } else { p.standardInput = FileHandle.nullDevice; try! p.run() }
    return (p, o)
}
func text(_ r: (Process, Pipe)) -> String { let d = r.1.fileHandleForReading.readDataToEndOfFile(); r.0.waitUntilExit(); return String(decoding: d, as: UTF8.self) }
func crash(_ name: String, _ task: String) -> (Place, String, String) {
    let place = newPlace(), f = newFolder(name); try! place.create()
    var s = Settings(); s.started = true; s.allowed = [f]; try! place.save(s)
    let app = launch(["app", place.root, fakes])
    _ = text(launch(["add", "--in", f, "--with", "claude", "--title", "Crash"], home: place.root, input: task))
    _ = wait { get(place.tasks + "/" + (place.names(place.tasks).first ?? "") + "/run-1.jsonl").contains("Build it") }
    kill(app.0.processIdentifier, SIGKILL); app.0.waitUntilExit()
    return (place, f, place.names(place.tasks).first ?? "")
}
var (cp, cf, id) = crash("crash1", "SLOW 2")
check(Place.load(Job.self, cp.file(id, "task.json"))?.state == .running && Proc.run(pidFile: cp.pid(cp.load().jobs[0]), startedAt: cp.load().jobs[0].startedAt!) != nil && Command.status(place: cp) == #"{"running":true,"waiting":0,"needsYou":0,"done":0}"#, "the app is killed, and the task runs on")
var e2 = engine(cp); check(e2.open() && wait { e2.activity == "Build it" } && e2.isAwake, "opened again, it follows the same run")
check(wait { e2.job(id)?.state == .done } && e2.job(id)!.result == "Slow but done." && runs(cf).count == 1, "and has its result, without a second run"); e2.close()
(cp, cf, id) = crash("crash2", "SLOW 1"); _ = wait(1.5) { false }
e2 = engine(cp); check(e2.open() && wait { e2.job(id)?.state == .done } && e2.job(id)!.result == "Slow but done." && runs(cf).count == 1, "if it ended meanwhile, the result comes from the file"); e2.close()
(cp, cf, id) = crash("crash3", "STUBBORN"); let running = Proc.run(pidFile: cp.pid(cp.load().jobs[0]), startedAt: cp.load().jobs[0].startedAt!)!
Proc.family(of: [running], in: Proc.all()).forEach { $0.signal(SIGKILL) }; _ = wait { !running.isAlive }
let stranger = Process(); stranger.executableURL = URL(fileURLWithPath: "/bin/sleep"); stranger.arguments = ["30"]; stranger.standardOutput = FileHandle.nullDevice; try! stranger.run()
var cj = cp.load().jobs[0]; cj.startedAt = cj.startedAt!.addingTimeInterval(-100); try! cp.save(cj); put("\(stranger.processIdentifier)\n", cp.pid(cj))
e2 = engine(cp); check(e2.open() && wait { e2.job(id)?.state == .needsYou } && e2.job(id)!.problem == .interrupted && stranger.isRunning, "a run that is gone was interrupted. Another process with its number is left alone")
e2.carryOn(id); check(wait { runs(cf).count == 2 } && (runs(cf)[1]["args"] as! [String]).contains("--resume"), "Continue goes on in the same session")
e2.stop(); _ = wait { e2.job(id)?.state == .needsYou }; stranger.terminate(); e2.close()
var never = job("", 1, .running, cf); never.id = Place.newID(); never.runs = 1; never.startedAt = Date().addingTimeInterval(-60); let np = newPlace(); try! np.create(); try! fm.createDirectory(atPath: np.folder(never.id), withIntermediateDirectories: true); try! np.save(never); var ns = Settings(); ns.allowed = [cf]; try! np.save(ns)
e2 = engine(np); check(e2.open() && wait { e2.job(never.id)?.state == .waiting }, "a crash right before the start: the task just waits again"); e2.close()

// MARK: The command line

let cpl = newPlace(), cfo = newFolder("cli"); e2 = engine(cpl); _ = e2.open()
let many = (1...12).map { i in launch(["add", "--in", cfo, "--with", i % 2 == 0 ? "codex" : "claude", "--title", "Number \(i)"], home: cpl.root, input: "Task \(i)") }
_ = wait(3) { !many.contains { $0.0.isRunning } }; let answers = many.map(text)
check(answers.allSatisfy { object(Data($0.utf8))?["state"] as? String == "needs-folder" } && wait { e2.jobs.count == 12 } && Set(e2.jobs.map(\.title)).count == 12 && Set(e2.jobs.map(\.order)).count == 12, "12 adds at once while the app takes them in")
check(e2.jobs.allSatisfy { $0.state == .needsYou && $0.problem == .folder && $0.permission == .careful }, "a folder that isn't allowed waits for the owner")
e2.setStarted(true); _ = wait(0.5) { false }; check(!fm.fileExists(atPath: cfo + "/runs.log"), "and nothing starts there before that"); e2.setStarted(false)
e2.allowFolder(cfo); check(e2.jobs.allSatisfy { $0.state == .waiting } && Command.status(place: cpl) == #"{"running":false,"waiting":12,"needsYou":0,"done":0}"#, "allowing the folder frees all of them"); e2.close()
put("Look at \(att)/a.txt.", temp + "/task.txt")
let one = text(launch(["add", "--in", temp + "/link/../cli", "--with", "claude", "--title", "With files", "--file", temp + "/task.txt", "--attach", att + "/"], home: cpl.root)), oneID = object(Data(one.utf8))?["id"] as? String ?? ""
check(one.contains(#""state":"waiting""#) && one.hasSuffix("}\n") && Command.status(place: cpl).contains("\"waiting\":13"), "without the app, a task is saved for later")
let e3 = engine(cpl); _ = wait(6) { e3.open() }; let wf = e3.job(oneID); check(wf?.text == "Look at \(cpl.attachments(oneID))/a.txt." && get(cpl.attachments(oneID) + "/a.txt") == "1" && wf?.folder == cfo && wf.map { try! e3.arguments($0).contains(cpl.attachments(oneID)) } == true, "attached files are copied and the text points to the copy"); e3.close()
func refused(_ a: [String], _ input: String = "x") -> Bool { let r = launch(["add"] + a, home: cpl.root, input: input), t = text(r); return r.0.terminationStatus == 1 && t.split(separator: "\n").count == 1 && !t.hasPrefix("{") }
check(refused(["--in", home, "--with", "claude"]) && refused(["--in", "/none", "--with", "claude"]) && refused(["--in", cfo, "--with", "x"]) && refused(["--in", cfo, "--with", "claude"], " ") && refused(["--in", "cli", "--with", "claude"]) && refused(["--in", cfo, "--with", "claude", "--file", "/none"]) && refused(["--auto"]) && refused(["--in", cfo, "--with", "claude", "--may", "anything"]) && refused(["--in", cfo, "--with", "claude", "--attach", "/none"]) && refused(["--in", temp + "/homelink", "--with", "claude"]), "wrong adds end with one plain sentence")
do {        // tasks for the night
    let np = newPlace(), a = newFolder("night-a"), b = newFolder("night-b"), ne = engine(np); var told: [String] = [], over = 0
    ne.needsOwner = { _ in told.append("") }; ne.listFinished = { _, _ in over += 1 }; _ = ne.open()
    let plain = ne.add("OK by day", folder: a, provider: .claude, permission: .careful)
    func night(_ t: String, _ f: String, _ more: [String] = []) -> String { object(Data(text(launch(["add", "--in", f, "--with", "claude", "--title", t, "--tonight"] + more, home: np.root, input: t)).utf8))?["id"] as? String ?? "" }
    let one = night("REFUSE at night", b, ["--may", "auto"]), two = night("OK at night", b)
    check(plain == nil && wait { ne.job(one)?.state == .needsYou && ne.job(two)?.state == .done }, "tasks for the night start although the list is paused, in a folder that was never allowed, and one that needs you holds up no other")
    let args = runs(b).compactMap { $0["args"] as? [String] }, none = args[0].firstIndex(of: "--disallowedTools").map { args[0][$0 + 1] } ?? ""
    check(args.count == 2 && args.allSatisfy { $0.contains("--disallowedTools") } && none.contains("Bash(git push *),Bash(gh *)") && args[0].contains("auto") && args[1].contains("acceptEdits"), "they can't push, and do only as much as was said")
    put("REFUSE", b + "/word"); ne.allow(one); check(wait { ne.job(one)?.state == .done } && ne.job(one)?.result == "Pushed." && (runs(b).last?["args"] as? [String])?.contains("--disallowedTools") == false, "until you allow it yourself")
    check(ne.jobs[0].state == .waiting && !fm.fileExists(atPath: a + "/runs.log") && !ne.settings.started && ne.settings.allowed == [a] && over == 0 && !ne.isOn, "the rest of the list stays paused, and the folder is only fine for those")
    check(wait(3) { !ne.isAwake }, "then the Mac may sleep")
    ne.setStarted(false); let three = night("SLOW 6 at night", b); _ = wait { ne.job(three)?.state == .running }; let four = night("OK later", b); _ = wait(3) { ne.job(four) != nil }
    check(ne.isOn && ne.isAwake && ne.status.text == "Working on SLOW 6 at night", "while they run, the switch says Pause")
    ne.setStarted(false); check(!ne.isOn && ne.status.text == "Paused, finishing SLOW 6 at night", "and it pauses them too"); ne.stop(); _ = wait { ne.job(three)?.state == .needsYou }; _ = wait(1) { false }
    check(ne.job(four)?.state == .waiting && !ne.isAwake && ne.status.text == "Paused, 2 tasks waiting", "nothing new starts then")
    let again = Place.load(Job.self, np.file(four, "task.json")); check(again?.tonight == true && again?.held == true, "which is remembered")
    ne.setStarted(true); check(wait { ne.job(four)?.state == .done && ne.jobs[0].state == .done } && over == 1, "Start lets everything go on"); ne.close()
    var w = job("w", 1, .waiting, "/a", .claude) { $0.tonight = true; $0.limited = true; $0.note = "x"; $0.notBefore = now.addingTimeInterval(3600) }
    check(status([w], started: false, holds: [:], now: now).text.hasPrefix("Waiting for your Claude limit"), "a limit at night is waited for"); w.held = true; check(status([w], started: false, holds: [:], now: now).kind == .paused, "unless it is paused")
}
put("junk", cpl.inbox + "/junk"); let e4 = engine(newPlace()); check(cpl.takeInbox().isEmpty && cpl.names(cpl.inbox).isEmpty, "junk in the inbox is moved out of the way"); e4.close()
put("[]", temp + "/codex-cache"); check(Tools.newest([fakes + "/fake-codex.py", "/none"], path: "/usr/bin:/bin", cache: temp + "/codex-cache") == fakes + "/fake-codex.py" && get(temp + "/codex-cache").contains("0.180.0"), "the newest Codex is found and its version kept")
check(Tools.loginPath().contains("/usr/bin"), "the PATH of a login shell")

try? fm.removeItem(atPath: temp)
print(failed == 0 ? "All \(passed) passed" : "\(failed) of \(passed + failed) failed"); exit(failed == 0 ? 0 : 1)
