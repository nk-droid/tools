import AppKit
import Carbon.HIToolbox
import ServiceManagement
import SwiftUI

/// `--sample 14` shows that many made-up sessions, to check long lists. The self-test presses keys, so it never runs on the real board.
let sample = CommandLine.arguments.firstIndex(of: "--sample").flatMap { i in CommandLine.arguments.dropFirst(i + 1).first.flatMap { Int($0) } }
    ?? (CommandLine.arguments.contains("--selftest") ? 14 : nil)

func madeUp(_ n: Int) -> [Session] {
    (0..<n).map { i in
        let state: SessionState = i < 3 ? .needsYou : i < n - 3 ? .working : i < n - 2 ? .finished : .idle
        var s = Session(id: "\(i)", provider: i % 3 == 0 ? .codex : .claude, pid: 0, project: "project \(i + 1)", title: "Made-up session",
                        detail: state == .needsYou ? "Want me to push it?" : "Run the test suite", state: state,
                        since: Date().addingTimeInterval(Double(-60 * (i + 1))), eta: state == .working ? .left(120, 1500) : nil, cwd: "")
        if i == 1 { s.ask = madeUpAsk() } else if i == 2 { s.ask = madeUpQuestion() }
        return s
    }
}

func madeUpAsk(_ command: String = "npm run build && npx wrangler deploy --env production", id: Int = 1) -> Ask {
    Ask(["session_id": "", "tool_name": "Bash", "tool_input": ["command": command, "description": "Deploy the new checkout"]], id: id, at: Date().addingTimeInterval(-40))!
}
func madeUpQuestion() -> Ask {
    func o(_ l: String, _ d: String) -> [String: Any] { ["label": l, "description": d] }
    return Ask(["session_id": "", "tool_name": "AskUserQuestion", "tool_input": ["questions": [
        ["question": "Where should the offline copy be kept?", "multiSelect": false, "options": [o("On the phone", "Works without a connection, uses more space"), o("In the cloud", "Shared between devices, needs a connection once a day"), o("Both", "The most work")]],
        ["question": "Which platforms first?", "multiSelect": true, "options": [o("Android", "Most of the users"), o("iOS", "Needs a review")]]]]], id: 2, at: Date().addingTimeInterval(-100))!
}

func madeUpPending(_ s: Session, _ left: [String] = ["Write the tests for coupons", "Update the README", "Push the branch"], _ you: [String] = [], ago: Double = 70) -> Pending {
    let on = s.state == .working
    return Pending(by: s.provider, run: s.since, working: on, at: Date().addingTimeInterval(-ago), left: left, you: you, from: on ? 300 : nil, to: on ? 1100 : nil)
}

let madeUpFindings = Review.State.done([Finding(file: "src/cart/total.ts", line: 42, title: "Coupon is taken off twice when the cart is edited", detail: "Changing a quantity runs the discount again on a total that already has it."),
                                         Finding(file: "src/checkout/Refund.tsx", line: 118, title: "A failed refund still shows as done", detail: "The error from the payment service is caught and ignored.")])

/// Made-up data for the Summary and System pages.
func madeUpPanels(_ store: SessionStore) {
    func f(_ ago: Double, _ took: Double, _ t: String, _ q: String? = nil) -> Finish { Finish(at: Date().addingTimeInterval(-ago * 60), took: took * 60, text: t, question: q) }
    func w(_ p: String, _ by: Provider, _ d: [Finish]) -> Work { Work(id: "w\(p)\(by)", provider: by, project: p, title: "", cwd: "", inVSCode: true, done: d, running: false) }
    store.work = [w("storefront", .claude, [f(95, 22, "Coupons work at checkout, and the total updates right away."), f(60, 31, "The order page now loads in under a second. I moved the slow part of the work to the server and kept the old page as a fallback."),
                                            f(30, 12, "Refunds go through the new payment service."), f(12, 18, "Search finds products by colour and size."), f(4, 26, "The new checkout is ready.", "Want me to push it to main?")]),
                  w("storefront", .codex, [f(40, 9, "Fixed the two failing cart tests.")]),
                  w("website", .claude, [f(11, 14, "Dark mode is on every page and all tests pass.")]),
                  w("reports", .codex, [f(50, 6, "The monthly report is drafted.", "Should I send it to the finance folder?")])]
    func c(_ l: [String], _ ago: Double) -> [Unpushed.Commit] { l.enumerated().map { i, t in .init(hash: "\(i)a7f31c\(t.count)", title: t, at: Date().addingTimeInterval(-(ago + Double(i) * 40) * 60)) } }
    let hub = URL(string: "https://github.com/asha/storefront")
    store.unpushed = [Unpushed(root: "/p/storefront", name: "storefront", branch: "main", remote: "origin", page: hub, follows: true, commits: c(["moved refunds to the new payment service", "added coupons at checkout", "made the order page faster", "added tests for coupons"], 12), open: 2),
                      Unpushed(root: "/p/api", name: "api", branch: "rate-limits", remote: "origin", page: hub, isNew: true, commits: c(["added limits for each customer", "read the limits from the settings"], 45)),
                      Unpushed(root: "/p/website", name: "website", branch: "main", remote: "origin", page: hub, follows: true, commits: c(["added dark mode to every page"], 90), behind: 3),
                      Unpushed(root: "/p/game", name: "game", branch: "main", commits: c((1...9).map { "level \(10 - $0) is done" }, 1500)),
                      Unpushed(root: "/p/scripts", name: "scripts", branch: "main", remote: "origin", commits: c(["cleaned up"], 90000)), Unpushed(root: "/p/notes", name: "notes", branch: "main", remote: "origin", commits: c(["first try"], 120000))]
    store.pushStates = ["/p/storefront": .ready([PushFinding(what: "Something like a password", file: "tests/login.ts", line: 14, commit: "1a7f31c", level: .look)]), "/p/website": .ready([]), "/p/scripts": .ready([]), "/p/notes": .checking,
                        "/p/api": .ready([PushFinding(what: "An AWS key", file: "src/config.ts", line: 12, commit: "1a7f31c"), PushFinding(what: "A private file", file: ".env", commit: "0a7f31c"), PushFinding(what: "Middle dots between words", file: "README.md", line: 3, commit: "0a7f31c", level: .style, times: 4)])]
    store.pushed = [Pushed(root: "/p/docs", name: "docs", count: 3, server: "GitHub", page: hub)]
    func s(_ id: String, _ n: String, _ d: String, _ p: [Int], _ hours: Double) -> Server { Server(id: id, name: n, detail: d, ports: p, web: Set(p), since: Date().addingTimeInterval(-hours * 3600)) }
    var tunnel = s("t", "ngrok", "Port 5173 is open to the internet", [], 3); tunnel.isPublic = true
    var boxes = s("c", "reports", "3 containers", [3001, 5433], 220); boxes.web = [3001]; boxes.containers = ["a", "b", "c"]
    var db = s("d", "PostgreSQL", "Database", [5432], 220); db.web = []; db.canStop = false
    store.servers = markClashes([tunnel, s("a", "storefront", "web, vite", [5173], 3), s("b", "api", "uvicorn", [8000], 30), s("e", "game", "http.server", [8000], 1), boxes, db])
    store.speed = Speed(down: 12.4e6, up: 340e3); store.speedTest = SpeedTest(down: 93e6, up: 100e6, at: Date().addingTimeInterval(-200))
    let gb = 1_073_741_824.0, wave: [Double] = (0..<Load.kept).map { i in
        let t = Double(i + 5), slow = 14 * sin(t / 5), quick = 9 * sin(t / 1.7)
        return 24 + slow + quick + (i > 40 && i < 47 ? 30.0 : 0)
    }
    store.load.cpu = wave; store.load.gpu = wave.map { max(3, $0 * 0.5 - 1.6) }; store.load.heat = 46
    store.load.memory = Load.Memory(used: 11.3 * gb, total: 16 * gb, compressed: 2.1 * gb, swapped: 1.4 * gb)
    store.loadFacts = LoadFacts(chip: "M5", fast: 4, slow: 6, gpuCores: 10, gpuMemory: 1.2e9, started: Date().addingTimeInterval(-4.2 * 86400))
    func apps(_ amounts: [Double], _ order: [Int]) -> [AppUse] {
        let all = [("Claude Code", "storefront, game"), ("Google Chrome", "31 processes"), ("Visual Studio Code", "18 processes"), ("WindowServer", "draws the screen"), ("Containers", "a virtual machine"), ("Spotlight", "search index"), ("node", "website"), ("Music", "")]
        return zip(order, amounts).map { AppUse(name: all[$0].0, detail: all[$0].1, amount: $1) }
    }
    store.apps = [.cpu: apps([11.2, 6.1, 3.4, 2.2, 1.3, 0.8], [0, 1, 6, 3, 2, 5]), .gpu: apps([6.3, 2.9, 1.4, 0.6], [3, 1, 2, 7]), .memory: apps([3.4e9, 2.6e9, 2.1e9, 1.5e9, 8.1e8, 3.9e8], [1, 0, 4, 2, 6, 3])]
    if store.disk == nil { store.disk = Disk(free: 13.6e9, total: 494e9) }
    store.foldersAt = Date().addingTimeInterval(-7300)
    store.folders = [Folder(path: "/1", name: "projects/storefront", bytes: 33.4e9), Folder(path: "/2", name: "Ollama models", bytes: 24.3e9), Folder(path: "/3", name: "npm", bytes: 10.3e9, isCache: true),
                     Folder(path: "/4", name: "uv", bytes: 8.6e9, isCache: true), Folder(path: "/5", name: "Claude Code history", bytes: 5.4e9)]
    func l(_ k: Leftover.Kind, _ p: String, _ paths: [String], _ b: Double, _ days: Double) -> Leftover { Leftover(kind: k, project: p, paths: paths, bytes: b, lastUsed: Date().addingTimeInterval(-days * 86400)) }
    store.leftovers = [l(.copies, "storefront", (1...9).map { "/copies/\($0)" }, 3.1e9, 12), l(.builds, "website", ["/website/node_modules", "/website/.next"], 1.4e9, 61), l(.builds, "reports", ["/reports/.venv"], 6.2e8, 140), l(.copies, "game", ["/copies/fix"], 8e7, 25)]
    store.kept = [Kept(project: "storefront", path: "/copies/x", why: "has changes that aren't committed"), Kept(project: "game", path: "/copies/y", why: "has commits that are on no branch")]
    func day(_ n: Int) -> Date { Calendar.current.date(byAdding: .day, value: n, to: Calendar.current.startOfDay(for: Date()))! }
    func t(_ name: String, _ plan: String, _ on: Int, _ price: Double?, _ every: String = "month", _ change: (inout Subscription) -> Void = { _ in }) -> Subscription {
        var x = Subscription(id: "t:\(name)", name: name, plan: plan, status: .trial, trialEnds: day(on), cancelBy: day(on - 1), price: price, every: every); change(&x); return x
    }
    func a(_ name: String, _ plan: String, _ on: Int, _ price: Double, _ every: String = "month") -> Subscription { Subscription(id: "t:\(name)", name: name, plan: plan, renews: day(on), price: price, every: every) }
    func more(_ x: inout Subscription) { x.card = "Visa ending 4821"; x.account = "me@example.com"; x.page = URL(string: "https://example.com"); x.note = "Cancel under Settings, Billing" }
    store.subscriptions = [t("Designer", "Pro", 2, 15, "month", more), t("Voice API", "", 6, nil) { $0.after = "pay as you go" }, t("Notes", "Plus", 19, 96, "year"), t("Credits", "$25 free", 12, nil) { $0.charges = false },
                           { var x = a("Editor", "Pro", 9, 20); more(&x); return x }(), a("Domain name", "", 5, 12, "year"), Subscription(id: "t:Network", name: "Network", plan: "Personal", charges: false), { var x = a("Music", "Family", 21, 499, "3 months"); x.currency = "INR"; x.upi = "name@bank"; return x }(), t("Recorder", "", -3, 12) { $0.status = .cancelled; $0.changed = day(-5) }]
    let about: [String: (Category, [String])] = ["Designer": (.tech, ["storefront", "website"]), "Voice API": (.tech, ["mobile"]), "Credits": (.tech, ["storefront", "reports", "game", "website"]), "Editor": (.tech, []), "Domain name": (.tech, ["website"]),
                                                 "Network": (.tech, ["reports"]), "Notes": (.productivity, []), "Music": (.entertainment, []), "Recorder": (.entertainment, [])]
    store.subscriptions = store.subscriptions!.map { var x = $0; (x.category, x.projects) = about[x.name].map { ($0, $1) } ?? (nil, []); return x }
    var n = 0
    func u(_ p: String, _ by: Provider, _ t: [(String, Double)]) -> [SessionUse] { t.map { n += 1; return SessionUse(id: "\(n)", provider: by, project: p, title: $0.0, costs: [Cost(id: n, at: Date().addingTimeInterval(-60).timeIntervalSince1970, amount: $0.1)]) } }
    store.use = u("storefront", .claude, [("Checkout redesign", 14), ("Refunds", 7), ("Search by colour", 3)]) + u("game", .claude, [("Level editor", 9)]) + u("website", .claude, [("Dark mode", 4), ("Blog", 1)]) + u("mobile", .claude, [("Offline mode", 0.3)])
        + u("storefront", .codex, [("Cart tests", 8)]) + u("reports", .codex, [("Monthly report", 3)]) + u("maps", .antigravity, [("Route planner", 5)]) + u("reports", .antigravity, [("Yearly charts", 2)])
}

final class NotchPanel: NSPanel {
    /// The board only takes the keyboard while someone types in the form on it. The app in front stays active.
    var typing = false
    var onLeave: () -> Void = {}
    override var canBecomeKey: Bool { typing }
    override func resignKey() { super.resignKey(); if typing { onLeave() } }
    /// There is no menu bar to handle these.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard typing, let t = firstResponder as? NSTextView, e.modifierFlags.intersection([.command, .control, .option]) == .command else { return super.performKeyEquivalent(with: e) }
        switch e.charactersIgnoringModifiers {
        case "v": t.pasteAsPlainText(nil)
        case "c": t.copy(nil)
        case "x": t.cut(nil)
        case "a": t.selectAll(nil)
        case "z": t.undoManager?.undo()
        case "Z": t.undoManager?.redo()
        default: return super.performKeyEquivalent(with: e)
        }
        return true
    }
    override func constrainFrameRect(_ r: NSRect, to screen: NSScreen?) -> NSRect { r }   // allow the menu bar area
}

final class HoverView<Content: View>: NSHostingView<Content> {
    var entered: () -> Void = {}
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.filter { $0.owner === self && $0.userInfo?["board"] != nil }.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
                                       owner: self, userInfo: ["board": true]))
    }
    override func mouseEntered(with event: NSEvent) { super.mouseEntered(with: event); entered() }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    let store = sample.map { SessionStore(sessions: madeUp($0)) } ?? SessionStore(), model = BoardModel()
    var panel: NotchPanel!
    let keys = KeyCatcher()
    var watch: Timer?
    var outsideSince: Date?
    var hasShortcut = false
    var sinks: [Any] = []
    let pinned = CommandLine.arguments.contains("--pin") || CommandLine.arguments.contains("--selftest")   // stay open, for screenshots and checks

    func applicationDidFinishLaunching(_ n: Notification) {
        panel = NotchPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = false
        panel.level = .init(rawValue: NSWindow.Level.mainMenu.rawValue + 3)
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        let view = HoverView(rootView: BoardView(store: store, model: model))
        view.sizingOptions = []
        view.entered = { [weak self] in self?.hoverStarted() }
        panel.contentView = view

        model.opensAtLogin = SMAppService.mainApp.status == .enabled
        model.toggleLogin = { [weak self] in
            let s = SMAppService.mainApp
            do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { NSSound.beep() }
            self?.model.opensAtLogin = s.status == .enabled
        }
        model.openNotice = { [weak self] in
            guard let self, let notice = self.model.notice else { return }
            if notice.disk != nil { self.expand(); self.model.tab = .mac; return }
            if notice.kind == .bill { self.expand(); self.model.tab = .subscriptions; if let id = self.store.cloud?.id { self.model.openedProjects.insert(id) }; return }
            if notice.kind == .review { self.expand(); self.model.selected = notice.sessions.first?.id; return }
            if notice.kind == .charge { self.expand(); self.model.tab = .subscriptions; self.model.openedProjects.formUnion(notice.charges.prefix(1).map(\.id)); return }
            if notice.kind == .night { self.expand(); self.model.tab = .today; self.model.span = .tonight; return }
            if notice.kind == .paper { self.morph { self.model.notice = nil }; if let u = Paper.link(notice.papers) { if sample == nil { if !NSWorkspace.shared.open(u) { NSSound.beep() } } else { self.openedPaper = u } }; return }
            if notice.ask != nil, let s = notice.sessions.first { self.morph { self.model.notice = nil }; Opener.open(s); return }
            let list = notice.sessions
            guard let first = list.first else { return }
            if list.count > 1 { self.expand() } else { self.morph { self.model.notice = nil }; Opener.open(first) }
        }
        model.closeNotice = { [weak self] in self?.morph { self?.model.notice = nil } }
        store.usageBack = { [weak self] in self?.tell(.usage, $0) }
        store.finished = { [weak self] in self?.tell(.done, $0) }
        store.snoozeOver = { [weak self] in self?.tell(.snooze, $0) }
        store.reviewed = { [weak self] s, r in self?.doneReviews.append((s, r)); self?.startNotices() }
        store.chargeSoon = { [weak self] in self?.startNotices() }
        store.paperSoon = { [weak self] in self?.startNotices() }
        store.nightSoon = { [weak self] in self?.startNotices() }
        store.diskLow = { [weak self] in self?.lowDisk = $0; self?.startNotices() }
        model.tabChanged = { [weak self] in
            guard let self else { return }
            self.stopTyping(); self.dropEmptyForm(); self.model.snoozing = nil
            self.store.tab = self.model.tab; self.store.span = self.model.span; self.store.openLoad = self.model.openLoad
            if sample == nil { self.store.lookAgain() }
        }
        model.testSpeed = { [weak self] in
            guard let store = self?.store else { return }
            if sample == nil { store.testSpeed() } else { store.testingSpeed = true }
        }
        model.openPort = { [weak self] p in self?.collapse(); if sample == nil { NSWorkspace.shared.open(URL(string: "http://localhost:\(p)")!) } }
        model.openMonitor = { [weak self] in self?.collapse(); if sample == nil { NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app")) } }
        model.showFolder = { [weak self] p in self?.collapse(); if sample == nil { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: p)]) } }
        model.trash = { [weak self] l in
            guard let self, self.confirmed(l.id) else { return }
            if sample == nil { self.store.trash(l) } else { self.store.leftovers?.removeAll { $0.id == l.id } }
        }
        model.mark = { [weak self] t, status in
            guard let self else { return }
            self.model.openedProjects.remove(t.id)
            if status == .cancelled { self.model.openedProjects.insert(SubscriptionsPlan.done) }       // that is where Undo is
            if sample == nil { self.store.mark(t, status) } else { self.store.subscriptions = self.store.subscriptions?.map { var x = $0; if x.id == t.id { x.status = status ?? .trial; x.changed = Date() }; return x } }
        }
        model.openList = { [weak self] in
            guard sample == nil else { return }
            SubscriptionList.create(); self?.store.readSubscriptions(); self?.collapse()
            NSWorkspace.shared.open(URL(fileURLWithPath: SubscriptionList.path))
        }
        setUpForm()
        model.openPage = { [weak self] u in self?.collapse(); if sample == nil { NSWorkspace.shared.open(u) } }
        model.putBack = { [weak self] m in if sample == nil { self?.store.putBack(m) } }
        model.stop = { [weak self] s, force in
            guard let self, self.confirmed(s.id) else { return }
            self.model.stopping[s.id] = Date()
            // Forget it after a while, in case the same project starts again.
            DispatchQueue.main.asyncAfter(deadline: .now() + 60) { self.model.stopping[s.id] = nil }
            if sample == nil { self.store.stop(s, force: force) { if !s.containers.isEmpty { self.model.stopping[s.id] = nil } } }
        }
        keys.onKey = { [weak self] in self?.key($0) ?? false }
        keys.onLeave = { [weak self] in self?.collapse() }
        hasShortcut = Shortcut.on(Shortcut.main, key: kVK_ANSI_S, modifiers: controlKey | optionKey) { [weak self] in
            guard let self else { return }
            if !self.model.expanded { self.expand(byKeyboard: true) } else if self.keys.isKeyWindow || self.panel.isKeyWindow { self.collapse() } else { self.takeKeyboard() }
        }
        setUpAnswers()
        model.openSession = { [weak self] s in self?.collapse(); Opener.open(s) }
        model.putAway = { [weak self] s, until in
            guard let self else { return }
            let at = self.picks.firstIndex { $0.id == s.id } ?? 0
            self.model.snoozing = nil
            self.store.putAway(s, until: until)
            if self.model.selected == s.id { self.model.selected = self.picks.isEmpty ? nil : self.picks[min(at, self.picks.count - 1)].id }      // on to the next one
        }
        model.bringBack = { [weak self] s in self?.store.bringBack(s) }
        model.review = { [weak self] s in
            guard let self else { return }
            if sample == nil { self.store.review(s) } else { self.store.setReview(s.id, Review(by: s.provider.reviewer, project: s.project)) }
        }
        model.closeReview = { [weak self] s in self?.store.closeReview(s.id) }
        model.openPending = { [weak self] s in
            guard let self else { return }
            if sample == nil { self.store.openPending(s) } else { var p = self.store.pendings[s.id] ?? madeUpPending(s); p.opened = true; self.store.setPending(s.id, p) }
        }
        model.closePending = { [weak self] s in self?.store.closePending(s.id) }
        sinks.append(model.$checksPending.sink { [weak self] in self?.store.checksPending = $0 })
        model.useReview = { [weak self] s in
            guard let self, let r = self.store.reviews[s.id], !r.findings.isEmpty else { return }
            if sample == nil { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(r.message, forType: .string) } else { self.copied = r.message }
            self.model.openSession(s)
        }
        model.openFile = { [weak self] r, f in self?.model.openLine(r.folder + "/" + f.file, f.line) }
        model.openLine = { [weak self] path, line in
            self?.collapse()
            guard sample == nil, FileManager.default.fileExists(atPath: path) else { return }
            var u = URLComponents(); u.scheme = "vscode"; u.host = "file"; u.path = path + (line.map { ":\($0)" } ?? "")
            if let url = u.url, NSWorkspace.shared.urlForApplication(toOpen: url) != nil { NSWorkspace.shared.open(url) } else { NSWorkspace.shared.open(URL(fileURLWithPath: path)) }
        }
        model.startNight = { [weak self] in
            guard let self else { return }
            let picked = NightPlan(self.store, self.model).rows.filter { !$0.chosen.isEmpty }.map { r in (r.offer, r.chosen.sorted().map { r.offer.left[$0] }) }
            guard !picked.isEmpty else { NSSound.beep(); return }
            self.model.chosen = []
            if sample == nil { self.store.startNight(picked) } else { self.store.offers.removeAll { o in picked.contains { $0.0.id == o.id } }; self.store.nightJobs += picked.map { NightJob(id: $0.0.id, project: $0.0.session.project) } }
        }
        model.openLineup = { [weak self] in self?.collapse(); if sample == nil, let p = Tonight.lineup() { SessionStore.openLineup(p, show: true) } }
        sinks.append(model.$nightHour.sink { [weak self] h in self?.store.nightHour = h < 0 ? nil : h })
        model.push = { [weak self] u in
            guard let self, self.confirmed(PushPlan.id(u)) else { return }
            if sample == nil { self.store.push(u) } else { self.store.unpushed?.removeAll { $0.id == u.id }; self.store.pushed.append(Pushed(root: u.root, name: u.name, count: u.commits.count, server: u.server, page: u.page)) }
        }
        model.openPaper = { [weak self] in
            guard let self, let u = Paper.link(self.store.papers) else { return }
            self.collapse(); if sample == nil { if !NSWorkspace.shared.open(u) { NSSound.beep() } } else { self.openedPaper = u }
        }
        model.readBill = { [weak self] in if sample == nil { self?.store.readBill(look: true) } }
        for change in [store.objectWillChange, model.objectWillChange] {
            sinks.append(change.sink { [weak self] _ in DispatchQueue.main.async { self?.place() } })
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in self?.place() }
        if sample == nil { store.start() } else { madeUpPanels(store) }
        place(); panel.orderFrontRegardless()
        if sample != nil, CommandLine.arguments.contains("--notice") { DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { self.tell(.usage, Array(self.store.sessions.prefix(1))); self.tell(.done, [self.store.sessions[self.store.sessions.count - 2]]) } }
        if CommandLine.arguments.contains("--selftest") { selfTest() }
        if pinned || CommandLine.arguments.contains("--open") { expand() }
        if let i = CommandLine.arguments.firstIndex(of: "--tab"), let t = Tab(rawValue: CommandLine.arguments[i + 1]) { model.tab = t }
    }

    func applicationWillTerminate(_ n: Notification) { store.stopReviews() }

    /// The screen with a notch, or the main one when the lid is closed.
    func place(atLeast: CGSize = .zero) {
        guard let screen = NSScreen.screens.first(where: { $0.safeAreaInsets.top > 0 }) ?? NSScreen.main else { return }
        var notch = CGSize(width: 120, height: max(24, screen.frame.maxY - screen.visibleFrame.maxY)), mid = screen.frame.midX
        if let l = screen.auxiliaryTopLeftArea, let r = screen.auxiliaryTopRightArea, screen.safeAreaInsets.top > 0 {
            notch = CGSize(width: r.minX - l.maxX, height: screen.safeAreaInsets.top); mid = (l.maxX + r.minX) / 2
        }
        if model.notch != notch { model.notch = notch }
        Metrics.maxList = max(300, screen.frame.height * 0.86 - notch.height - Metrics.limitsHeight(store.limits) - Metrics.side - 6)
        var size = model.expanded ? boardSize : model.notice != nil ? Board.noticeSize(model.notice!, notch: notch) : Board.closedSize(wing: store.wing, notch: notch)
        size.width = max(size.width, atLeast.width); size.height = max(size.height, atLeast.height)
        if moving > 0 { size.width = max(size.width, panel.frame.width); size.height = max(size.height, panel.frame.height) }
        let f = NSRect(x: mid - size.width / 2, y: screen.frame.maxY - size.height, width: size.width, height: size.height)
        if panel.frame != f { panel.setFrame(f, display: true) }
    }

    private var picks: [Pick] { Board(store, model).picks(store, model) }
    /// The session the arrow keys are on.
    private var pickedSession: Session? {
        guard model.tab == .sessions || model.tab == .today, let id = model.selected else { return nil }
        return (model.tab == .today ? TodayPlan(store, model).waiting : store.sessions).first { $0.id == id }
    }
    private var boardSize: CGSize { Board(store, model).size(notch: model.notch.height) }
    private var moving = 0
    private var animation: Animation? {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .spring(response: 0.32, dampingFraction: 0.86)
    }

    /// Changes what is shown with an animation. The window grows before it and shrinks after it.
    private func morph(to size: CGSize = .zero, _ change: () -> Void) {
        moving += 1
        place(atLeast: size)
        withAnimation(animation, change)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
            guard let self else { return }
            self.moving -= 1
            if !self.model.expanded { self.model.tab = .sessions; self.model.filter = nil; self.model.kind = nil; self.model.category = nil; self.model.span = .today; self.model.showFolders = false; self.model.showCleanup = false; self.model.openLoad = nil; self.model.askStop = nil; self.model.openedProjects = []; self.model.showIdle = false; self.model.selected = nil; self.model.snoozing = nil }   // start fresh next time
            self.place()
        }
    }

    func hoverStarted() {
        guard !model.expanded, model.notice == nil, !mustLeave else { return }
        // A short pause, so passing over the notch doesn't open it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self, self.model.notice == nil, !self.mustLeave, self.pointerInside() else { return }
            self.expand()
        }
    }

    /// After the board closed under the pointer, for example with a click on a row. The shrinking window would count as pointing at the notch.
    private var mustLeave = false
    private func waitForPointerToLeave() {
        mustLeave = true
        Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] t in
            guard let self, !self.model.expanded else { self?.mustLeave = false; t.invalidate(); return }
            if self.moving == 0, !self.pointerInside() { self.mustLeave = false; t.invalidate() }
        }
    }

    /// The pointer stops at the very top pixel, just outside the frame.
    private func pointerInside() -> Bool { panel.frame.insetBy(dx: 0, dy: -2).contains(NSEvent.mouseLocation) }

    func expand(byKeyboard: Bool = false) {
        guard !model.expanded else { return }
        if model.form != nil, Date() < formUntil { model.tab = .subscriptions }        // go on where it was left
        morph(to: boardSize) { model.expanded = true; model.notice = nil; model.selected = nil }
        store.onScreen = true
        if sample == nil { store.refresh() }
        openedAt = Date()
        if byKeyboard { takeKeyboard() } else {
            // Typing still goes to the app in front. The first arrow key takes the keyboard.
            Shortcut.openKeys { [weak self] code in
                guard let self, self.model.expanded else { return }
                if code != kVK_Escape { self.takeKeyboard(first: false) }
                _ = self.key(code)
            }
        }
        outsideSince = nil
        watch?.invalidate()
        guard !pinned else { return }
        var visited = !byKeyboard          // opened by keyboard, it stays until the pointer has come and gone
        var last = NSPoint.zero, shrunk: Date?       // the board got smaller under the pointer, for example after Save
        watch = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self else { return }
            let at = NSEvent.mouseLocation
            if self.pointerInside() { visited = true; self.outsideSince = nil; last = at; shrunk = nil; return }
            if self.panel.isKeyWindow { self.outsideSince = nil; return }          // someone is typing
            if !visited || NSEvent.pressedMouseButtons != 0 { self.outsideSince = nil; return }
            if at == last, Date().timeIntervalSince(shrunk ?? Date()) < 10 { shrunk = shrunk ?? Date(); self.outsideSince = nil; return }
            let since = self.outsideSince ?? Date(); self.outsideSince = since
            if Date().timeIntervalSince(since) > (shrunk == nil ? 0.3 : 1.5) { self.collapse() }         // time to come back to it
        }
    }

    /// From now on every key goes to the board, until it closes.
    private func takeKeyboard(first: Bool = true) {
        Shortcut.openKeys(nil)
        keys.take(near: panel.frame)
        if first { pickFirst() }
    }
    private var openedAt = Date.distantPast
    private var openedPaper: URL?           // in the self-test
    /// The first session, not the line about Paperwork above it.
    private func pickFirst() { let l = Board(store, model).picks(store, model); model.selected = (l.first { $0.id != Board.paperID } ?? l.first)?.id }

    /// True on the second click within a few seconds.
    private func confirmed(_ id: String) -> Bool {
        if model.askStop == id { model.askStop = nil; return true }
        model.askStop = id
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in if self?.model.askStop == id { self?.model.askStop = nil } }
        return false
    }

    func collapse() {
        guard model.expanded else { return }
        Shortcut.openKeys(nil)
        watch?.invalidate(); watch = nil; store.onScreen = false
        stopTyping(closing: true); dropEmptyForm(); formUntil = Date().addingTimeInterval(600)
        keys.release()
        if pointerInside() { waitForPointerToLeave() }
        morph { model.expanded = false }
    }

    // MARK: Typing in the form

    /// Hands the keyboard to a field. A click outside closes the board and keeps what was typed.
    private func startTyping(_ f: SubscriptionForm.Field) {
        guard model.expanded, model.tab == .subscriptions else { return }
        if !panel.isKeyWindow {
            Shortcut.openKeys(nil)
            let leave = keys.onLeave; keys.onLeave = {}; keys.release(); keys.onLeave = leave
            panel.typing = true; panel.makeKey()
        }
        model.typing = f
    }
    private func stopTyping(closing: Bool = false) {
        guard panel.typing else { return }
        panel.typing = false; panel.makeFirstResponder(nil); model.typing = nil
        // Through the invisible window, because closing that one hands the keyboard back to the app in front.
        if panel.isKeyWindow || !closing { keys.take(near: panel.frame) }
    }
    private func dropEmptyForm() { if model.form == nil || model.form == model.formStart { endForm() } }
    private func endForm() { model.form = nil; model.formStart = SubscriptionForm(); model.formTried = false; model.formProblem = nil }
    private func setUpForm() {
        panel.onLeave = { [weak self] in self?.collapse() }
        model.type = { [weak self] f in self?.startTyping(f) }
        model.openForm = { [weak self] t in
            guard let self else { return }
            self.endForm()
            let f = t.map { SubscriptionForm($0) } ?? SubscriptionForm(after: self.store.subscriptions?.last { $0.price != nil })
            self.model.formStart = f; self.model.form = f; self.model.selected = nil
            if t == nil { self.startTyping(.name) }
        }
        model.closeForm = { [weak self] in
            guard let self else { return }
            let first = SubscriptionsPlan(self.store, self.model).isEmpty
            self.endForm()
            if first { self.collapse() } else { self.stopTyping() }
        }
        model.saveForm = { [weak self] in
            guard let self else { return }
            let f = self.model.form ?? self.model.formStart
            if let p = f.problem() { self.model.formTried = true; self.startTyping(p.field); return }
            guard let id = sample == nil ? self.store.save(f) : self.madeUpSave(f) else { self.model.formProblem = "The list couldn't be saved"; return }
            if f.kind != self.model.kind { self.model.kind = nil }     // or it would be hidden
            if f.category != self.model.category { self.model.category = nil }
            self.endForm(); self.stopTyping()
            self.model.selected = id
        }
        model.remove = { [weak self] id in
            guard let self, self.confirmed(id) else { return }
            if sample == nil { self.store.removeSubscription(id) } else { self.store.subscriptions?.removeAll { $0.id == id } }
            self.endForm(); self.stopTyping()
        }
    }
    private var formUntil = Date.distantPast
    private func madeUpSave(_ f: SubscriptionForm) -> String? {
        var new = f; new.id = nil
        guard let d = SubscriptionList.write(["subscriptions": []]), let (saved, id) = SubscriptionList.put(new, in: d), let t = SubscriptionList.read(saved)?.first else { return nil }
        store.subscriptions = (store.subscriptions ?? []).filter { $0.id != f.id } + [t]
        return id
    }

    /// Up and down choose a row, Return opens it, left and right change pages, Tab changes the option on the right, Escape closes.
    /// On a prompt, A allows, D denies and the numbers choose an answer.
    func key(_ code: Int) -> Bool {
        let picks = self.picks, at = picks.firstIndex { $0.id == model.selected }
        func first() { pickFirst() }
        let snoozing = model.snoozing == model.selected ? model.snoozing : nil
        if code != kVK_Escape, digit(code) == nil { model.snoozing = nil }
        switch code {
        case kVK_Escape: if model.snoozing != nil { model.snoozing = nil } else { collapse() }
        case kVK_DownArrow: if let at { model.selected = picks[min(at + 1, picks.count - 1)].id } else { first() }
        case kVK_UpArrow: if let at { model.selected = picks[max(at - 1, 0)].id } else { first() }
        case kVK_Return, kVK_ANSI_KeypadEnter:
            guard let at else { return false }
            picks[at].go()
        case kVK_LeftArrow, kVK_RightArrow:
            let tabs = Tab.allCases
            guard let i = tabs.firstIndex(of: model.tab) else { return false }
            model.tab = tabs[max(0, min(tabs.count - 1, i + (code == kVK_RightArrow ? 1 : -1)))]
            first()
        case kVK_Tab:       // the options on the right
            let spans = BoardModel.Span.allCases
            if model.tab == .today { model.span = spans[(spans.firstIndex(of: model.span)! + 1) % spans.count] }
            else if model.tab == .sessions, case let tools = store.filters(model.filter), !tools.isEmpty {
                let all = [nil] + tools.map(Optional.some)
                model.filter = all[((all.firstIndex(of: model.filter) ?? -1) + 1) % all.count]
            }
            else if model.tab == .subscriptions, case let p = SubscriptionsPlan(store, model), !p.showsForm, !p.kinds.isEmpty {
                let all = [nil] + p.kinds.map(Optional.some)
                model.kind = all[(all.firstIndex(of: p.kind)! + 1) % all.count]
            } else { return false }
            first()
        case kVK_ANSI_N where model.tab == .subscriptions && !store.listBroken:
            if model.form == nil { model.openForm(nil) } else { model.type(.name) }
        case kVK_ANSI_C where model.tab == .subscriptions && !store.listBroken:
            let p = SubscriptionsPlan(store, model), all = [nil] + p.categories.map(Optional.some)
            guard !p.showsForm, all.count > 1 else { return false }
            model.category = all[(all.firstIndex(of: p.category)! + 1) % all.count]
            first()
        case kVK_ANSI_P where model.tab == .today && model.selected?.hasPrefix("g:") == true:
            let p = TodayPlan(store, model).push
            guard let u = p.rows.first(where: { PushPlan.id($0) == model.selected }), u.remote != nil, u.behind == 0, case .ready? = p.states[u.root] else { return false }
            if p.stops(u).isEmpty || p.isOpen(u) { model.push(u) } else { model.toggle(PushPlan.id(u)) }
        case kVK_ANSI_T where model.tab == .mac:
            model.testSpeed()
        default:
            guard let s = pickedSession else { return false }
            if model.tab == .sessions {
                if code == kVK_ANSI_E, s.canCheck { model.openPending(s); return true }
                if code == kVK_ANSI_X, store.pendings[s.id]?.opened == true { model.closePending(s); return true }
                if code == kVK_ANSI_V, s.canReview, store.reviews[s.id]?.isRunning != true { model.review(s); return true }
                if let r = store.reviews[s.id] {
                    if code == kVK_ANSI_X { model.closeReview(s); return true }
                    if code == kVK_ANSI_C, !r.findings.isEmpty { model.useReview(s); return true }
                }
            }
            if s.away != nil { if code == kVK_ANSI_P { model.bringBack(s) }; return code == kVK_ANSI_P }
            if s.state == .needsYou {
                if snoozing != nil, let n = digit(code) {
                    if n < Snooze.allCases.count { model.putAway(s, Snooze.allCases[n].end()) }
                    return n < Snooze.allCases.count
                }
                if code == kVK_ANSI_S { model.snoozing = snoozing == nil ? s.id : nil; return true }
                if code == kVK_ANSI_R { model.putAway(s, nil); return true }
            }
            guard let ask = s.ask else { return false }
            if ask.questions.isEmpty {
                if code == kVK_ANSI_A, !ask.tooLong { model.allow(ask) } else if code == kVK_ANSI_D { model.deny(ask) } else { return false }
            } else if let n = digit(code), n < AskPlan.question(ask).options.count {
                model.choose(ask, n)
            } else { return false }
        }
        return true
    }

    /// 0 for the 1 key.
    private func digit(_ code: Int) -> Int? { [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9].firstIndex(of: code) }

    // MARK: Prompts

    private var toldAsks = Set<Int>()

    private func setUpAnswers() {
        model.allow = { [weak self] a in self?.answer(a, a.allowed) }
        model.deny = { [weak self] a in self?.answer(a, a.denied) }
        model.choose = { [weak self] a, i in
            guard let self, self.steady() else { return }
            let q = AskPlan.question(a)
            if q.several { self.model.marked[a.id, default: []].formSymmetricDifference([i]) } else { self.next(a, q.options[i].label) }
        }
        model.send = { [weak self] a in
            guard let self, let m = self.model.marked[a.id], !m.isEmpty else { return }
            self.model.marked[a.id] = nil
            self.next(a, m.sorted().map { AskPlan.question(a).options[$0].label }.joined(separator: ", "))
        }
        guard sample == nil else { return }
        model.answersOn = AnswerSetup.isOn()
        let helper = Bundle.main.path(forResource: "answer", ofType: nil)
        if model.answersOn, let helper { try? AnswerSetup.installHelper(helper) }       // keep it up to date
        model.setAnswers = { [weak self] on in
            guard let self else { return }
            do { try AnswerSetup.set(on, helperFrom: helper); self.model.problem = nil }
            catch { self.model.problem = (error as? AnswerSetup.Failed)?.why ?? "Claude Code's settings couldn't be changed" }
            self.model.answersOn = AnswerSetup.isOn()
        }
        store.takeAsks { [weak self] in
            guard let self else { return }
            let open = Set(self.store.desk.asks.map(\.id))
            self.model.answers = self.model.answers.filter { open.contains($0.key) }; self.model.marked = self.model.marked.filter { open.contains($0.key) }
            if let a = self.model.notice?.ask, !open.contains(a.id) { self.morph { self.model.notice = nil } }
            if !open.isSubset(of: self.toldAsks) { DispatchQueue.main.asyncAfter(deadline: .now() + 3.1) { self.startNotices() } }
        }
    }

    /// False right after the board opened or a prompt came in, so a click or key meant for something else can't answer it.
    private func steady() -> Bool {
        let newest = store.sessions.compactMap { $0.ask?.at }.max() ?? .distantPast
        return Date().timeIntervalSince(max(openedAt, newest)) > 0.7
    }
    private func answer(_ a: Ask, _ d: Data) {
        guard steady() else { return }
        if sample == nil { store.desk.finish(a.id, d) } else { answered = d; store.dropAsk(a.id) }
    }
    private func next(_ a: Ask, _ choice: String) {
        let all = (model.answers[a.id] ?? []) + [choice]
        if all.count == a.questions.count { answer(a, a.answered(all)) } else { model.answers[a.id] = all }
    }

    // Alerts wait until someone is at the Mac, then show for 12 seconds, one at a time.
    private var waiting: [Notice.Kind: [Session]] = [:], notices: Timer?, lowDisk: Disk?, answered: Data?, doneReviews: [(Session, Review)] = [], copied: String?

    func tell(_ kind: Notice.Kind, _ list: [Session]) {
        guard kind == .snooze || (kind == .done ? model.doneAlerts : model.alerts) else { return }
        waiting[kind, default: []].removeAll { old in list.contains { $0.id == old.id } }
        waiting[kind, default: []] += list
        startNotices()
    }

    private func startNotices() {
        if notices == nil { notices = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.showNotice() } }
        showNotice()
    }

    private func showNotice() {
        guard model.notice == nil, moving == 0,
              CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 30 || CommandLine.arguments.contains("--notice") else { return }
        // A prompt gets a few seconds first, in case it is being answered in Claude Code already.
        if model.expanded { toldAsks.formUnion(store.desk.asks.map(\.id)) }
        if let s = store.sessions.first(where: { $0.ask.map { !toldAsks.contains($0.id) && $0.at.timeIntervalSinceNow < -3 } ?? false }), let a = s.ask {
            toldAsks.insert(a.id)
            if model.askAlerts { openedAt = Date(); show(Notice(kind: .ask, sessions: [s], ask: a)); return }
        }
        if let d = lowDisk {
            lowDisk = nil
            if model.diskAlerts, !model.expanded { show(Notice(kind: .disk, sessions: [], disk: d)); return }
        }
        let due = store.dueCharges()
        if !due.isEmpty, model.chargeAlerts, !model.expanded {
            store.told(due); show(Notice(kind: .charge, sessions: [], charges: due)); return
        }
        if let b = store.dueBill(), model.chargeAlerts, !model.expanded {
            store.toldBill(b.keys); show(Notice(kind: .bill, sessions: [], bill: (b.title, b.text))); return
        }
        if !model.expanded, let n = store.takeNightNews() { show(Notice(kind: .night, sessions: [], night: n)); return }
        let papers = store.newPapers()
        if !papers.isEmpty, model.paperAlerts, !model.expanded {
            store.told(papers); show(Notice(kind: .paper, sessions: [], papers: papers)); return
        }
        if model.expanded { doneReviews = [] } else if !doneReviews.isEmpty {
            let (s, r) = doneReviews.removeFirst()
            show(Notice(kind: .review, sessions: [s], review: r)); return
        }
        for kind in [Notice.Kind.usage, .snooze, .done] {
            // Leave out sessions that went back to work or were put away in the meantime. The open board already shows the rest.
            let list = (waiting.removeValue(forKey: kind) ?? []).filter { s in store.sessions.first { $0.id == s.id }.map { $0.state != .working && $0.away == nil } ?? false }
            guard !list.isEmpty, !model.expanded else { continue }
            show(Notice(kind: kind, sessions: list))
            return
        }
        notices?.invalidate(); notices = nil
    }

    private func show(_ n: Notice) {
        morph(to: Board.noticeSize(n, notch: model.notch)) { model.notice = n }
        shown += 1
        hideNotice(shown, after: n.ask == nil && n.kind != .charge && n.kind != .bill && n.kind != .paper && n.kind != .night ? 12 : 30)
    }

    private var shown = 0
    private func hideNotice(_ n: Int, after s: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + s) { [weak self] in
            guard let self, self.shown == n, self.model.notice != nil else { return }
            if self.pointerInside() { self.hideNotice(n, after: 2) } else { self.morph { self.model.notice = nil } }
        }
    }
}

extension AppDelegate {
    /// Runs the shortcut and keys against made-up sessions and prints what happened.
    /// It waits for a pause in typing, because it takes the keyboard for a moment.
    func selfTest() {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        var opened: String?
        model.openSession = { [weak self] s in opened = s.id; self?.collapse() }
        func press(_ code: Int) {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: keys.windowNumber, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code)).map(keys.sendEvent)
        }
        func hot(_ id: UInt32) {
            var e: EventRef?, key = EventHotKeyID(signature: 0x5342_4F44, id: id)
            CreateEvent(nil, OSType(kEventClassKeyboard), UInt32(kEventHotKeyPressed), 0, 0, &e)
            guard let e else { return }
            SetEventParameter(e, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID), MemoryLayout<EventHotKeyID>.size, &key)
            SendEventToEventTarget(e, GetApplicationEventTarget())
        }
        func shortcut() { hot(Shortcut.main) }
        /// Into the form, which has the keyboard then.
        func type(_ s: String, _ code: Int = 0, _ f: NSEvent.ModifierFlags = []) {
            for c in s {
                guard let e = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: f, timestamp: 0, windowNumber: panel.windowNumber, context: nil, characters: String(c), charactersIgnoringModifiers: String(c), isARepeat: false, keyCode: UInt16(code)) else { continue }
                if f.contains(.command) { _ = panel.performKeyEquivalent(with: e) } else { panel.sendEvent(e) }
            }
        }
        func field() -> String? { (panel.firstResponder as? NSTextView)?.string }
        var count = 0, needing = 0
        /// On the line with the buttons of a row that is the first one on the board.
        func click(row: String, fromRight x: CGFloat) {
            let board = Board(store, model)
            guard board.picks(store, model).first?.id == row else { return print("FAIL  row \(row) isn't first") }
            let down: CGFloat = board.density == .counts ? 16 : 37
            let at = NSPoint(x: panel.frame.width - Metrics.earOpen - Metrics.side - 12 - x, y: panel.frame.height - model.notch.height - 6 - Metrics.limitsHeight(store.limits) - Metrics.header - down)
            for t in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                NSEvent.mouseEvent(with: t, location: at, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1).map(panel.sendEvent)
            }
        }
        func say(_ ok: Bool, _ what: String) { print(ok ? "ok    \(what)" : "FAIL  \(what)"); fflush(stdout) }
        func text(_ d: Data?) -> String { d.map { String(decoding: $0, as: UTF8.self) } ?? "" }
        let steps: [() -> Void] = [
            { say(self.hasShortcut, "shortcut is registered"); shortcut() },
            { say(self.model.expanded && self.keys.isKeyWindow, "shortcut opens the board and takes the keyboard")
              say(self.model.selected == "0", "the first session is picked"); press(kVK_DownArrow); press(kVK_DownArrow); press(kVK_UpArrow)
              say(self.model.selected == "1", "arrows move the pick"); print(String(format: "      first opening took %.2fs", Date().timeIntervalSince(self.openedAt) - 0.25)); self.openedAt = Date(); press(kVK_ANSI_A)
              say(self.answered == nil, "a prompt can't be answered in the first moment") },
            {}, {}, {},
            { press(kVK_ANSI_A); say(text(self.answered).contains("\"allow\""), "A allows"); self.answered = nil
              self.model.selected = "2"; press(kVK_ANSI_9); press(kVK_ANSI_2); say(self.answered == nil && self.model.answers[2] == ["In the cloud"], "a number answers the first question")
              press(kVK_ANSI_1); press(kVK_ANSI_2); say(self.answered == nil && self.model.marked[2] == [0, 1], "where several are allowed, numbers mark them")
              self.model.send(self.store.sessions[2].ask!); say(text(self.answered).contains("Android, iOS") && text(self.answered).contains("In the cloud"), "all answers are sent together") },
            { self.model.selected = "5"; press(kVK_ANSI_E); say(self.store.pendings["5"]?.opened == true, "E shows what is left"); press(kVK_ANSI_X); say(self.store.pendings["5"]?.opened == false, "X goes back to one line")
              press(kVK_Tab); press(kVK_Tab)
              say(self.model.filter == .codex, "Tab filters by tool"); press(kVK_Tab)
              press(kVK_RightArrow); say(self.model.tab == .today, "right arrow changes pages"); press(kVK_Tab); press(kVK_Tab)
              say(self.model.span == .week && self.model.selected == "p:w:Claude:storefront", "Tab goes to the week"); press(kVK_Return)
              say(self.model.openedProjects.contains("w:Claude:storefront"), "Return opens a project"); press(kVK_RightArrow)
              say(self.model.tab == .mac && self.model.selected == "load:CPU", "the arrows work on the System page too"); press(kVK_ANSI_T); say(self.store.testingSpeed, "T starts a speed test")
              press(kVK_Return); say(self.model.openLoad == .cpu && self.store.openLoad == .cpu, "Return shows the apps that use the CPU"); press(kVK_DownArrow); press(kVK_Return); say(self.model.openLoad == .gpu, "one tile at a time"); press(kVK_Return); say(self.model.openLoad == nil, "and closes it again")
              (0..<2).forEach { _ in press(kVK_DownArrow) }; say(self.model.selected == "disk", "the disk comes after the tiles"); press(kVK_DownArrow); press(kVK_Return); press(kVK_DownArrow); press(kVK_Return)
              say(self.model.showCleanup && self.model.askStop != nil && self.store.leftovers!.count == 4, "Return on an old copy only asks"); press(kVK_Return)
              say(self.store.leftovers!.count == 3, "the second one moves it")
              let s = self.store.servers![1]
              self.model.stop(s, false); say(self.model.askStop == s.id && self.model.stopping.isEmpty, "one click on Stop only asks")
              self.model.stop(s, false); say(self.model.askStop == nil && self.model.stopping[s.id] != nil, "the second one stops")
              (0..<2).forEach { _ in press(kVK_RightArrow) }; let t = self.store.subscriptions![0]
              func now() -> Subscription { self.store.subscriptions![0] }
              say(self.model.tab == .subscriptions && self.model.selected == t.id, "the last page is Subscriptions"); press(kVK_Return); say(self.model.openedProjects.contains(t.id), "Return shows the details")
              func shown() -> [SubscriptionForm.Kind?] { SubscriptionsPlan(self.store, self.model).groups.flatMap(\.list).map(\.kind) }
              press(kVK_Tab); say(Set(shown()) == [.trial], "Tab filters the subscriptions"); press(kVK_Tab); press(kVK_Tab); say(shown() == [.free] && self.model.selected == "t:Network", "one kind at a time")
              press(kVK_Tab); say(Set(shown()).count == 3, "and goes back to all"); press(kVK_Return); press(kVK_Return)
              self.model.mark(t, .active); say(now().group() == .active && now().nextRenewal() == t.trialEnds && ChargeAlert.stage(now()) == nil, "a kept trial becomes active and renews on the day it ends")
              self.model.mark(t, .cancelled); say(now().group() == .cancelled && ChargeAlert.stage(now()) == nil, "a cancelled one stops asking")
              self.model.mark(t, nil); say(now().group() == .decide, "and can be undone")
              func about() -> Set<Category?> { Set(SubscriptionsPlan(self.store, self.model).groups.flatMap(\.list).map(\.category)) }
              press(kVK_ANSI_C); say(about() == [.tech] && self.model.selected == t.id, "C shows one category"); press(kVK_Tab); press(kVK_Tab); say(self.model.kind == .paid && about() == [.tech] && shown().count == 2, "inside the filter that is on")
              press(kVK_ANSI_C); press(kVK_ANSI_C); say(about() == [.tech, .entertainment] && self.model.category == nil, "and goes back to everything"); press(kVK_Tab); press(kVK_Tab); say(self.model.kind == nil, "and so does Tab")
              count = self.store.subscriptions!.count; press(kVK_ANSI_N) },
            { say(self.panel.isKeyWindow && !self.keys.isVisible && self.model.typing == .name && field() == "", "N opens the form and types in the first field"); type("Figmaa"); type("\u{7f}", kVK_Delete); type("\r", kVK_Return) },
            { say(self.model.form?[.name] == "Figma" && self.model.typing == .date, "Return goes to the date"); type("soon"); type("\r", kVK_Return) },
            { say(self.model.typing == .price, "and then to the price"); type("$15"); type("\r", kVK_Return) },
            { say(self.model.formTried && self.model.typing == .date && self.store.subscriptions!.count == count, "a date that can't be read isn't saved"); type("a", kVK_ANSI_A, .command); type("14 days"); type("\t", kVK_Tab) },
            { say(self.model.form?[.date] == "14 days" && self.model.typing == .price, "Command A and Tab work"); type("\t", kVK_Tab) },
            { type("4111 1111 1111 4821"); self.panel.onLeave() },
            { say(!self.model.expanded && !self.panel.isKeyWindow && !self.keys.isVisible && NSWorkspace.shared.frontmostApplication?.processIdentifier == front, "a click outside closes the board and gives the keyboard back") }, {},
            { self.expand(byKeyboard: true) },
            { say(self.model.tab == .subscriptions && self.model.form?[.card] == "4111 1111 1111 4821", "what was typed is still there"); press(kVK_Return) },
            { say(self.model.typing == .name, "Return types on"); self.model.type(.note) }, { type("\r", kVK_Return) },
            { let new = self.store.subscriptions!.last!
              say(self.store.subscriptions!.count == count + 1 && new.name == "Figma" && new.price == 15 && new.daysLeft() == 13 && new.card == "ending 4821", "Return on the last field saves it, without the card number")
              say(self.model.form == nil && self.keys.isKeyWindow && !self.panel.isKeyWindow && self.model.selected == new.id, "and the arrows work again"); say(new.category == .tech && new.projects.isEmpty, "the name gave it a category"); self.model.openForm(new); self.model.type(.projects) },
            { type("storefront, site"); type("\r", kVK_Return) },
            { let new = self.store.subscriptions!.last!; say(new.projects == ["storefront", "site"] && new.name == "Figma", "projects can be typed"); self.model.openForm(new); self.model.type(.plan) },
            { type("Pro"); type("\u{1b}", kVK_Escape) },
            { let new = self.store.subscriptions!.last!; say(self.model.form == nil && self.model.expanded && new.plan == "" && self.keys.isKeyWindow, "Escape leaves an entry as it was")
              self.model.remove(new.id); say(self.store.subscriptions!.count == count + 1, "one click on Remove only asks"); self.model.remove(new.id); say(self.store.subscriptions!.count == count, "the second one removes it")
              self.openedAt = .distantPast
              (0..<4).forEach { _ in press(kVK_LeftArrow) }; press(kVK_Return) },
            { say(opened == "0" && !self.model.expanded, "Return opens the picked session and closes the board")
              say(!self.keys.isKeyWindow && !self.keys.isVisible, "the keyboard is given back"); shortcut() },
            { say(self.model.expanded, "it opens again"); press(kVK_Escape) },
            { say(!self.model.expanded && !self.keys.isVisible, "Escape closes it"); shortcut() },
            { say(self.model.expanded, "and again"); shortcut() },
            { say(!self.model.expanded && !Shortcut.hasOpenKeys, "the shortcut also closes it"); self.expand() },
            { say(self.model.expanded && !self.keys.isVisible && Shortcut.hasOpenKeys, "opened with the pointer, typing stays with the app in front"); hot(100 + UInt32(kVK_DownArrow)) },
            { say(self.keys.isKeyWindow && self.model.selected == "0" && !Shortcut.hasOpenKeys, "an arrow key takes the keyboard"); let now = self.model.selected; press(kVK_DownArrow); say(self.model.selected != now, "and the next one moves on"); press(kVK_Escape) },
            { say(!self.model.expanded && !self.keys.isVisible, "Escape closes it"); self.expand() },
            { shortcut() },
            { say(self.model.expanded && self.keys.isKeyWindow && self.model.selected == "0", "the shortcut takes the keyboard of a board opened with the pointer"); press(kVK_Escape) },
            { self.store.setSample(madeUp(14)); needing = self.store.count(.needsYou); shortcut() },
            { press(kVK_ANSI_S); say(self.model.snoozing == "0", "S asks how long to snooze"); press(kVK_Escape); say(self.model.expanded && self.model.snoozing == nil, "Escape only takes that back")
              press(kVK_ANSI_S); press(kVK_ANSI_2); let until = self.store.away["0"]?.until?.timeIntervalSinceNow ?? 0
              say(abs(until - 10800) < 5 && self.store.count(.needsYou) == needing - 1 && self.model.selected != "0", "2 snoozes it for 3 hours and goes on to the next one")
              let next = self.model.selected!; press(kVK_ANSI_R); say(self.store.away[next] != nil && self.store.away[next]?.until == nil && self.store.count(.needsYou) == needing - 2, "R removes one")
              self.model.showIdle = true; self.model.selected = "0"; press(kVK_ANSI_P); say(self.store.away["0"] == nil && self.store.count(.needsYou) == needing - 1, "P puts one back") },
            { click(row: "0", fromRight: 109); say(self.model.expanded && self.store.away["0"] != nil && self.store.away["0"]?.until == nil, "a click on Remove removes it, and doesn't open it"); self.store.bringBack(self.store.sessions.first { $0.id == "0" }!); self.model.selected = "0" },
            { click(row: "0", fromRight: 188); say(self.model.snoozing == "0", "a click on Snooze asks how long"); press(kVK_Escape); opened = nil },
            { click(row: "0", fromRight: 500); say(opened == "0" && !self.model.expanded, "a click on the rest of the row opens it") },
            { shortcut() },
            { self.model.selected = "0"; press(kVK_ANSI_V); say(self.store.reviews["0"]?.by == .claude && self.store.reviews["0"]?.isRunning == true, "V asks the other tool for a review"); press(kVK_ANSI_C); say(self.copied == nil, "there is nothing to copy yet")
              var r = self.store.reviews["0"]!; r.state = madeUpFindings; r.ended = Date(); r.folder = "/p"; self.store.setReview("0", r); press(kVK_ANSI_X); say(self.store.reviews["0"] == nil, "X closes it"); self.store.setReview("0", r) },
            { click(row: "0", fromRight: 264); say(self.store.reviews["0"]?.isRunning == true && self.model.expanded, "a click on Review asks again"); var r = self.store.reviews["0"]!; r.state = madeUpFindings; r.ended = Date(); self.store.setReview("0", r) },
            { opened = nil; press(kVK_ANSI_C); say(opened == "0" && self.copied?.contains("1. src/cart/total.ts:42") == true, "C copies the problems and opens the session") }, {},
            { self.store.papers = [Paper(text: "Invoice 09 is due", page: "invoices", from: "2026-12-18")]; shortcut() },
            { say(self.model.selected == "0", "with a line from Paperwork, the first session is still picked"); press(kVK_UpArrow); say(self.model.selected == Board.paperID, "the line is above it"); press(kVK_Return); say(self.openedPaper?.absoluteString == "paperwork://invoices" && !self.model.expanded, "Return opens Paperwork"); self.store.papers = [] },
            { self.expand() }, { hot(100 + UInt32(kVK_Escape)) },
            { say(!self.model.expanded && !Shortcut.hasOpenKeys, "Escape closes that one too")
              say(NSWorkspace.shared.frontmostApplication?.processIdentifier == front && !NSApp.isActive, "the app in front never changed"); exit(0) }]
        func run(_ i: Int) { steps[i](); if i + 1 < steps.count { DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { run(i + 1) } } }
        func whenQuiet(_ tries: Int) {
            if CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: .keyDown) > 4 { run(0) }
            else if tries == 0 { print("skipped: someone is typing"); exit(2) }
            else { DispatchQueue.main.asyncAfter(deadline: .now() + 1) { whenQuiet(tries - 1) } }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { whenQuiet(30) }
    }
}

// --dump prints what the board would show. --render <file> draws it with made-up sessions.
let args = CommandLine.arguments
if args.contains("--dump") {
    let store = SessionStore(), t0 = Date()
    let list = store.load(), t1 = Date()
    _ = store.load()
    for s in list {
        let eta: String
        switch s.eta { case .left(let a, let b): eta = rangeText(a, b); case .overdue: eta = "longer than usual"; case nil: eta = s.inBackground ? "in background" : "" }
        defer { for h in s.helpers { print("      \(h.kind.rawValue): \(h.name) | \(h.activity) | \(shortTime(Date().timeIntervalSince(h.started)))") } }
        print("[\(s.state.label)] \(s.provider.rawValue) \(s.project) | \(s.title) | \(s.detail.prefix(90)) | \(shortTime(Date().timeIntervalSince(s.since))) \(eta) | window: \(Opener.window(for: s.cwd)?.path ?? "none")")
    }
    var codex: Limits?, antigravity: Limits?
    if args.contains("--ask") {
        let t = Date(); var claude = false
        DispatchQueue.concurrentPerform(iterations: 3) { i in if i == 0 { claude = UsageRequest.claude() } else if i == 1 { codex = UsageRequest.codex() } else { antigravity = UsageRequest.antigravity() } }
        print("asked Claude:", claude, "Codex:", codex != nil, "Antigravity:", antigravity != nil, String(format: "%.1fs", Date().timeIntervalSince(t)))
    }
    for (name, l) in [("Claude", store.loadLimits()), ("Codex", codex), ("Antigravity", antigravity), ("Antigravity's other models", antigravity.flatMap { $0.other.map { o in Limits(fiveHour: o.fiveHour, weekly: o.weekly, asOf: Date()) } })] {
        guard let l else { continue }
        for (n, x) in [("\(name) 5-hour", l.fiveHour), ("\(name) weekly", l.weekly)] {
            print("\(n): \(x?.left(Date()) ?? -1)% left, resets in \(longTime(x?.resets?.timeIntervalSinceNow ?? 0)), \(x?.runsOut(Date()).map { "may run out in " + longTime($0.timeIntervalSinceNow) } ?? "lasts until the reset")")
        }
        print("limits are \(shortTime(-l.asOf.timeIntervalSinceNow)) old")
    }
    if args.contains("--load") {
        var m = LoadMeter(), t = Date()
        for i in 0..<4 { if i > 0 { Thread.sleep(forTimeInterval: 2) }; t = Date(); let g = LoadMeter.graphics(); m.add(ticks: LoadMeter.ticks(), clients: g.clients, busy: g.busy, memory: LoadMeter.memory(), at: t) }
        print(String(format: "one look took %.1f ms", Date().timeIntervalSince(t) * 1000))
        var l = m.load; t = Date(); l.heat = LoadMeter.heat()
        print(String(format: "temperature took %.1f ms", Date().timeIntervalSince(t) * 1000))
        let f = LoadFacts.read(LoadFacts()), r = AppReader()
        for k in l.kinds {
            let w = l.words(k); t = Date(); let a = r.read(k)
            print("\(k.rawValue): \([w.value, w.corner].filter { !$0.isEmpty }.joined(separator: ", ")), level \(w.level) | \(f.line(k, l).joined(separator: ", "))" + (a.isEmpty ? "" : String(format: " | apps took %.2fs", Date().timeIntervalSince(t))))
            for u in a { print("   \(u.name) | \(u.detail) | \(k == .memory ? memoryText(u.amount) : shareText(u.amount))") }
        }
    }
    if args.contains("--week") {
        let t = Date(), use = UsageReader().load()
        for p in Provider.allCases {
            let l = p == .claude ? store.loadLimits() ?? json(home + "/.claude.json").flatMap(parseLimits) : p == .codex ? codex : antigravity, w = l?.weekly
            let since = w?.resets.map { $0.addingTimeInterval(-w!.window) } ?? t.addingTimeInterval(-7 * 86400)
            print("\(p.rawValue), since \(since.formatted()), used \(w?.used ?? 100)")
            for u in splitUse(use, provider: p, since: since, used: w?.used ?? 100) { print("  \(percent(u.share))  \(u.name): " + u.sessions.prefix(4).map { "\($0.title) \(percent($0.share))" }.joined(separator: ", ")) }
        }
        print(String(format: "added up in %.2fs", Date().timeIntervalSince(t)))
    }
    if args.contains("--changes") {
        for s in list {
            let t = Date(); guard let (c, mine, since) = Reviewer.changes(s) else { print("  \(s.id.prefix(8)) \(s.project): not in git"); continue }
            print(String(format: "  \(s.id.prefix(8)) \(s.project): %.1fs, \(c.files.count) \(c.uncommitted ? "uncommitted " : "")files in \((c.root as NSString).lastPathComponent) since \(Date(timeIntervalSince1970: since).formatted()), \(c.files.filter { mine.contains(c.root + "/" + $0) }.count) of them edited by it, \(c.diff.utf8.count / 1000) KB, \(c.left.count) too long, \(c.more) left out", Date().timeIntervalSince(t)))
        }
    }
    if let i = args.firstIndex(of: "--review"), i + 1 < args.count, let s = list.first(where: { $0.id.hasPrefix(args[i + 1]) }) {
        let t = Date(), by = args.contains("--claude") ? Provider.claude : args.contains("--codex") ? .codex : s.provider.reviewer
        print(Reviewer.run(s, by: by, step: { s, c in print("  \(s), \(c.diff.utf8.count / 1000) KB, \(c.left.count) too long, \(c.more) left out"); fflush(stdout) }, started: { _ in }), String(format: "in %.0fs, ", Date().timeIntervalSince(t)) + Reviewer.spent)
    }
    if let i = args.firstIndex(of: "--pending"), i + 1 < args.count, let s = list.first(where: { $0.id.hasPrefix(args[i + 1]) }) {
        guard let log = PendingReader.reader(s) else { print("  its log isn't there"); exit(1) }
        let t = Date(); log.update(); let read = Date()
        if args.contains("--text") { print(PendingReader.prompt(log.state, s)); exit(0) }
        let p = PendingReader.run(s, log, Pending(by: s.provider, run: s.since, working: s.state == .working), started: { _ in })
        print("  \(p.title), \(p.eta().map { "\($0)" } ?? "no time")"); p.left.forEach { print("  left: \($0)") }; p.you.forEach { print("  for you: \($0)") }
        print(String(format: "  read %d steps in %.1fs, asked in %.1fs", log.state.count, read.timeIntervalSince(t), Date().timeIntervalSince(read)))
    }
    if args.contains("--night") {       // what could go on tonight. Asks a small model about each session, and starts nothing.
        let l = Tonight.sessions(open: list, work: DayReader().load(), away: [:], night: nil)
        for s in l.prefix(8) {
            let t = Date(), o = Tonight.read(NightOffer(session: s))
            print("  \(s.project), \(s.title), stopped \(shortTime(-s.since.timeIntervalSinceNow)) ago, in \(o.folder.replacingOccurrences(of: home, with: "~")), \(o.problem ?? "read in \(shortTime(-t.timeIntervalSinceNow))")"); o.left.forEach { print("    left: \($0)") }; o.you.forEach { print("    for you: \($0)") }
            if args.contains("--text"), !o.left.isEmpty { print(Tonight.task(o, o.left).prefix(2500)); print(Tonight.arguments(o, o.left, file: "FILE")) }
        }
        print("  Lineup: \(Tonight.lineup() ?? "not built"), on battery: \(Tonight.onBattery())")
    }
    if args.contains("--push") {        // what isn't pushed yet and what is in it. With --dry and a name, git asks the server but sends nothing.
        let t = Date(), repos = PushReader.repos(in: SessionStore.projectFolders(list)), t1 = Date(), l = PushReader.all(repos, names: SessionStore.aliases()), own = PushCheck.own()
        print(String(format: "  \(repos.count) repositories found in %.1fs, read in %.1fs", t1.timeIntervalSince(t), Date().timeIntervalSince(t1)))
        for u in l {
            let t = Date(), hashes = u.commits.map(\.hash), known = u.remote == nil ? [:] : PushCheck.look(u.root, hashes, own: own)
            print(String(format: "  \(u.name) \(u.branch): \(hashes.count) not on \(u.remote == nil ? "any server" : u.server)\(u.isNew ? ", a new branch" : ""), \(u.behind) newer there, \(u.open) open, newest \(shortTime(-u.at.timeIntervalSinceNow)) old, checked in %.1fs", Date().timeIntervalSince(t)))
            if let known { for f in PushCheck.sum(hashes, known).prefix(12) { print("      \(f.level): \(f.text)  \(f.file) \(f.commit.prefix(7))") } } else { print("      couldn't be checked") }
            if let i = args.firstIndex(of: "--dry"), i + 1 < args.count, args[i + 1] == u.name { print("      dry run: \(Pusher.run(u, dry: true) ?? "would work")") }
        }
    }
    if args.contains("--bill") { let t = Date(), f = BillReader.find(); print("  export: \(f.table ?? f.problem ?? "off")", f.table.map { "\(BillReader.read($0))" } ?? "", String(format: "in %.1fs", Date().timeIntervalSince(t))) }
    if args.contains("--cleanup") {
        let t = Date(), tops = SessionStore.projectFolders(list) + [CodexSessions.dir + "/worktrees"]
        let places = MacReader.places()
        print(String(format: "  read what runs where in %.1fs", Date().timeIntervalSince(t)))
        Cleaner.timed = { what, s in if s > 0.5 { print(String(format: "  %.1fs  ", s) + what); fflush(stdout) } }
        let r = Cleaner.look(in: tops, busy: list.map(\.cwd) + places)
        for l in r.found { print("  \(gigabytes(l.bytes))  \(l.project): \(l.detail), \(shortTime(-l.lastUsed.timeIntervalSinceNow)) old  \(l.paths[0].replacingOccurrences(of: home, with: "~"))") }
        for k in r.kept { print("  kept \(k.project), \((k.path as NSString).lastPathComponent): \(k.why)") }
        print(tops, String(format: "looked in %.1fs", Date().timeIntervalSince(t)))
    }
    print(String(format: "first read %.2fs, next read %.3fs", t1.timeIntervalSince(t0), Date().timeIntervalSince(t1)))
    exit(0)
}
if let i = args.firstIndex(of: "--render"), i + 1 < args.count {
    MainActor.assumeIsolated {
        func s(_ p: String, _ t: String, _ d: String, _ st: SessionState, _ ago: Double, _ e: Eta? = nil, by: Provider = .claude) -> Session {
            Session(id: p, provider: by, pid: 0, project: p, title: t, detail: d, state: st, since: Date().addingTimeInterval(-ago), eta: e, cwd: "")
        }
        // Many sessions with long names and long questions.
        let crowd: [Session] = (0..<16).map { i in
            let state: SessionState = i < 5 ? .needsYou : i < 11 ? .working : i < 13 ? .finished : .idle
            let asks = ["Want me to push these six commits to main on GitHub?", "I found four blockers in the first run and wrote them down with what each one needs. Want me to start with the blockers, or with the small pilot on a new local branch?", "Should I?"]
            let x = s(["storefront", "api", "a-project-with-a-very-long-name", "website"][i % 4], ["Inference performance benchmarks for every model", "Coupons and refunds", "Fix", "Automated search"][i % 4], state == .needsYou ? asks[i % 3] : "Reading the log of the last deploy and comparing it with the one before", state, Double(420 * (i + 1) * (i + 1)), i % 2 == 0 ? .left(3700, 9000) : .overdue, by: i % 5 == 0 ? .codex : .claude)
            return Session(id: "\(i)", provider: x.provider, pid: 0, project: x.project, title: x.title, detail: x.detail, state: x.state, since: x.since, eta: x.eta, cwd: "")
        }
        // Limits that were just reset, which have the longest numbers.
        func full(_ five: Double?, _ week: Double?) -> Limits { Limits(fiveHour: Limit(used: 0, resets: five.map { Date().addingTimeInterval($0) }, window: 18000), weekly: Limit(used: 0, resets: week.map { Date().addingTimeInterval($0) }, window: 604800), asOf: Date()) }
        let fresh: [Provider: Limits] = [.claude: full(17930, 604000), .codex: full(17990, 86390), .antigravity: full(nil, nil)]
        let store = SessionStore(sessions: args.contains("--crowded") ? crowd : [
            s("storefront", "Checkout redesign", "The new checkout is ready and tested on phone and desktop. Want me to push it to main, or wait until the sale ends?", .needsYou, 260),
            s("api", "Rate limits", "Ran out of Codex usage before finishing", .needsYou, 45, by: .codex),
            s("game", "Level editor", "Run the full test suite", .working, 420, .left(130, 1500)),
            { var x = s("mobile", "Offline mode", "Waiting for 2 agents and 1 command", .working, 840)
              x.inBackground = true
              x.helpers = [BackgroundTask(kind: .agent, started: Date().addingTimeInterval(-840), name: "Android: offline cache", activity: "Editing CacheStore.kt"),
                           BackgroundTask(kind: .agent, started: Date().addingTimeInterval(-830), name: "iOS: offline cache", activity: "Run the unit tests"),
                           BackgroundTask(kind: .command, started: Date().addingTimeInterval(-300), name: "Build the release app")]
              return x }(),
            s("docs", "Setup guide", "Editing install.md", .working, 1500, .overdue, by: .codex),
            s("website", "Dark mode", "Dark mode is on every page and all tests pass.", .finished, 700),
            s("notes", "Search", "Search now covers titles and tags.", .idle, 190000),
            s("scripts", "Backup job", "The backup runs nightly.", .idle, 280000),
            s("maps", "Route planner", "Asked for permission: Install the map library", .needsYou, 95, by: .antigravity),
            s("reports", "Yearly charts", "Editing charts.py", .working, 200, .left(60, 400), by: .antigravity)],
            limits: args.contains("--fresh") ? fresh : [.claude: Limits(fiveHour: Limit(used: 61, resets: Date().addingTimeInterval(9000), window: 18000),
                                     weekly: Limit(used: 38, resets: Date().addingTimeInterval(273700), window: 604800), asOf: Date()),
                     .codex: Limits(fiveHour: Limit(used: 100, resets: Date().addingTimeInterval(2900), window: 18000),
                                    weekly: Limit(used: 71, resets: Date().addingTimeInterval(90000), window: 604800), asOf: Date().addingTimeInterval(-1500)),
                     .antigravity: Limits(fiveHour: Limit(used: 24, resets: Date().addingTimeInterval(6400), window: 18000), weekly: Limit(used: 9, resets: Date().addingTimeInterval(410000), window: 604800), asOf: Date(),
                                          other: args.contains("--other") ? Limits.Pair(fiveHour: Limit(used: 52, resets: Date().addingTimeInterval(6400), window: 18000), weekly: Limit(used: 88, resets: Date().addingTimeInterval(200000), window: 604800)) : nil)])
        if args.contains("--alone") { store.setSample(store.sessions.filter { $0.provider == .claude }) }      // only Claude has sessions, all three have limits
        let model = BoardModel()
        model.preview = true
        model.expanded = !args.contains("--small")
        if args.contains("--idle") { model.showIdle = true }
        if args.contains("--codex") { model.filter = .codex }
        if args.contains("--antigravity") { model.filter = .antigravity }
        if args.contains("--more") { model.openedProjects = ["storefront"]; model.showFolders = !args.contains("--cleanup") }
        if args.contains("--cleanup") { model.showCleanup = true; model.askStop = "l:builds:website:/website/node_modules" }
        if args.contains("--today") { model.tab = .today }
        if args.contains("--week") { model.tab = .today; model.span = .week; if args.contains("--more") { model.openedProjects = ["w:Claude:storefront"] } }
        if args.contains("--paper") { store.papers = [Paper(text: "Invoice 09 is due", page: "invoices", from: "")] + (args.contains("--several") ? [Paper(text: "x", page: "", from: "")] : []); model.selected = args.contains("--picked") ? Board.paperID : nil }
        if args.contains("--offer") { model.answersOn = false; model.offerHidden = false }
        if args.contains("--prompts") {
            var l = store.sessions
            l[0].ask = args.contains("--long") ? madeUpAsk((1...30).map { "echo step \($0) && ./deploy.sh --step \($0) --region all --wait" }.joined(separator: "\n")) : madeUpAsk(); l[0].asksMore = 1; model.selected = "storefront"
            l[3].ask = madeUpQuestion(); l[3].state = .needsYou; l[3].helpers = []
            store.setSample(l)
            if args.contains("--several") { model.answers = [2: ["Both"]]; model.marked = [2: [0]] }
        }
        if args.contains("--away") {        // one row picked, one snoozed and one removed
            store.putAway(store.sessions[0], until: Snooze.hours.end()); store.putAway(store.sessions.last { $0.id == "api" }!); store.setSample(store.sessions + [s("blog", "New post", "The draft is ready. Should I publish it?", .needsYou, 900)])
            model.selected = args.contains("--back") ? "storefront" : "blog"; model.snoozing = args.contains("--times") ? "blog" : nil; model.showIdle = args.contains("--back")
        }
        if args.contains("--review") {
            func r(_ by: Provider, _ p: String, _ st: Review.State, _ files: Int, done: Bool = true) -> Review { Review(by: by, project: p, folder: "/projects/" + p, files: files, uncommitted: p == "storefront", state: st, started: Date().addingTimeInterval(-95), ended: done ? Date() : nil) }
            store.setReview("storefront", r(.codex, "storefront", madeUpFindings, 14)); store.setReview("api", r(.claude, "api", .failed("Claude has no usage left, back in 2h 30m"), 0)); store.setReview("website", r(.codex, "website", .reading(6), 6, done: false)); store.setReview("notes", r(.codex, "notes", .done([]), 3))
            model.selected = args.contains("--picked") ? "storefront" : nil
        }
        if args.contains("--pending") {
            for (i, s) in store.sessions.filter({ $0.state == .working }).enumerated() {
                store.setPending(s.id, madeUpPending(s, i == 0 ? ["Write the tests for coupons", "Update the README", "Push the branch"] : i == 1 ? ["Wait for the last agent", "Merge the three branches", "Run every test", "Build the installer"] : ["Check the links", "Add the pictures"], i == 1 ? ["Turn on push notifications in the Firebase console"] : [], ago: i == 2 ? 200 : 70))
            }
            func open(_ id: String, _ left: [String], _ you: [String]) { if let s = store.sessions.first(where: { $0.id == id }) { var p = madeUpPending(s, left, you, ago: 15); p.opened = true; store.setPending(id, p) } }
            if args.contains("--opened") {
                if let s = store.sessions.first(where: { $0.state == .working }) { var p = store.pendings[s.id]!; p.opened = true; store.setPending(s.id, p); model.selected = s.id }
                open("website", ["Test dark mode on the settings page"], ["Decide whether the old theme can go", "Approve the deploy"])
            }
        }
        if args.contains("--mac") { model.tab = .mac }
        if args.contains("--mac"), !args.contains("--plain") { model.askStop = "e"; model.stopping = ["a": Date(), "b": Date().addingTimeInterval(-9)] }
        if args.contains("--disk") { store.disk = Disk(free: 6.2e9, total: 494e9) }
        madeUpPanels(store)
        if args.contains("--night") {
            model.tab = .today; model.span = .tonight; store.offersLoaded = true; store.onBattery = args.contains("--battery"); store.noLineup = args.contains("--missing")
            func o(_ i: Int, _ left: [String], _ you: [String], reading: Bool = false, problem: String? = nil) -> NightOffer { NightOffer(session: store.sessions[i], folder: "/p/" + store.sessions[i].project, left: left, you: you, reading: reading, problem: problem) }
            store.offers = [o(0, ["Write the tests for coupons", "Update the README with the new payment service", "Make the order page faster on phones"], ["Decide whether the old checkout can go", "Push to main"]), o(1, ["Finish the limits for each customer", "Read the limits from the settings"], []), o(5, ["Check the links on every page"], ["Approve the deploy of dark mode"]), o(6, [], []), o(7, [], [], reading: args.contains("--reading"), problem: args.contains("--problem") ? "Claude has no usage left, back in 2h 10m" : nil)]
            if !args.contains("--none") { model.chosen = [NightPlan.id(store.offers[0], 0), NightPlan.id(store.offers[0], 1), NightPlan.id(store.offers[1], 0), NightPlan.id(store.offers[1], 1), NightPlan.id(store.offers[2], 0)] }
            if args.contains("--empty") { store.offers = args.contains("--reading") ? [store.offers[4]] : [] ; store.offersLoaded = args.contains("--reading") || args.contains("--looked") }
            if args.contains("--running") || args.contains("--over") {
                let over = args.contains("--over"); store.night = Night(at: Date().addingTimeInterval(over ? -86400 * 0.9 : -3600), tasks: [])
                var a = NightJob(id: "1", project: "storefront"), b = NightJob(id: "2", project: "api"), c = NightJob(id: "3", project: "website")
                a.title = "storefront: Write the tests for coupons, and 1 more"; a.state = .done; a.worked = 2460; a.commits = 2; a.result = "The coupons have tests and the README describes the new payment service.\n\nDone:\n- 14 tests for coupons, all of them pass\n- README: refunds, test cards and the two new settings\n\nNot done:\n- The order page on phones. It needs the real photos, which aren't in the project.\n\nFor you: decide whether an expired coupon should say so, or just not count. I let it say so."
                b.title = "api: Finish the limits for each customer, and 1 more"; b.commits = over ? 1 : 0; b.state = over ? .needsYou : .running; b.note = "Wasn't allowed to: docker compose up -d"; b.worked = over ? 700 : 0; b.started = Date().addingTimeInterval(-500)
                c.title = "website: Check the links on every page"; c.commits = over ? 1 : 0; c.state = over ? .done : .waiting; c.result = "The links are checked, and two were broken."; c.worked = over ? 340 : 0
                if args.contains("--started") { a.state = .running; a.worked = 0; a.commits = 0; a.started = Date().addingTimeInterval(-6); b.state = .waiting; store.night!.at = Date() }
                store.nightJobs = [a, b, c]; if args.contains("--more") { model.openedProjects = ["j:1"] }
                if args.contains("--only") { store.offers = [] }
            }
            if args.contains("--picked") { model.selected = NightPlan.id(store.offers[0], 1) }
        }
        if args.contains("--push") {
            model.tab = .today
            if args.contains("--more") { model.openedProjects = ["g:/p/storefront", "g:/p/api", PushPlan.more]; model.selected = "g:/p/storefront" }
            if args.contains("--asks") { model.askStop = "g:/p/storefront"; store.pushFailed["/p/website"] = "GitHub didn't accept the login"; store.unpushed![2].behind = 0 }
        }
        if args.contains("--moved") { store.moved = [Moved(project: "storefront", bytes: 3.1e9, at: Date(), items: [])]; store.leftovers?.removeFirst() }
        if args.contains("--ports"), var list = store.servers {
            list += [Server(id: "m", name: "storefront-end-to-end-tests", detail: "tests/browser, playwright", ports: [], web: Set([18435] + stride(from: 61244, through: 61280, by: 3)), since: Date().addingTimeInterval(-900)),
                     Server(id: "n", name: "cluster", detail: "1 container", ports: [], web: [80, 443, 8080, 50944], since: Date().addingTimeInterval(-14400), containers: ["a"])]
            store.servers = markClashes(list); if args.contains("--more") { model.openedProjects.insert("ports:m"); model.showFolders = false }
        }
        if args.contains("--many") { store.leftovers! += (1...14).map { Leftover(kind: .builds, project: "project \($0)", paths: ["/p\($0)/node_modules"], bytes: 7.5e7, lastUsed: Date().addingTimeInterval(-86400 * 40)) } }
        if args.contains("--subscriptions") {
            model.tab = .subscriptions; model.opensAtLogin = !args.contains("--login")
            if let i = args.firstIndex(of: "--list"), i + 1 < args.count, let d = FileManager.default.contents(atPath: args[i + 1]) { store.subscriptions = SubscriptionList.read(d) }       // another list, only to look at
            if let i = args.firstIndex(of: "--opened"), i + 1 < args.count { model.openedProjects = Set(store.subscriptions!.filter { $0.name.hasPrefix(args[i + 1]) }.map(\.id)) }
            if args.contains("--more") { model.openedProjects = ["t:Designer", "t:Editor", SubscriptionsPlan.done] }
            model.category = args.contains("--tech") ? .tech : args.contains("--entertainment") ? .entertainment : nil
            if !args.contains("--form") { model.kind = args.contains("--trials") ? .trial : args.contains("--paid") ? .paid : args.contains("--free") ? .free : nil }
            if args.contains("--empty") { store.subscriptions = nil }
            if args.contains("--form") {
                var f = SubscriptionForm(); f[.name] = "Designer"; f[.date] = "14 days"; f[.price] = "$15"; f.trial = !args.contains("--paid"); model.form = f; model.typing = .price
                if args.contains("--upi") { f[.price] = ""; f.byUPI = true; f[.price] = "499"; f.every = "3 months"; f[.date] = "1 year"; model.form = f }
                if args.contains("--edit") { model.form = SubscriptionForm(store.subscriptions![0]); model.typing = nil }
                if !args.contains("--edit") { model.formStart = SubscriptionForm() } else { model.formStart = model.form! }
                if args.contains("--free") { model.form!.kind = .free }
                if args.contains("--projects") { model.form!.chosen = .tech; model.form![.projects] = "website, st"; model.typing = .projects }
                if args.contains("--wrong") { model.form![.date] = "soon"; model.formTried = true; model.typing = .date }
            }
        }
        if args.contains("--cloud") {
            store.subscriptions!.append(Subscription(id: "t:Google Cloud", name: "Google Cloud ($300)", status: .trial, trialEnds: Date().addingTimeInterval(75 * 86400), charges: false, category: .tech, projects: ["mobile"]))
            func l(_ p: String, _ used: Double, _ credit: Double) -> CloudBill.Line { .init(month: CloudBill.month(), project: p, currency: "INR", used: used, credits: -credit, promo: -credit, promoUSD: -credit / 88) }
            let part = args.contains("--most") ? 3.1 : 1.0
            store.bill = args.contains("--off") || args.contains("--ask") ? nil : CloudBill(lines: [l("storefront", 5210 * part, 5210 * part), l("mobile", 2105 * part, args.contains("--over") ? 900 : 2105 * part)], upTo: Date().addingTimeInterval(-7800), readAt: Date())
            store.billOff = args.contains("--off"); model.openedProjects.insert("t:Google Cloud"); model.kind = .trial
        }
        if args.contains("--testing") { store.testingSpeed = true }
        if let i = args.firstIndex(of: "--load"), i + 1 < args.count {
            model.openLoad = LoadKind.allCases.first { $0.rawValue.lowercased() == args[i + 1] }
            if args[i + 1] == "busy" {
                store.load.cpu = store.load.cpu.map { min(100, $0 / 6 + 90) }; store.load.memory?.used = 15.4 * 1_073_741_824; store.load.memory?.level = 2; store.load.heat = 98
                store.apps[.cpu] = (store.apps[.cpu] ?? []).map { AppUse(name: $0.name + " with a name that goes on and on", detail: "storefront, a-much-longer-project-name, website and 4 more", amount: $0.amount * 8) }; model.openLoad = .cpu
            }
            if args[i + 1] == "first" { store.load = Load(); store.apps = [:]; model.openLoad = .cpu }
            if args[i + 1] == "tight" { store.load.memory?.level = 1; store.load.memory?.used = 13.4 * 1_073_741_824; model.openLoad = .memory }
        }
        if args.contains("--untested") { store.speedTest = nil; store.speed = nil }
        if args.contains("--looking") { store.leftovers = nil; store.looking = true }
        if let i = args.firstIndex(of: "--room"), i + 1 < args.count, let h = Double(args[i + 1]) { Metrics.maxList = h }
        let full = Board(store, model).size(notch: 33)
        if args.contains("--disk") { model.expanded = false; model.notice = Notice(kind: .disk, sessions: [], disk: store.disk) }
        else if args.contains("--notice"), args.contains("--prompts") { model.expanded = false; model.notice = Notice(kind: .ask, sessions: [store.sessions[0]], ask: store.sessions[0].ask) }
        else if args.contains("--notice"), args.contains("--review") { let id = args.contains("--clean") ? "notes" : "storefront"; model.expanded = false; model.notice = Notice(kind: .review, sessions: [store.sessions.first { $0.id == id }!], review: store.reviews[id]) }
        else if args.contains("--notice"), args.contains("--cloud") { model.expanded = false; model.notice = Notice(kind: .bill, sessions: [], bill: BillAlert.due(store.cloud!, store.bill!, told: []).map { ($0.title, $0.text) }) }
        else if args.contains("--notice"), args.contains("--subscriptions") { model.expanded = false; model.notice = Notice(kind: .charge, sessions: [], charges: [store.subscriptions![args.contains("--yearly") ? 5 : 0]]) }
        else if args.contains("--notice"), args.contains("--paper") { model.expanded = false; model.notice = Notice(kind: .paper, sessions: [], papers: args.contains("--work") ? [Paper(text: "4.5 h of new work for invoice 09", page: "invoices", from: "", detail: "Ticket Shop, Seat Map")] : [Paper(text: "3 applications to check, and 2 new jobs fit you", page: "jobs", from: "", title: "Time to apply")]) }
        else if args.contains("--notice"), args.contains("--night") { model.expanded = false; model.notice = Notice(kind: .night, sessions: [], night: args.contains("--over") ? ("Last night: 2 done, 1 needs you", "api: Wasn't allowed to: docker compose up -d", false) : ("5 things can go on tonight", "storefront, api", true)) }
        else if args.contains("--notice"), args.contains("--away") { model.expanded = false; model.notice = Notice(kind: .snooze, sessions: [store.sessions.first { $0.id == "blog" }!]) }
        else if args.contains("--notice") { model.expanded = false; model.notice = Notice(kind: args.contains("--done") ? .done : .usage, sessions: [store.sessions[args.contains("--done") ? 5 : 1]]) }
        let plain = args.contains("--plain")       // only the board, for the README
        let r = ImageRenderer(content: BoardView(store: store, model: model).frame(width: full.width, height: model.expanded ? full.height : model.notice == nil ? 34 : Board.noticeSize(model.notice!, notch: CGSize(width: 185, height: 33)).height + 1).padding(plain ? 0 : 16).background(plain ? Color.clear : Color(white: 0.45)))
        r.scale = 2
        if let img = r.cgImage { try? NSBitmapImageRep(cgImage: img).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: args[i + 1])) }
    }
    exit(0)
}
if let i = args.firstIndex(of: "--open-at-login"), i + 1 < args.count {
    let s = SMAppService.mainApp
    do { if args[i + 1] == "on" { try s.register() } else if args[i + 1] == "off" { try s.unregister() } } catch { print(error.localizedDescription) }
    print(s.status == .enabled ? "on" : s.status == .requiresApproval ? "waiting for your OK in System Settings" : "off"); exit(0)
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
