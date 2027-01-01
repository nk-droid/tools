import Combine
import Foundation
import IOKit.pwr_mgt

/// Runs the list. Everything here happens on the main thread, except reading files,
/// asking the programs and looking at git, which happen on `work` one after the other.
final class Engine: ObservableObject {
    @Published private(set) var jobs: [Job] = []
    @Published private(set) var settings = Settings()
    @Published private(set) var status = Status(kind: .idle, text: "")
    @Published private(set) var activity = ""
    @Published private(set) var damaged = 0
    @Published private(set) var trouble: String?          // when saving fails
    private(set) var holds: [Provider: Date] = [:]
    private(set) var unread = Set<Provider>()             // limits that couldn't be read

    let place: Place
    var timing = Timing()
    var binary = Bundle.main.executablePath ?? CommandLine.arguments[0]
    var extra: [Provider: [String]] = [:]                 // more arguments, for tests
    var searchPath: String?
    var readLimits: (Provider, String, String) -> Limits? = { UsageRequest.ask($0, program: $1, path: $2) }
    var needsOwner: (Job) -> Void = { _ in }
    var listFinished: (_ done: Int, _ needs: Int) -> Void = { _, _ in }

    private var limits: [Provider: Limits] = [:]
    private var follower: Follower?
    private var family = Set<Proc>()
    private var watching = false, preparing = false, wrapping = false
    private var exits: [pid_t: Int32] = [:]
    private var child: pid_t?
    private var stopAsked: Date?
    private var ranSince = 0                              // tasks that were done since the list was last empty
    private var timer: Timer?, lock: FileHandle?
    private let work = DispatchQueue(label: "lineup.work", qos: .userInitiated)

    init(_ place: Place = .standard) { self.place = place }

    // MARK: Start

    /// False if another Lineup already runs this list.
    func open() -> Bool {
        do { try place.create() } catch { trouble = "Lineup can't write to its data folder" }
        lock = place.lock()
        guard lock != nil else { return false }
        let l = place.load()
        jobs = sorted(l.jobs); settings = l.settings; damaged = l.damaged
        place.tidy(jobs)
        for j in jobs { check(j.id); if fm.fileExists(atPath: place.file(j.id, "task.json")) == false { save(j.id) } }
        timer = Timer.scheduledTimer(withTimeInterval: timing.tick, repeats: true) { [weak self] _ in self?.tick() }
        timer?.tolerance = timing.tick / 5
        if searchPath == nil {
            DispatchQueue.global(qos: .userInitiated).async { let p = Tools.loginPath(); DispatchQueue.main.async { self.searchPath = p; self.tick() } }
        }
        tick()
        return true
    }
    func close() { timer?.invalidate(); timer = nil; lock = nil; stayAwake(false) }

    /// For pictures and tests of the views.
    func show(_ j: [Job], _ s: Settings, holds: [Provider: Date] = [:], activity: String = "", damaged: Int = 0) {
        jobs = sorted(j); settings = s; self.holds = holds; self.activity = activity; self.damaged = damaged; refreshStatus()
    }

    /// Something runs or will: the list is started, or tasks for the night are on it.
    var isOn: Bool { settings.started || jobs.contains { ($0.state == .waiting || $0.state == .running) && $0.mayRun(false) } }
    var running: Job? { jobs.first { $0.state == .running } }
    func job(_ id: String) -> Job? { jobs.first { $0.id == id } }

    // MARK: Changing things

    private func change(_ id: String, _ f: (inout Job) -> Void) {
        guard let i = jobs.firstIndex(where: { $0.id == id }) else { return }
        var j = jobs[i]; f(&j)
        guard j != jobs[i] else { return }
        jobs[i] = j
        if i > 0 && jobs[i - 1].order > j.order || i + 1 < jobs.count && jobs[i + 1].order < j.order { jobs = sorted(jobs) }
        save(id)
    }
    private func save(_ id: String) {
        guard let j = job(id) else { return }
        do { try place.save(j); trouble = nil } catch { trouble = "Lineup can't save. Is the disk full?" }
    }
    func set(_ f: (inout Settings) -> Void) {
        var s = settings; f(&s)
        guard s != settings else { return }
        settings = s; holds = [:]
        do { try place.save(s); trouble = nil } catch { trouble = "Lineup can't save. Is the disk full?" }
        tick()
    }

    /// Adds a task from the panel. Returns what is wrong with it, or nil.
    @discardableResult
    func add(_ text: String, folder: String, provider: Provider, permission: Permission) -> String? {
        let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "Write what should be done first." }
        guard let real = FolderRule.real(folder) else { return "\(shortPath(folder)) isn't there any more. Choose another folder." }
        if let p = FolderRule.problem(real) { return p }
        let r = Request(id: Place.newID(), title: shortTitle(firstLine(t)), text: t, folder: real, provider: provider, added: Date())
        do { try place.drop(r, in: place.tasks) } catch { return "It couldn't be saved: \(error.localizedDescription)" }
        // Choosing a folder in the panel allows it.
        set { s in if !s.allowed.contains(real) { s.allowed.append(real) }; s.folder = real; s.provider = provider; s.permission = permission }
        take([Place.job(r)]) { $0.permission = permission }
        return nil
    }

    private func take(_ new: [Job], _ f: (inout Job) -> Void = { _ in }) {
        for var j in new {
            f(&j)
            j.order = (jobs.map(\.order).max() ?? 0) + 1
            jobs.append(j); save(j.id); check(j.id)
            if let j = job(j.id), j.state == .needsYou { needsOwner(j) }
        }
        if !new.isEmpty { tick() }
    }

    /// A task may only wait for its turn in a folder that is allowed.
    private func check(_ id: String) {
        guard let j = job(id), j.state == .waiting, !isAllowed(j) else { return }
        change(id) { $0.state = .needsYou; $0.problem = .folder; $0.note = "Wants to work in \(shortPath(j.folder))" }
    }

    private func isAllowed(_ j: Job) -> Bool { j.tonight || settings.allowed.contains(j.folder) }

    func allowFolder(_ path: String) {
        guard let real = FolderRule.real(path), FolderRule.problem(real) == nil else { return }
        set { s in if !s.allowed.contains(real) { s.allowed.append(real) } }
        for j in jobs where j.state == .needsYou && j.problem == .folder && j.folder == real { change(j.id) { $0.carryOn() } }
        tick()
    }
    func removeFolder(_ path: String) {
        set { s in s.allowed.removeAll { $0 == path }; if s.folder == path { s.folder = nil } }
        jobs.map(\.id).forEach(check)
        refreshStatus()
    }

    /// Pause also counts for the night, and Start lets go of it again.
    func setStarted(_ on: Bool) {
        for j in jobs where j.tonight && (j.state == .waiting || j.state == .running) { change(j.id) { $0.held = !on } }
        set { $0.started = on }; if on { ranSince = 0 }; refreshStatus()
    }
    func carryOn(_ id: String) { change(id) { if $0.state == .needsYou || $0.state == .done { $0.carryOn() } }; check(id); tick() }
    func allow(_ id: String) { change(id) { if $0.state == .needsYou || $0.state == .done { $0.allowAndCarryOn() } }; check(id); tick() }
    func skip(_ id: String) { change(id) { $0.skip(Date()) }; tick() }
    func remove(_ id: String) {
        guard let j = job(id), j.state != .running else { return }
        jobs.removeAll { $0.id == id }; place.remove(id); refreshStatus()
    }
    func clearDone() { for j in jobs where j.state == .done { remove(j.id) } }
    func move(_ id: String, to index: Int) {
        for j in Lineup.move(id, to: index, in: jobs) { change(j.id) { $0.order = j.order } }
        jobs = sorted(jobs); refreshStatus()
    }
    func forgetDamaged() { damaged = 0 }

    func stop(_ why: Job.Problem = .stopped) {
        guard let r = running, r.stopping == nil else { return }
        change(r.id) { $0.stopping = why }
        stopAsked = nil; tick()
    }

    // MARK: The clock

    func tick() {
        let new = place.takeInbox()
        if !new.isEmpty { take(new); return }
        if let r = running { stayAwake(true); watch(r) } else { stayAwake(nightGoesOn()); startNext() }
        refreshStatus()
    }

    /// A task for the night is still to come, also when it waits a few hours for a limit. Asleep, the Mac would never get to it.
    private func nightGoesOn(_ now: Date = Date()) -> Bool {
        jobs.contains { j in j.state == .waiting && j.tonight && !j.held && max(j.notBefore ?? now, holds[j.provider] ?? now).timeIntervalSince(now) < 8 * 3600 }
    }

    private func refreshStatus() {
        let s = Lineup.status(jobs, started: settings.started, holds: holds, unread: unread, now: Date())
        if s != status { status = s }
    }

    // MARK: Starting a task

    private struct Ready { var program: String?, limits: Limits?, before: GitState? }

    private func startNext() {
        guard isOn, !preparing, !wrapping, let path = searchPath else { return }
        let now = Date()
        holds = holds.filter { $0.value > now }
        guard let j = nextJob(jobs, started: settings.started, holds: holds, now: now) else {
            if ranSince > 0, !jobs.contains(where: { $0.state == .waiting }) {
                let needs = jobs.filter { $0.state == .needsYou }.count, done = ranSince
                ranSince = 0
                listFinished(done, needs)
            }
            return
        }
        guard FolderRule.real(j.folder) == j.folder else {
            return fail(j, FolderRule.real(j.folder) == nil ? "The folder \(shortPath(j.folder)) is gone" : "The folder \(shortPath(j.folder)) now leads somewhere else")
        }
        if let p = FolderRule.problem(j.folder) { return fail(j, p) }
        guard isAllowed(j) else { return check(j.id) }

        preparing = true
        let known = limits[j.provider].flatMap { now.timeIntervalSince($0.asOf) < timing.limitsAge ? $0 : nil }
        let first = !fm.fileExists(atPath: place.file(j.id, "before.json"))
        work.async { [self] in
            var r = Ready(program: Tools.find(j.provider, path: path, place: place))
            if let p = r.program { r.limits = known ?? readLimits(j.provider, p, path) }
            if first { r.before = GitState.now(j.folder) }
            DispatchQueue.main.async { self.preparing = false; self.launch(j.id, r, path) }
        }
    }

    private func fail(_ j: Job, _ why: String) {
        change(j.id) { $0.state = .needsYou; $0.problem = .failed; $0.note = why }
        if let j = job(j.id) { needsOwner(j) }
    }

    private func launch(_ id: String, _ r: Ready, _ path: String) {
        // The owner may have changed something in the meantime.
        guard running == nil, let j = job(id), j.state == .waiting, j.mayRun(settings.started), isAllowed(j), blocker(of: j, in: jobs) == nil else { return refreshStatus() }
        guard let program = r.program else { return fail(j, "\(j.provider.name) isn't installed, or Lineup can't find it") }
        let now = Date()
        if let l = r.limits {
            limits[j.provider] = l; unread.remove(j.provider)
            if let t = l.hold(keepFiveHour: settings.keepFiveHour, keepWeekly: settings.keepWeekly, now: now) {
                holds[j.provider] = t.addingTimeInterval(timing.afterReset); refreshStatus(); return
            }
        } else { unread.insert(j.provider) }
        if let b = r.before { try? Place.save(b, place.file(id, "before.json")) }

        change(id) {
            $0.state = .running; $0.runs += 1; $0.startedAt = now; $0.startUptime = uptime(); $0.program = program
            $0.stopping = nil; $0.problem = nil; $0.note = ""; $0.notBefore = nil; $0.limited = false
            if $0.provider == .claude, $0.next == nil { $0.session = Place.newID(); $0.began = false }
        }
        guard let j = job(id) else { return }
        do {
            let input = place.file(id, "run-\(j.runs).txt")
            try Place.write(Data((j.next ?? j.text).utf8), to: input)
            child = try Tools.start(program, try arguments(j), input: input, output: place.output(j), errors: place.errors(j), pidFile: place.pid(j),
                                    folder: j.folder, environment: Tools.environment(path: path))
        } catch { child = nil; fail(j, error.localizedDescription) }
        activity = "Starting"
        tick()
    }

    /// What leaves the Mac waits until someone is there. The task says the same in words. Gone once the owner allowed something: that
    /// may be the push itself, and this list would win over it.
    static let notAtNight = ["git push", "gh", "npm publish", "pnpm publish", "yarn publish"].map { "Bash(\($0) *)" } + ["Bash(git push)"]

    /// Never anything stronger than these: no arguments that skip permissions exist in this app.
    func arguments(_ j: Job) throws -> [String] {
        switch j.provider {
        case .claude:
            var a = ["-p", "--permission-mode", j.permission == .auto ? "auto" : "acceptEdits", "--permission-prompts", "none", "--output-format", "stream-json", "--verbose"]
            a += j.next != nil ? ["--resume", j.session ?? ""] : ["--session-id", j.session ?? ""]
            if j.tonight, j.allowed.isEmpty { a += ["--disallowedTools", Self.notAtNight.joined(separator: ",")] }
            if j.attached { a += ["--add-dir", place.attachments(j.id)] }
            if !j.allowed.isEmpty { a += ["--settings", try AllowCheck.prepare(j, place: place, binary: binary)] }
            return a + (extra[.claude] ?? [])
        case .codex:
            // Without the last two, Careful would follow the owner's Codex settings, which may let a command out of the sandbox.
            let careful = ["-s", "workspace-write", "--approvals-reviewer", "user", "-c", "approval_policy=\"never\""]
            var a = ["exec", "--json", "--skip-git-repo-check", "-C", j.folder] + (j.permission == .auto ? ["--approve-for-me"] : careful) + (extra[.codex] ?? [])
            if j.next != nil, let s = j.session { a += ["resume", s] }
            return a + ["-"]
        }
    }

    // MARK: Following a task

    private func watch(_ j: Job) {
        guard !watching, !wrapping else { return }
        watching = true
        if follower?.path != place.output(j) { follower = Follower(path: place.output(j), provider: j.provider); family = []; if child == nil { activity = "" } }
        let f = follower!, known = family, pidFile = place.pid(j), start = j.startedAt ?? .distantPast, mine = child
        work.async { [self] in
            var status: Int32 = 0, exit: Int32?
            if let mine, waitpid(mine, &status, WNOHANG) == mine { exit = status & 0x7f == 0 ? (status >> 8) & 0xff : -1 }
            let main = mine.map { exit == nil ? Proc.run(child: $0, pidFile: pidFile, startedAt: start) : nil } ?? Proc.run(pidFile: pidFile, startedAt: start)
            if let mine, main == nil, exit == nil, waitpid(mine, &status, Proc.info(mine) == nil ? 0 : WNOHANG) == mine { exit = status & 0x7f == 0 ? (status >> 8) & 0xff : -1 }
            let all = Proc.family(of: main.map { known.union([$0]) } ?? known, in: Proc.all())
            f.read(last: main == nil)                      // after looking whether it still runs, so nothing is missed
            let log = f.log
            DispatchQueue.main.async {
                self.watching = false
                if let mine, let exit { self.exits[mine] = exit }
                self.family = all
                self.look(j.id, alive: main != nil, log)
            }
        }
    }

    private func look(_ id: String, alive: Bool, _ log: RunLog) {
        guard let j = job(id), j.state == .running else { return }
        if let l = log.limits, l.asOf > limits[j.provider]?.asOf ?? .distantPast { limits[j.provider] = l; unread.remove(j.provider) }
        if !log.activity.isEmpty, log.activity != activity { activity = log.activity }
        if log.session != nil, !j.began { change(id) { $0.session = log.session; $0.began = true } }

        let ran = uptime() - j.startUptime
        if alive, j.stopping == nil, j.worked - j.allowance + ran > timing.longest ?? Double(settings.maxMinutes * 60) { return stop(.timeLimit) }
        if j.stopping != nil, alive || !family.isEmpty {
            // Politely first. What is still there after a few seconds is ended.
            let first = stopAsked == nil
            if first { stopAsked = Date() }
            if first || Date().timeIntervalSince(stopAsked!) > timing.polite { family.forEach { $0.signal(first ? SIGTERM : SIGKILL) } }
            if alive || Date().timeIntervalSince(stopAsked!) < timing.polite * 2 { return }
        }
        guard !alive else { return }
        // Its process id is written down within moments. Until then there is nothing to say.
        if log.session == nil, !fm.fileExists(atPath: place.pid(j)), Date().timeIntervalSince(j.startedAt ?? .distantPast) < 5 { return }
        wrapUp(j, log, exit: child.flatMap { exits[$0] })
    }

    private func wrapUp(_ j: Job, _ log: RunLog, exit: Int32?) {
        wrapping = true
        let restarted = bootTime() > (j.startedAt ?? .distantPast).timeIntervalSince1970, neverStarted = !fm.fileExists(atPath: place.pid(j))
        work.async { [self] in
            let errors = fm.contents(atPath: place.errors(j)).map { String(decoding: $0.suffix(4000), as: UTF8.self) } ?? ""
            var changes = Place.load(GitState.self, place.file(j.id, "before.json")).flatMap { GitState.changes(since: $0, start: j.added, in: j.folder) }
            if changes != nil, changes!.files.count > 500 { changes!.files = Array(changes!.files.prefix(500)) }
            let count = changes?.files.count
            // A used up limit: ask when it is back, unless it said so itself.
            let o = outcome(log, stopping: j.stopping, exit: exit == -1 ? nil : exit, errors: errors)
            var resets = log.limitResets, fresh: Limits?
            if case .trouble(.limit, _) = o, resets == nil, let p = j.program, let path = searchPath {
                fresh = readLimits(j.provider, p, path)
                resets = [fresh?.fiveHour, fresh?.weekly].compactMap { $0 }.filter { $0.used >= 99 }.compactMap(\.resets).max()
            }
            DispatchQueue.main.async {
                self.wrapping = false; self.child = nil; self.exits = [:]; self.follower = nil; self.family = []; self.stopAsked = nil; self.activity = ""
                if let fresh { self.limits[j.provider] = fresh }
                self.change(j.id) {
                    $0.worked += max(0, restarted ? 0 : uptime() - $0.startUptime)
                    if let changes { $0.files = changes.files; $0.fileCount = count; $0.commits = changes.commits }
                    if neverStarted, exit == nil, o == .interrupted { $0.state = .waiting; $0.stopping = nil; return }       // Lineup crashed before it could start
                    $0.apply(o, log: log, resets: resets, now: Date(), timing: self.timing)
                    if restarted, $0.problem == .interrupted { $0.note = "The Mac restarted before it was done" }
                }
                guard let new = self.job(j.id) else { return }
                if new.state == .done, !new.tonight { self.ranSince += 1 }        // Topside tells about the night
                if new.state == .needsYou {
                    if new.problem != .stopped { self.needsOwner(new) }
                    if !self.jobs.contains(where: { $0.state == .waiting }) { self.ranSince = 0 }       // it was just told, no need to say the list is over too
                }
                self.tick()
            }
        }
    }

    // MARK: Staying awake

    private var assertion = IOPMAssertionID(0)
    private(set) var isAwake = false
    /// The Mac doesn't fall asleep by itself while a task runs. Closing the lid still puts it to sleep.
    private func stayAwake(_ on: Bool) {
        guard on != isAwake else { return }
        if on {
            isAwake = IOPMAssertionCreateWithName(kIOPMAssertionTypePreventUserIdleSystemSleep as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), "Lineup is running a task" as CFString, &assertion) == kIOReturnSuccess
        } else { IOPMAssertionRelease(assertion); isAwake = false }
    }
}

extension Job {
    /// How long it has worked, a run that is still going included.
    var time: Double { worked + (state == .running ? uptime() - startUptime : 0) }
}
/// Seconds since the Mac started, without the time it slept.
func uptime() -> Double { Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW)) / 1e9 }
func bootTime() -> Double {
    var t = timeval(), size = MemoryLayout<timeval>.size
    return sysctlbyname("kern.boottime", &t, &size, nil, 0) == 0 ? Double(t.tv_sec) : 0
}
