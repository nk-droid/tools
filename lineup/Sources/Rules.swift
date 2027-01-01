import Foundation

// Everything here only decides. Nothing is started, saved or shown.

// MARK: Folders

enum FolderRule {
    /// The real path of a folder: links resolved, spelled as on the disk. Nil if there is no such folder.
    static func real(_ path: String) -> String? {
        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        var buf = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        guard fcntl(fd, F_GETPATH, &buf) == 0 else { return nil }
        let p = String(cString: buf), data = "/System/Volumes/Data"
        return p.hasPrefix(data + "/") ? String(p.dropFirst(data.count)) : p
    }

    /// Why a task can't run in a folder at all, or nil if it can. `path` is a real path.
    static func problem(_ path: String, home: String = home) -> String? {
        let parts = path.split(separator: "/").map(String.init), broad = "Choose a project folder inside it."
        if path == home { return "That is your whole home folder. \(broad)" }
        if parts.isEmpty { return "That is the whole disk. \(broad)" }
        if home.hasPrefix(path + "/") || parts.count == 1 { return "\(path) is too broad. \(broad)" }
        if ["System", "Library", "usr", "bin", "sbin", "etc", "dev", "cores"].contains(parts[0]) || path.hasPrefix("/private/etc") { return "\(path) belongs to the system." }
        if parts[0] == "private" && parts.count == 2 || parts[0] == "Volumes" && parts.count == 2 || parts[0] == "Users" && parts.count == 2 { return "\(path) is too broad. \(broad)" }
        if path.hasPrefix(home + "/") {
            let inside = Array(parts.dropFirst(home.split(separator: "/").count))
            if inside[0] == "Library" || inside[0].hasPrefix(".") { return "\(shortPath(path)) holds settings and logins of your apps." }
            if inside.count == 1, ["Desktop", "Documents", "Downloads", "Applications", "Movies", "Music", "Pictures", "Public"].contains(inside[0]) { return "Your \(inside[0]) folder is too broad. \(broad)" }
        }
        return nil
    }
}

// MARK: Order

/// The next task that can start, going down the list.
func nextJob(_ jobs: [Job], started: Bool = true, holds: [Provider: Date], now: Date) -> Job? {
    sorted(jobs).first { j in
        j.state == .waiting && j.mayRun(started) && (j.notBefore ?? .distantPast) <= now && (holds[j.provider] ?? .distantPast) <= now
            && blocker(of: j, in: jobs) == nil && !limitedElsewhere(j, jobs, now)
    }
}
func sorted(_ jobs: [Job]) -> [Job] { jobs.sorted { ($0.order, $0.id) < ($1.order, $1.id) } }

/// The earlier task for the same folder that this one has to wait for: one that needs the owner, or one that is half done.
/// At night nobody is there to look, and those tasks come from different sessions, so only the second counts for them.
func blocker(of j: Job, in jobs: [Job]) -> Job? {
    sorted(jobs).first { o in
        o.id != j.id && o.folder == j.folder && (o.order, o.id) < (j.order, j.id) && (o.state == .needsYou && !(o.tonight && j.tonight) || o.isHalfDone)
    } ?? jobs.first { o in o.id != j.id && o.folder == j.folder && o.isHalfDone && !j.isHalfDone }
}
/// Another task of the same program found a limit used up, so this one would too.
private func limitedElsewhere(_ j: Job, _ jobs: [Job], _ now: Date) -> Bool {
    jobs.contains { $0.id != j.id && $0.provider == j.provider && $0.state == .waiting && $0.limited && ($0.notBefore ?? .distantPast) > now }
}

/// Moves a waiting task to another place among the waiting ones. Returns the tasks whose place changed.
func move(_ id: String, to index: Int, in jobs: [Job]) -> [Job] {
    var waiting = sorted(jobs.filter { $0.state == .waiting })
    guard let from = waiting.firstIndex(where: { $0.id == id }) else { return [] }
    let places = waiting.map(\.order)
    let j = waiting.remove(at: from)
    waiting.insert(j, at: max(0, min(index, waiting.count)))
    return zip(waiting, places).compactMap { j, o in j.order == o ? nil : { var j = j; j.order = o; return j }() }
}

/// Where a row dragged by `offset` lands, given the height of each row.
func dropIndex(heights: [Double], from: Int, offset: Double) -> Int {
    guard heights.indices.contains(from) else { return from }
    let top = heights[..<from].reduce(0, +), middle = top + heights[from] / 2 + offset
    var y = 0.0, index = 0
    for (i, h) in heights.enumerated() where i != from {
        let start = i > from ? y + heights[from] : y       // where the row is now
        if middle > start + h / 2 { index += 1 }
        y += h
    }
    return index
}

// MARK: What happens after a run

struct Timing {
    var retries: [Double] = [60, 300]        // waits before trying again after a temporary error
    var afterReset = 30.0
    var unknownReset = [900.0, 1800, 3600]   // when nobody says when the limit is back
    var polite = 5.0                         // seconds between asking a task to stop and ending it
    var tick = 1.0
    var limitsAge = 120.0
    var longest: Double?                     // instead of the setting, for tests
}

let goOn = "Continue where you left off. If everything is already done, say what the result is."

extension Job {
    mutating func apply(_ o: Outcome, log: RunLog, resets: Date?, now: Date, timing: Timing = Timing()) {
        stopping = nil; limited = false; notBefore = nil
        if let s = log.session { session = s; began = true }
        if !log.said.isEmpty { result = log.said }
        // An action it was allowed to do is not refused any more. The rest stays on the list until a run has nothing refused.
        refused = log.refused
        func needs(_ p: Problem, _ n: String) { state = .needsYou; problem = p; note = n }
        switch o {
        case .done:
            state = .done; problem = nil; note = ""; finished = now; next = nil; retries = 0; limitTries = 0
        case .refused:
            let first = shortTitle(refused[0].text, max: 160)
            needs(.refused, refused.count == 1 ? "Wasn't allowed to: \(first)" : "\(plural(refused.count, "action")) refused, first: \(first)")
        case .stopped(let p):
            needs(p, p == .timeLimit ? "Stopped after \(shortTime(worked - allowance)), the longest a task may take" : "You stopped it")
        case .interrupted: needs(.interrupted, "It ended before it was done")
        case .trouble(let t, let text):
            let line = shortTitle(firstLine(text), max: 200)
            switch t {
            case .limit:
                state = .waiting; problem = nil; limited = true; next = began ? goOn : nil
                notBefore = resets.map { $0.addingTimeInterval(timing.afterReset) } ?? now.addingTimeInterval(timing.unknownReset[min(limitTries, timing.unknownReset.count - 1)])
                limitTries += 1
                note = "Ran out of \(provider.name) usage"
            case .temporary where retries < timing.retries.count:
                state = .waiting; problem = nil; next = began ? goOn : nil
                notBefore = now.addingTimeInterval(timing.retries[retries]); retries += 1
                note = "Had a connection problem"
            case .temporary: needs(.failed, "Tried 3 times. \(line)")
            case .noSession where next != nil:
                state = .waiting; problem = nil; next = nil; began = false; session = nil      // start over
                note = "Its session is gone, so it starts over"
            case .login: needs(.login, "\(provider.name) needs you to log in again. Run \(provider == .claude ? "claude" : "codex login") in Terminal, then try again.")
            case .model: needs(.model, "\(provider.name) can't use the chosen model. \(line)")
            case .other, .noSession: needs(.failed, line.isEmpty ? "It ended with an error and gave no reason" : line)
            }
        }
    }

    /// The owner says go on, or try again.
    mutating func carryOn() {
        state = .waiting; problem = nil; note = ""; skipped = false; finished = nil
        retries = 0; limitTries = 0; notBefore = nil; limited = false; allowance = worked
        next = began ? goOn : nil
    }

    /// Goes on with exactly the refused actions allowed that can be.
    mutating func allowAndCarryOn() {
        let yes = refused.filter { $0.cannotAllow == nil }
        guard !yes.isEmpty else { return }
        carryOn()
        allowed += yes.filter { y in !allowed.contains { $0.isSame(as: y) } }
        refused = []
        next = "I now allow exactly \(yes.count == 1 ? "this action" : "these actions") and nothing else. Do \(yes.count == 1 ? "it" : "them") exactly as written, then go on with the task.\n\n"
            + yes.map { "\($0.tool): \($0.text)" }.joined(separator: "\n\n")
    }

    mutating func skip(_ now: Date) { guard state == .needsYou else { return }; state = .done; skipped = true; finished = now }

    /// What waits before it can start, in a few words, or nil.
    func waitsFor(_ jobs: [Job], holds: [Provider: Date], now: Date) -> String? {
        if let b = blocker(of: self, in: jobs) { return "Waits behind \(b.title)" }
        if let t = notBefore, t > now { return limited ? "\(note), goes on \(at(t, now: now))" : "\(note), tries again \(at(t, now: now))" }
        if let t = holds[provider], t > now { return limitLine(provider, t, now) }
        return nil
    }
}

func limitLine(_ p: Provider, _ t: Date, _ now: Date) -> String { "Waiting for your \(p.name) limit, back \(at(t, now: now))" }

/// The one line on top: what is going on, or what the list waits for and until when.
struct Status: Equatable {
    enum Kind { case working, waiting, paused, needsYou, idle }
    var kind: Kind, text: String
}
func status(_ jobs: [Job], started: Bool, holds: [Provider: Date], unread: Set<Provider> = [], now: Date) -> Status {
    let all = sorted(jobs.filter { $0.state == .waiting }), waiting = all.filter { $0.mayRun(started) }, needs = jobs.filter { $0.state == .needsYou }
    let careful = unread.isEmpty ? "" : ". Couldn't read your \(unread.map(\.name).sorted().joined(separator: " and ")) limits, going on carefully"
    if let r = jobs.first(where: { $0.state == .running }) {
        if r.stopping != nil { return Status(kind: .working, text: "Stopping \(r.title)") }
        return r.mayRun(started) ? Status(kind: .working, text: "Working on \(r.title)" + careful) : Status(kind: .paused, text: "Paused, finishing \(r.title)")
    }
    if !started, waiting.isEmpty { return Status(kind: .paused, text: all.isEmpty ? "Paused" : "Paused, \(plural(all.count, "task")) waiting") }
    guard !waiting.isEmpty else {
        return needs.isEmpty ? Status(kind: .idle, text: jobs.isEmpty ? "Ready for your first task" : "All done") : Status(kind: .needsYou, text: "\(plural(needs.count, "task")) need\(needs.count == 1 ? "s" : "") you")
    }
    if nextJob(jobs, started: started, holds: holds, now: now) != nil { return Status(kind: .working, text: "Starting the next task" + careful) }
    // Everything waits. Say what comes free first.
    var soonest: (Date, String)?
    func then(_ t: Date, _ text: String) { if t > now, t < soonest?.0 ?? .distantFuture { soonest = (t, text) } }
    for j in waiting where blocker(of: j, in: jobs) == nil {
        if let t = j.notBefore, t > now {
            then(t, j.limited ? limitLine(j.provider, t, now) : "Trying \(j.title) again \(at(t, now: now))")
        } else if let t = holds[j.provider] { then(t, limitLine(j.provider, t, now)) }
        else if let o = waiting.first(where: { $0.limited && $0.provider == j.provider && ($0.notBefore ?? .distantPast) > now }) { then(o.notBefore!, limitLine(j.provider, o.notBefore!, now)) }
    }
    if let soonest { return Status(kind: .waiting, text: soonest.1) }
    return Status(kind: .needsYou, text: needs.count == 1 ? "Waiting until you look at \(needs[0].title)" : "Waiting until you look at \(plural(needs.count, "task"))")
}
