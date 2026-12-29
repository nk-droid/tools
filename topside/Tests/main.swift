import Foundation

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

print(failed == 0 ? "All passed" : "\(failed) failed"); exit(failed == 0 ? 0 : 1)
