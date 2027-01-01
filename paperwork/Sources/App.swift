import AppKit
import SwiftUI
import ServiceManagement
@preconcurrency import UserNotifications

struct Root: View {
    @ObservedObject var model: Model
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Paperwork").font(.system(size: 14, weight: .bold)).foregroundStyle(Ink.strong).padding(.horizontal, 10).padding(.top, 44).padding(.bottom, 12)
                ForEach([Tab.jobs, .invoices, .profile], id: \.self) { side($0) }
                Spacer()
                side(.settings)
            }.padding(10).frame(width: 180).background(Ink.side)
            Rectangle().fill(Ink.line).frame(width: 1)
            Group {
                switch model.tab {
                case .jobs: JobsPage(jobs: model.jobs) { model.tab = .settings; model.settings = $0 }
                case .invoices: InvoicePage(model: model)
                case .profile: ProfilePage(profile: model.profile) { model.tab = .settings }
                case .settings: SettingsPage(model: model)
                }
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Ink.back).ignoresSafeArea().preferredColorScheme(.dark).tint(Ink.link)
        .overlay(alignment: .bottom) { notes.padding(.bottom, 78) }
        .animation(.easeOut(duration: 0.18), value: model.note).animation(.easeOut(duration: 0.18), value: model.profile.note).animation(.easeOut(duration: 0.18), value: model.jobs.note)
    }
    private func side(_ t: Tab) -> some View {
        let n = t == .jobs || t == .invoices ? model.current().filter { $0.page == t.rawValue.lowercased() }.count : t == .profile ? model.profile.waiting : 0
        return Button { model.tab = t } label: {
            HStack(spacing: 9) {
                Image(systemName: t.icon).font(.system(size: 13)).frame(width: 18)
                Text(t.rawValue).font(.system(size: 13, weight: model.tab == t ? .semibold : .regular))
                Spacer()
                if n > 0 { Text("\(n)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.needs).padding(.horizontal, 7).frame(height: 18).background(Capsule().fill(Ink.needs.opacity(0.15))) }
            }.foregroundStyle(model.tab == t ? Ink.strong : Ink.normal).padding(.horizontal, 10).frame(height: 32).background(RoundedRectangle(cornerRadius: 8).fill(Color.white.opacity(model.tab == t ? 0.1 : 0))).contentShape(Rectangle())
        }.buttonStyle(.plain)
    }
    @ViewBuilder private var notes: some View {
        if let n = model.note { bubble(n) { model.undo() } }
        else if let n = model.profile.note { bubble(n) { model.profile.undo() } }
        else if let n = model.jobs.note { bubble(n) { model.jobs.undo() } }
    }
    private func bubble(_ n: Note, undo: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Image(systemName: n.isProblem ? "exclamationmark.triangle.fill" : "checkmark.circle.fill").foregroundStyle(n.isProblem ? Ink.needs : Ink.good)
            Text(n.text).foregroundStyle(Ink.strong).lineLimit(2)
            if n.canUndo { LinkText(text: "Undo", action: undo) }
        }.font(.system(size: 13)).padding(.horizontal, 16).padding(.vertical, 10).background(Capsule().fill(Color(white: 0.2)).shadow(color: .black.opacity(0.5), radius: 10, y: 3)).transition(.opacity.combined(with: .move(edge: .bottom)))
    }
}

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let model = Model()
    private var window: NSWindow?, item: NSStatusItem?, timer: Timer?, watching: Any?
    private var told: [String: String] { get { UserDefaults.standard.dictionary(forKey: "told") as? [String: String] ?? [:] } set { UserDefaults.standard.set(newValue, forKey: "told") } }

    func applicationDidFinishLaunching(_ n: Notification) {
        model.load(); menus(); status()
        model.opensAtLogin = SMAppService.mainApp.status == .enabled
        model.toggleLogin = { [weak self] in self?.login() }
        watching = model.objectWillChange.sink { [weak self] _ in DispatchQueue.main.async { self?.refresh() } }
        // Started by the Mac itself, it stays in the menu bar.
        let quiet = CommandLine.arguments.contains("--quiet") || (NSAppleEventManager.shared().currentAppleEvent?.paramDescriptor(forKeyword: keyAEPropData)?.enumCodeValue == keyAELaunchedAsLogInItem)
        if !quiet { open() }
        if model.jobs.helperOn { Helper.copy(Bundle.main.resourceURL!.appendingPathComponent("extension")) }
        DistributedNotificationCenter.default().addObserver(forName: Helper.changed, object: nil, queue: .main) { [weak self] _ in MainActor.assumeIsolated { self?.model.jobs.takeEvents() } }
        model.isSeen = { [weak self] in self?.sees(.invoices) == true }; model.jobs.isSeen = { [weak self] in self?.sees(.jobs) == true }; model.profile.isSeen = { [weak self] in self?.sees(.profile) == true }
        model.readWork { [weak self] in self?.look() }
        timer = .scheduledTimer(withTimeInterval: 60, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.look() } }; timer?.tolerance = 10
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in DispatchQueue.main.asyncAfter(deadline: .now() + 20) { self?.look() } }
    }
    /// The page is in front, and someone is there.
    private func sees(_ t: Tab) -> Bool { window?.isKeyWindow == true && model.tab == t && CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) < 120 }
    /// Every minute. It only searches when it is time to, the rest is over at once.
    private func look() { model.jobs.look(); model.look(); refresh(); remind() }

    // MARK: Window

    func open(_ page: String? = nil) {
        if window == nil, page == nil, model.jobs.rules.on { model.tab = .jobs }
        if let page, let t = Tab.allCases.first(where: { $0.rawValue.lowercased() == page }) { model.tab = t }
        NSApp.setActivationPolicy(.regular)
        if window == nil {
            let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1240, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
            w.title = "Paperwork"; w.titleVisibility = .hidden; w.titlebarAppearsTransparent = true; w.isReleasedWhenClosed = false
            w.appearance = NSAppearance(named: .darkAqua); w.backgroundColor = NSColor(white: 0.075, alpha: 1); w.minSize = NSSize(width: 1130, height: 620); w.delegate = self
            w.contentView = NSHostingView(rootView: Root(model: model)); w.center(); w.setFrameAutosaveName("main"); window = w
        }
        window?.makeKeyAndOrderFront(nil); NSApp.activate()
    }
    func windowWillClose(_ n: Notification) { NSApp.setActivationPolicy(.accessory) }
    func windowDidBecomeKey(_ n: Notification) { model.readWork(); model.jobs.takeEvents(); if model.tab == .jobs { model.jobs.looked() } else if model.tab == .invoices { model.looked() } else if model.tab == .profile { model.profile.looked() } }
    func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows: Bool) -> Bool { open(); return true }
    func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
    /// paperwork://invoices, from Topside.
    func application(_ a: NSApplication, open urls: [URL]) { let p = urls.first?.host(); if p == "jobs" { model.jobs.showNews() } else if p == "invoices" { model.showNews() }; open(p) }

    // MARK: Menu bar

    private func status() {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let m = NSMenu(); m.delegate = self; item?.menu = m; refresh()
    }
    private var written: [Model.Need]?, shown: [Model.Need]?
    private func refresh() {
        let l = model.current(), n = l.count, new = shown != nil && shown != l
        shown = l; if new { model.objectWillChange.send() }     // time passed, and the window has numbers too
        item?.button?.image = NSImage(systemSymbolName: "doc.text", accessibilityDescription: "Paperwork"); item?.button?.imagePosition = .imageLeading
        item?.button?.title = n > 0 ? " \(n)" : ""
        if written != model.needs { written = model.needs; Files.write("needs.json", model.needs) }
    }
    func menuNeedsUpdate(_ m: NSMenu) {
        m.removeAllItems()
        for n in model.current() { m.addItem(entry(n.text, #selector(openNeed), "", n.page)) }
        if model.current().isEmpty { let i = NSMenuItem(title: model.needs.filter { $0.page == "invoices" && !$0.text.hasSuffix("paid yet") && !$0.text.hasSuffix("paid") }.min { $0.from < $1.from }.map { "\($0.text), \($0.from.short())" } ?? "Nothing needs you", action: nil, keyEquivalent: ""); i.isEnabled = false; m.addItem(i) }
        m.addItem(.separator()); m.addItem(entry("Open Paperwork", #selector(openMain), "")); m.addItem(entry("Quit", #selector(NSApplication.terminate), "q", target: NSApp))
    }
    private func entry(_ t: String, _ a: Selector, _ k: String, _ page: String? = nil, target: AnyObject? = nil) -> NSMenuItem { let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.target = target ?? self; i.representedObject = page; return i }
    @objc private func openNeed(_ s: NSMenuItem) { open(s.representedObject as? String) }
    @objc private func openMain() { open() }

    private func menus() {
        let main = NSMenu()
        func add(_ name: String, _ l: [NSMenuItem]) { let i = NSMenuItem(), m = NSMenu(title: name); l.forEach(m.addItem); i.submenu = m; main.addItem(i) }
        func std(_ t: String, _ a: String, _ k: String, _ mods: NSEvent.ModifierFlags = .command) -> NSMenuItem { let i = NSMenuItem(title: t, action: Selector(a), keyEquivalent: k); i.keyEquivalentModifierMask = mods; return i }
        add("Paperwork", [std("About Paperwork", "orderFrontStandardAboutPanel:", ""), .separator(), entry("Settings…", #selector(settings), ","), .separator(), std("Hide Paperwork", "hide:", "h"), std("Quit Paperwork", "terminate:", "q")])
        add("File", [entry("New Invoice", #selector(newInvoice), "n"), entry("Add Row", #selector(newRow), "\r"), entry("Sync Work", #selector(sync), "r"), entry("Save PDF", #selector(savePDF), "s"), .separator(), std("Close Window", "performClose:", "w")])
        add("Edit", [std("Undo", "undo:", "z"), std("Redo", "redo:", "z", [.command, .shift]), .separator(), std("Cut", "cut:", "x"), std("Copy", "copy:", "c"), std("Paste", "paste:", "v"), std("Select All", "selectAll:", "a")])
        add("View", [entry("Jobs", #selector(goJobs), "1"), entry("Invoices", #selector(goInvoices), "2"), entry("Profile", #selector(goProfile), "3")])
        NSApp.mainMenu = main
    }
    @objc private func settings() { open("settings") }
    @objc private func goJobs() { open("jobs") }
    @objc private func goInvoices() { open("invoices") }
    @objc private func goProfile() { open("profile") }
    @objc private func newInvoice() { open("invoices"); model.create() }
    @objc private func sync() { open("invoices"); model.sync() }
    @objc private func newRow() { if model.tab == .invoices { model.addRow() } }
    @objc private func savePDF() {
        if model.tab == .invoices { window?.makeFirstResponder(nil); model.savePDF() }
        else if model.tab == .jobs, model.jobs.part == "letter", let id = model.jobs.pick { model.jobs.saveLetter(id) }
    }

    private func login() {
        let s = SMAppService.mainApp
        do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { model.tell("macOS didn't allow that", problem: true) }
        if s.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
        model.opensAtLogin = s.status == .enabled
    }

    // MARK: Reminders

    /// Once for each thing, and not at night, unless you chose the time.
    private func remind() {
        let hour = Calendar.current.component(.hour, from: Date())
        let new = model.current().filter { n in told[n.key] == nil && (n.at != nil || n.time != nil || (9..<22).contains(hour)) }
        guard !new.isEmpty, window?.isKeyWindow != true, Bundle.main.bundleIdentifier != nil else { return }
        let old = Day.today.adding(-60).text; told = told.filter { $0.value > old }.merging(new.map { ($0.key, Day.today.text) }) { $1 }
        // Topside shows it at the notch.
        guard NSRunningApplication.runningApplications(withBundleIdentifier: "local.topside").isEmpty else { return }
        let c = UNUserNotificationCenter.current()
        c.requestAuthorization(options: [.alert, .sound]) { ok, _ in
            guard ok else { return }
            let x = UNMutableNotificationContent(); x.title = new.count == 1 ? new[0].title ?? new[0].text : "Paperwork needs you"; x.body = new.count == 1 ? new[0].detail ?? (new[0].title == nil ? "Open Paperwork to finish it" : new[0].text) : new.map(\.text).joined(separator: "\n")
            c.add(UNNotificationRequest(identifier: UUID().uuidString, content: x, trigger: nil))
        }
    }
}
