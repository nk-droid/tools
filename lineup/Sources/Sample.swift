import AppKit
import SwiftUI

/// Draws the panel with made-up tasks, without showing a window. Nothing is read or saved.
@MainActor func render(to path: String, state: String) {
    let e = Engine(Place(root: NSTemporaryDirectory() + "lineup-picture")), m = PanelModel(), now = Date(), up = uptime()
    m.hasVSCode = true; m.folder = home + "/code/storefront"; m.recent = [home + "/code/storefront"]
    var n = 0
    func job(_ title: String, _ folder: String, _ s: Job.State, _ p: Provider = .claude, _ f: (inout Job) -> Void = { _ in }) -> Job {
        n += 1
        var j = Job(id: "\(n)", title: title, text: title, folder: "\(home)/code/\(folder)"); j.order = Double(n); j.state = s; j.provider = p; f(&j); return j
    }
    func done(_ title: String, _ folder: String, _ p: Provider = .claude, _ ago: Double, _ took: Double, _ files: Int, _ commits: Int, _ result: String) -> Job {
        job(title, folder, .done, p) { $0.finished = now.addingTimeInterval(-ago * 60); $0.worked = took * 60; $0.fileCount = files; $0.commits = commits; $0.result = result; $0.began = true; $0.session = "0f8fad5b-d9cb-469f-a165-70867728950e" }
    }
    let refused = job("Publish the new docs", "docs", .needsYou) {
        $0.problem = .refused; $0.note = "2 actions refused, first: git push origin main"; $0.began = true; $0.session = "0f8fad5b-d9cb-469f-a165-70867728950e"; $0.worked = 540; $0.fileCount = 6; $0.commits = 1
        $0.text = "Bring the install guide and the settings page up to date with version 3.\nThen commit, push to main and check that the page is live."
        $0.refused = [Action(tool: "Bash", input: ["command": "git push origin main"]), Action(tool: "WebFetch", input: ["url": "https://docs.example.com/install", "prompt": "Is version 3 there?"])]
        $0.result = "The install guide and the settings page now describe version 3, and the change is committed on main.\n\nI wasn't allowed to push, so the page isn't live yet. Once it is pushed, the site builds by itself in about two minutes."
        $0.files = ["docs/install.md", "docs/settings.md", "docs/index.md", "images/settings.png", "package.json", "CHANGELOG.md"]
    }
    let cli = job("Fix the 4 notes on the pricing page", "website", .needsYou) { $0.problem = .folder; $0.note = "Wants to work in ~/code/website"; $0.text = "Go through these 4 notes on http://localhost:3000/pricing and fix each one.\n\n1. The yearly price is cut off on small screens.\n2. The button should say Start free trial." }
    let running = job("Add search by colour and size", "storefront", .running) { $0.startUptime = up - 754; $0.startedAt = now.addingTimeInterval(-754); $0.text = "Let people narrow the search by colour and size.\n\nKeep the choice in the address, so a link to a search shows the same list." }
    let waiting = [job("Write tests for the search", "storefront", .waiting, .codex), job("Check that the live page shows version 3", "docs", .waiting), job("Speed up the monthly report", "reports", .waiting) { $0.permission = .auto }]
    let finished = [done("Coupons at checkout", "storefront", .claude, 14, 22, 9, 2, "Coupons work at checkout, and the total updates right away."), done("Fix the failing cart tests", "storefront", .codex, 41, 9, 2, 1, "Both tests pass again. The rounding of prices was wrong."),
                    done("Dark mode for the blog", "website", .claude, 90, 31, 14, 3, "Dark mode is on every page and all tests pass."),
                    job("Update all packages", "reports", .done) { $0.skipped = true; $0.problem = .failed; $0.note = "Tried 3 times. API Error: 529 Overloaded"; $0.finished = now.addingTimeInterval(-7000); $0.worked = 60; $0.began = true }]
    var s = Settings(); s.started = true; s.allowed = ["storefront", "docs", "reports"].map { "\(home)/code/\($0)" }
    let reset = Calendar.current.date(bySettingHour: 16, minute: 30, second: 0, of: now)!, later = reset > now ? reset : reset.addingTimeInterval(86400)

    switch state {
    case "empty": s.started = false; s.allowed = []; m.folder = nil; e.show([], s)
    case "waiting":
        e.show([job("Add search by colour and size", "storefront", .waiting) { $0.began = true; $0.limited = true; $0.notBefore = later; $0.note = "Ran out of Claude usage" }] + waiting.dropFirst() + finished.prefix(1), s, holds: [.claude: later])
    case "needsyou": e.show([refused], s); m.page = .job(refused.id); m.focus = "allow"; m.byKeyboard = true
    case "cannot":
        let j = job("Clean up old builds", "storefront", .needsYou) {
            $0.problem = .refused; $0.note = "Wasn't allowed to: Change a file"; $0.began = true; $0.worked = 80
            $0.refused = [Action(tool: "Write", input: ["file_path": "/etc/hosts", "content": "x"]), Action(tool: "Bash", input: ["command": "for d in $(find . -name dist -maxdepth 3 -type d); do\n  echo \"Removing $d\"\n  rm -rf \"$d\"\ndone", "run_in_background": true])]
            $0.result = "I stopped before removing anything."; $0.text = "Remove the old build folders."
        }
        e.show([j], s); m.page = .job(j.id); m.focus = ""
    case "folder": e.show([cli], s); m.page = .job(cli.id); m.focus = ""
    case "running": e.show([running], s, activity: "Editing filters.ts"); m.page = .job(running.id); m.focus = ""
    case "done": e.show([finished[0]], s); m.page = .job(finished[0].id); m.focus = ""
    case "settings": e.show([], s); m.opensAtLogin = true; m.page = .settings; m.focus = "week"; m.byKeyboard = true
    case "typing":
        s.started = false; e.show(waiting, s); m.provider = .codex; m.permission = .auto; m.focus = "folder"; m.byKeyboard = true
        m.text = "Move the shipping settings into their own page.\n\nKeep the old address working, and add a test for a country without shipping. Then go through the help texts on that page and make them shorter."
    case "problem": s.started = false; e.show([], s, damaged: 1); m.folder = nil; m.problem = "Choose a project folder first."; m.text = "Fix the login page"
    case "long":
        let long = (1...12).map { job("Task number \($0) with a title that is far too long to fit into one line of the panel", $0 % 2 == 0 ? "a-project-with-a-rather-long-folder-name" : "storefront", .waiting, $0 % 3 == 0 ? .codex : .claude) }
        e.show([refused, cli, running] + long + finished, s, activity: "Running a command with a description that is much longer than what fits into the row of the panel"); m.focus = long[1].id; m.byKeyboard = true
    default: e.show([refused, cli, running] + waiting + finished, s, activity: "Editing filters.ts")
    }

    _ = NSApplication.shared
    Metrics.maxPage = state == "long" ? 560 : 2000
    let v = NSHostingView(rootView: PanelView(engine: e, model: m).padding(20).background(Color(white: 0.32)))
    v.sizingOptions = []
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Metrics.width + 40, height: 1400), styleMask: .borderless, backing: .buffered, defer: false)
    w.appearance = NSAppearance(named: .darkAqua); w.contentView = v
    var height: CGFloat = 0
    m.resized = { height = $0 }
    func settle() { for _ in 0..<8 { v.layoutSubtreeIfNeeded(); RunLoop.main.run(until: Date().addingTimeInterval(0.04)) } }
    settle()
    w.setContentSize(NSSize(width: Metrics.width + 40, height: height + 40)); settle()
    let scale: CGFloat = 2, size = v.bounds.size
    guard let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
    r.size = size
    v.cacheDisplay(in: v.bounds, to: r)
    try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
}
