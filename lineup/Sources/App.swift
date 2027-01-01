import AppKit
import Carbon.HIToolbox
import Combine
import ServiceManagement
import SwiftUI
import UserNotifications

/// Takes the keyboard without bringing Lineup to the front, so the app underneath stays active.
final class FloatingPanel: NSPanel {
    var onKey: (NSEvent) -> Bool = { _ in false }
    var onLeave: () -> Void = {}
    override var canBecomeKey: Bool { true }
    override func resignKey() { super.resignKey(); onLeave() }
    override func sendEvent(_ e: NSEvent) { if e.type == .keyDown, onKey(e) { return }; super.sendEvent(e) }
    /// There is no menu bar to handle these.
    override func performKeyEquivalent(with e: NSEvent) -> Bool {
        guard e.modifierFlags.intersection([.command, .control, .option]) == .command else { return super.performKeyEquivalent(with: e) }
        let known: [String: Selector] = ["v": #selector(NSText.paste(_:)), "c": #selector(NSText.copy(_:)), "x": #selector(NSText.cut(_:)), "a": #selector(NSText.selectAll(_:)), "z": Selector(("undo:")), "Z": Selector(("redo:"))]
        if let s = e.charactersIgnoringModifiers.flatMap({ known[$0] }), firstResponder?.tryToPerform(s, with: nil) == true { return true }
        return super.performKeyEquivalent(with: e)
    }
}
final class ClickThrough<C: View>: NSHostingView<C> { override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true } }

/// Notes from macOS, only when something needs the owner and when the list is finished.
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    var clicked: (String?) -> Void = { _ in }
    /// Never with a test list.
    private let center = Place.override == nil && Bundle.main.bundleIdentifier != nil ? UNUserNotificationCenter.current() : nil
    override init() { super.init(); center?.delegate = self }
    func ask() { center?.requestAuthorization(options: [.alert, .sound]) { _, _ in } }
    func tell(_ title: String, _ body: String, job: String? = nil) {
        let c = UNMutableNotificationContent()
        c.title = title; c.body = body; c.userInfo = job.map { ["job": $0] } ?? [:]
        center?.add(UNNotificationRequest(identifier: job ?? "finished", content: c, trigger: nil))
    }
    func forget(_ ids: [String]) { center?.removeDeliveredNotifications(withIdentifiers: ids) }
    func userNotificationCenter(_ c: UNUserNotificationCenter, didReceive r: UNNotificationResponse) async {
        let id = r.notification.request.content.userInfo["job"] as? String
        await MainActor.run { clicked(id) }
    }
    func userNotificationCenter(_ c: UNUserNotificationCenter, willPresent n: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .list] }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let engine = Engine(), model = PanelModel(), notes = Notifier()
    private var item: NSStatusItem!, panel: FloatingPanel!
    private var sinks: [AnyCancellable] = []
    private var choosing = false, height: CGFloat = 300, closedAt = Date.distantPast

    func applicationDidFinishLaunching(_ n: Notification) {
        guard engine.open() else {
            // A second copy only gets in the way.
            FileHandle.standardError.write(Data("Lineup is already open.\n".utf8)); exit(0)
        }
        if let b = Bundle.main.executablePath { try? Place.write(Data((b + "\n").utf8), to: engine.place.commandPath) }
        for (p, name) in [(Provider.claude, "CLAUDE"), (.codex, "CODEX")] {
            if Place.override != nil, let a = ProcessInfo.processInfo.environment["LINEUP_\(name)_ARGS"] { engine.extra[p] = a.split(separator: " ").map(String.init) }
        }

        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.target = self; item.button?.action = #selector(clicked); item.button?.sendAction(on: [.leftMouseDown, .rightMouseDown])

        panel = FloatingPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true; panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false; panel.appearance = NSAppearance(named: .darkAqua)
        let v = ClickThrough(rootView: PanelView(engine: engine, model: model)); v.sizingOptions = []
        panel.contentView = v
        panel.onKey = { [weak self] in self?.key($0) ?? false }
        panel.onLeave = { [weak self] in guard let self, !self.choosing else { return }; self.close() }

        setUpModel()
        notes.clicked = { [weak self] id in
            guard let self else { return }
            self.show(); if let id, self.engine.job(id) != nil { self.model.go(.job(id)) }
        }
        engine.needsOwner = { [weak self] j in if j.tonight { return }; self?.notes.tell("Needs you: \(j.title)", j.problem == .folder ? "It wants to work in \(shortPath(j.folder)). Allow the folder to start it." : j.note, job: j.id) }
        engine.listFinished = { [weak self] done, needs in
            self?.notes.tell("The list is finished", needs == 0 ? "\(plural(done, "task")) done" : "\(plural(done, "task")) done, \(needs) need\(needs == 1 ? "s" : "") you")
        }
        engine.objectWillChange.receive(on: DispatchQueue.main).sink { [weak self] in self?.drawIcon() }.store(in: &sinks)
        drawIcon()
        model.hasShortcut = Shortcut.on(key: kVK_ANSI_L, modifiers: controlKey | optionKey) { [weak self] in self?.toggle() }
    }

    private func setUpModel() {
        model.take(engine.settings)
        model.hasVSCode = Opener.code != nil
        model.opensAtLogin = SMAppService.mainApp.status == .enabled
        model.resized = { [weak self] h in guard let self, h > 0, h != self.height else { return }; self.height = h; self.place() }
        model.start = { [weak self] on in
            guard let self else { return }
            if on { self.notes.ask() }
            self.engine.setStarted(on)
        }
        model.openSession = { [weak self] j in self?.close(); Opener.open(j) }
        model.copyCommand = { j in NSPasteboard.general.clearContents(); NSPasteboard.general.setString(Opener.command(j), forType: .string) }
        model.showData = { [weak self] in guard let self else { return }; self.close(); NSWorkspace.shared.open(URL(fileURLWithPath: self.engine.place.damaged)) }
        model.quit = { NSApp.terminate(nil) }
        model.toggleLogin = { [weak self] in
            let s = SMAppService.mainApp
            do { if s.status == .enabled { try s.unregister() } else { try s.register() } } catch { NSSound.beep() }
            if s.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            self?.model.opensAtLogin = s.status == .enabled
        }
        model.folderMenu = { [weak self] in self?.folderMenu() }
        model.chooseFolder = { [weak self] in self?.chooseFolder($0) }
    }

    /// Opening Lineup again, from Topside or Finder, shows the list.
    func applicationShouldHandleReopen(_ app: NSApplication, hasVisibleWindows: Bool) -> Bool { show(); return false }

    // MARK: Folders

    private func folderMenu() {
        let menu = NSMenu(); menu.autoenablesItems = false
        for f in model.recent {
            let i = MenuItem((f as NSString).lastPathComponent, note: shortPath((f as NSString).deletingLastPathComponent)) { [weak self] in self?.model.folder = f; self?.model.problem = nil }
            i.state = f == model.folder ? .on : .off
            menu.addItem(i)
        }
        if !model.recent.isEmpty { menu.addItem(.separator()) }
        menu.addItem(MenuItem("Choose a folder…") { [weak self] in self?.chooseFolder { self?.model.folder = $0; self?.model.problem = nil } })
        if let v = MenuAnchor.view { menu.popUp(positioning: nil, at: NSPoint(x: 0, y: v.isFlipped ? v.bounds.maxY + 4 : -4), in: v) }
    }
    private func chooseFolder(_ done: @escaping (String) -> Void) {
        let o = NSOpenPanel()
        o.canChooseDirectories = true; o.canChooseFiles = false; o.allowsMultipleSelection = false; o.prompt = "Choose"; o.message = "Which project folder should the task work in?"
        choosing = true
        o.level = .init(panel.level.rawValue + 1)
        NSApp.activate(ignoringOtherApps: true)
        o.begin { [weak self] r in
            guard let self else { return }
            self.choosing = false
            self.panel.makeKeyAndOrderFront(nil)
            guard r == .OK, let u = o.url, let real = FolderRule.real(u.path) else { return }
            if let p = FolderRule.problem(real) { self.model.problem = p; self.model.go(.list) } else { done(real) }
        }
    }

    // MARK: The panel

    @objc private func clicked() {
        if NSApp.currentEvent?.type == .rightMouseDown {
            let m = NSMenu(), on = engine.isOn
            m.addItem(MenuItem("Open") { [weak self] in self?.show() })
            m.addItem(MenuItem(on ? "Pause" : "Start") { [weak self] in self?.model.start(!on) })
            m.addItem(.separator()); m.addItem(MenuItem("Quit Lineup") { NSApp.terminate(nil) })
            if let b = item.button { m.popUp(positioning: nil, at: NSPoint(x: 0, y: b.bounds.maxY + 6), in: b) }
        } else if Date().timeIntervalSince(closedAt) > 0.25 { toggle() }       // the click that closed it doesn't open it again
    }
    private func toggle() { panel.isVisible ? close() : show() }

    private func show() {
        if model.page != .settings { model.page = .list }
        model.focus = model.page == .list ? "text" : ""; model.byKeyboard = false; model.showAllDone = false
        if model.folder == nil || engine.settings.folder != nil && model.text.isEmpty { model.take(engine.settings) }
        notes.forget(engine.jobs.map(\.id) + ["finished"])
        place(); panel.makeKeyAndOrderFront(nil)
        DispatchQueue.global(qos: .userInitiated).async { let r = RecentFolders.find(); DispatchQueue.main.async { self.model.recent = r } }
    }
    private func close() {
        guard panel.isVisible else { return }
        closedAt = Date(); panel.orderOut(nil); model.drag = nil
        if model.page == .settings { model.page = .list }
    }

    /// Under the icon, or at the top right if the icon doesn't fit into the menu bar.
    private func place() {
        guard let screen = item.button?.window?.screen ?? NSScreen.main else { return }
        let v = screen.visibleFrame, b = item.button?.window?.frame ?? .zero
        Metrics.maxPage = max(260, v.height * 0.82 - 230)
        let middle = b.width > 0 && b.minX > screen.frame.minX ? b.midX : v.maxX
        let x = min(max(v.minX + 8, middle - Metrics.width / 2), v.maxX - Metrics.width - 8)
        panel.setFrame(NSRect(x: x, y: v.maxY - height - 6, width: Metrics.width, height: height), display: true)
        panel.invalidateShadow()
    }

    private func drawIcon() {
        guard let b = item.button else { return }
        let needs = engine.jobs.filter { $0.state == .needsYou }.count
        let i = NSImage(systemSymbolName: engine.running != nil ? "checklist.checked" : "checklist", accessibilityDescription: "Lineup") ?? NSImage(systemSymbolName: "checklist", accessibilityDescription: "Lineup")
        i?.isTemplate = true; b.image = i; b.imagePosition = .imageLeading
        b.attributedTitle = NSAttributedString(string: needs == 0 ? "" : " \(needs)", attributes: [.foregroundColor: NSColor.systemOrange, .font: NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .semibold)])
        b.toolTip = "Lineup: \(engine.status.text)"
    }

    // MARK: Keys

    private func key(_ e: NSEvent) -> Bool { handleKey(Int(e.keyCode), e.modifierFlags, engine, model, area: panel.firstResponder as? NSTextView, scroll: scroll, close: close) }

    private func scroll(_ by: CGFloat) {
        func find(_ v: NSView) -> NSScrollView? { (v as? NSScrollView).flatMap { $0.documentView is NSTextView ? nil : $0 } ?? v.subviews.lazy.compactMap(find).first }
        guard let s = panel.contentView.flatMap(find), let d = s.documentView else { return }
        let most = max(0, d.frame.height - s.contentView.bounds.height)
        s.contentView.scroll(to: NSPoint(x: 0, y: min(most, max(0, s.contentView.bounds.minY + by)))); s.reflectScrolledClipView(s.contentView)
    }
}

/// What a key does. True if it was used here and must not go on to the text field.
func handleKey(_ code: Int, _ flags: NSEvent.ModifierFlags, _ e: Engine, _ m: PanelModel, area: NSTextView?, scroll: (CGFloat) -> Void, close: () -> Void) -> Bool {
    let command = flags.contains(.command), list = stops(e, m), typing = m.page == .list && m.focus == "text"
    if area?.hasMarkedText() == true { return false }
    func focus(_ id: String) { m.byKeyboard = true; m.focus = id }
    switch code {
    case kVK_Escape:
        if m.page == .list { close() } else { m.go(.list) }
    case kVK_ANSI_Comma where command: m.go(.settings)
    case kVK_ANSI_W where command: close()
    case kVK_Tab:
        let i = list.firstIndex { $0.id == m.focus }, back = flags.contains(.shift)
        guard !list.isEmpty else { return true }
        focus(list[i.map { ($0 + (back ? list.count - 1 : 1)) % list.count } ?? (back ? list.count - 1 : 0)].id)
    case kVK_UpArrow, kVK_DownArrow:
        let down = code == kVK_DownArrow, rows = list.filter(\.isRow)
        guard m.page == .list else { scroll(down ? 60 : -60); return true }
        if typing {
            // Within a longer text the arrows move the cursor.
            guard down, !flags.contains(.shift), !command, let first = rows.first, area.map({ $0.selectedRange().location == ($0.string as NSString).length }) ?? true else { return false }
            focus(first.id); return true
        }
        guard let i = rows.firstIndex(where: { $0.id == m.focus }) else { if let r = down ? rows.first : nil { focus(r.id) } else { focus("text") }; return true }
        if command || flags.contains(.option) {
            let waiting = sorted(e.jobs.filter { $0.state == .waiting })
            if let at = waiting.firstIndex(where: { $0.id == m.focus }) { m.byKeyboard = true; e.move(m.focus, to: at + (down ? 1 : -1)) }
        } else if i == 0, !down { focus("text") } else { focus(rows[min(rows.count - 1, max(0, i + (down ? 1 : -1)))].id) }
    case kVK_LeftArrow, kVK_RightArrow:
        guard !typing, let s = list.first(where: { $0.id == m.focus }) else { return false }
        s.shift?(code == kVK_LeftArrow ? -1 : 1)
    case kVK_Return, kVK_ANSI_KeypadEnter, kVK_Space:
        guard !typing, let s = list.first(where: { $0.id == m.focus }) else { return false }
        s.press()
        if m.page != .list, m.focus.isEmpty { m.byKeyboard = true }
    case kVK_Delete, kVK_ForwardDelete:
        guard !typing, m.page == .list, let j = e.job(m.focus), j.state == .waiting || j.state == .done else { return typing ? false : true }
        let rows = list.filter(\.isRow), i = rows.firstIndex { $0.id == j.id } ?? 0
        e.remove(j.id); focus(i + 1 < rows.count ? rows[i + 1].id : i > 0 ? rows[i - 1].id : "text")
    default: return false
    }
    return true
}

/// A menu item that knows what it does.
final class MenuItem: NSMenuItem {
    private let go: () -> Void
    init(_ title: String, note: String? = nil, _ go: @escaping () -> Void) {
        self.go = go
        super.init(title: title, action: #selector(run), keyEquivalent: "")
        target = self
        if let note {
            let t = NSMutableAttributedString(string: title, attributes: [.font: NSFont.menuFont(ofSize: 0)])
            t.append(NSAttributedString(string: "   \(note)", attributes: [.font: NSFont.menuFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor]))
            attributedTitle = t
        }
    }
    required init(coder: NSCoder) { fatalError() }
    @objc private func run() { go() }
}

/// A key that works while another app is in front. This needs no special permission.
enum Shortcut {
    private static var action: () -> Void = {}, key: EventHotKeyRef?
    static func on(key code: Int, modifiers: Int, _ f: @escaping () -> Void) -> Bool {
        action = f
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        InstallEventHandler(GetApplicationEventTarget(), { _, _, _ in DispatchQueue.main.async { Shortcut.action() }; return noErr }, 1, &kind, nil, nil)
        return RegisterEventHotKey(UInt32(code), UInt32(modifiers), EventHotKeyID(signature: 0x4C4E_5550, id: 1), GetApplicationEventTarget(), 0, &key) == noErr
    }
}
