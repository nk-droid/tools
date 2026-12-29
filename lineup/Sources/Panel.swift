import SwiftUI

/// What the panel shows and where the keyboard is.
final class PanelModel: ObservableObject {
    enum Page: Equatable { case list, job(String), settings }
    @Published var page = Page.list { didSet { if page != oldValue { copied = false } } }
    @Published var focus = "text"            // the id of a stop, see `stops`
    @Published var byKeyboard = false        // show where the keyboard is
    @Published var text = "" { didSet { if text != oldValue { problem = nil } } }
    @Published var folder: String?
    @Published var provider = Provider.claude
    @Published var permission = Permission.careful
    @Published var problem: String?          // why it can't be added
    @Published var showAllDone = false
    @Published var recent: [String] = []
    @Published var drag: (id: String, by: CGFloat)?
    @Published var copied = false
    @Published var opensAtLogin = false
    @Published var hasVSCode = true
    @Published var hasShortcut = true

    // Set by the app.
    var chooseFolder: (@escaping (String) -> Void) -> Void = { _ in }
    var folderMenu: () -> Void = {}
    var openSession: (Job) -> Void = { _ in }
    var copyCommand: (Job) -> Void = { _ in }
    var start: (Bool) -> Void = { _ in }
    var toggleLogin: () -> Void = {}
    var showData: () -> Void = {}
    var quit: () -> Void = {}
    var resized: (CGFloat) -> Void = { _ in }

    func rings(_ id: String) -> Bool { byKeyboard && focus == id }
    func go(_ p: Page) { page = p; focus = p == .list ? "text" : "" }

    func add(_ e: Engine) {
        guard let folder else { problem = "Choose a project folder first."; return folderMenu() }
        problem = e.add(text, folder: folder, provider: provider, permission: permission)
        if problem == nil { text = "" }
    }
    func take(_ s: Settings) { folder = s.folder; provider = s.provider; permission = s.permission }
}

/// One thing the owner can do about a task.
struct Deed: Identifiable {
    let id: String, name: String
    var main = false
    var help = ""
    let go: () -> Void
}
func deeds(_ j: Job, _ e: Engine, _ m: PanelModel) -> [Deed] {
    var out: [Deed] = []
    let back = { m.go(.list) }
    let open = Deed(id: "open", name: "Open session", help: "Opens it in VS Code") { m.openSession(j) }
    let copy = Deed(id: "copy", name: m.copied ? "Copied" : "Copy command", help: "To go on with it in Terminal") { m.copyCommand(j); m.copied = true }
    let skip = Deed(id: "skip", name: "Skip", help: "Leaves it as it is, so later tasks for this folder can go on") { e.skip(j.id); back() }
    switch j.state {
    case .running: return j.stopping != nil ? [] : [Deed(id: "stop", name: "Stop") { e.stop() }]
    case .waiting: break
    case .needsYou:
        switch j.problem {
        case .folder?: return [Deed(id: "folder", name: "Allow this folder", main: true) { e.allowFolder(j.folder); back() }]
        case .refused?:
            let n = j.refused.filter { $0.cannotAllow == nil }.count, all = j.refused.count
            if n > 0 { out.append(Deed(id: "allow", name: n < all ? "Allow \(n) of \(all) and continue" : n == 1 ? "Allow this and continue" : "Allow these and continue", main: true, help: "Only what is shown above, word for word") { e.allow(j.id); back() }) }
        case .login?, .model?, .failed?: out.append(Deed(id: "again", name: "Try again", main: true) { e.carryOn(j.id); back() })
        default:
            out.append(Deed(id: "again", name: "Continue", main: true) { e.carryOn(j.id); back() })
        }
        if j.began { if m.hasVSCode { out.append(open) }; out.append(copy) }
        out.append(skip)
    case .done:
        if j.skipped { out.append(Deed(id: "again", name: "Continue", main: true) { e.carryOn(j.id); back() }) }
        if j.began { if m.hasVSCode { out.append(open) }; out.append(copy) }
    }
    return out
}

/// Something the keyboard can stop at.
struct Stop {
    let id: String
    var isRow = false
    var press: () -> Void = {}
    var shift: ((Int) -> Void)?       // left and right
}
func stops(_ e: Engine, _ m: PanelModel) -> [Stop] {
    func flip<T: CaseIterable & Equatable>(_ v: T) -> T { T.allCases.first { $0 != v } ?? v }
    switch m.page {
    case .list:
        let p = { m.provider = flip(m.provider) }, q = { m.permission = flip(m.permission) }
        var out = [Stop(id: "text"), Stop(id: "folder", press: { m.folderMenu() }), Stop(id: "provider", press: p, shift: { _ in p() }), Stop(id: "permission", press: q, shift: { _ in q() }),
                   Stop(id: "add") { m.add(e) }, Stop(id: "gear") { m.go(.settings) }, Stop(id: "switch") { m.start(!e.settings.started) }]
        let l = Lists(e.jobs, all: m.showAllDone)
        out += (l.needs + l.running + l.waiting + l.done).map { j in Stop(id: j.id, isRow: true) { m.go(.job(j.id)) } }
        if l.more > 0 { out.append(Stop(id: "more", isRow: true) { m.showAllDone = true }) }
        return out
    case .job(let id):
        guard let j = e.job(id) else { return [Stop(id: "back") { m.go(.list) }] }
        return deeds(j, e, m).map { d in Stop(id: d.id, press: d.go) } + (j.state == .running ? [] : [Stop(id: "remove") { e.remove(id); m.go(.list) }]) + [Stop(id: "back") { m.go(.list) }]
    case .settings:
        return SettingsPage.steps(e).map { s in Stop(id: s.id, shift: s.change) } + e.settings.allowed.map { f in Stop(id: f) { e.removeFolder(f) } }
            + [Stop(id: "addFolder") { m.chooseFolder { e.allowFolder($0) } }, Stop(id: "login") { m.toggleLogin() }, Stop(id: "quit") { m.quit() }, Stop(id: "back") { m.go(.list) }]
    }
}

/// The groups of the list. Only the newest finished tasks are shown at first.
struct Lists {
    static let few = 4
    let needs, running, waiting, done: [Job], more: Int
    init(_ jobs: [Job], all: Bool) {
        func of(_ s: Job.State) -> [Job] { jobs.filter { $0.state == s } }
        needs = of(.needsYou); running = of(.running); waiting = of(.waiting)
        let d = of(.done).sorted { ($0.finished ?? .distantPast) > ($1.finished ?? .distantPast) }
        done = all || d.count <= Self.few + 1 ? d : Array(d.prefix(Self.few)); more = d.count - done.count
    }
}

struct PanelView: View {
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel
    @State private var pageHeight: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            switch model.page {
            case .list:
                TopLine(engine: engine, model: model)
                AddBox(engine: engine, model: model)
                scroll { ListPage(engine: engine, model: model) }
            case .job(let id):
                if let j = engine.job(id) {
                    BackLine(title: "Task", model: model) { if j.state != .running { IconButton(icon: "trash", name: "Remove from the list", focused: model.rings("remove")) { engine.remove(id); model.go(.list) } } }
                    scroll { JobPage(job: j, activity: engine.activity, model: model) }
                    JobBar(job: j, engine: engine, model: model)
                } else { Color.clear.frame(height: 80).onAppear { model.go(.list) } }
            case .settings:
                BackLine(title: "Settings", model: model) { EmptyView() }
                scroll { SettingsPage(engine: engine, model: model) }
            }
        }
        .padding(.horizontal, Metrics.side).padding(.bottom, Metrics.side)
        .frame(width: Metrics.width).fixedSize(horizontal: false, vertical: true)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(.black))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Color.white.opacity(0.13)))
        .environment(\.colorScheme, .dark)
        .measured { model.resized($0) }
    }

    private func scroll<C: View>(@ViewBuilder _ content: () -> C) -> some View {
        let page = content(), long = pageHeight > Metrics.maxPage
        return ScrollViewReader { r in
            ScrollView { page.measured { pageHeight = $0 }.padding(.bottom, long ? 16 : 0) }
                .scrollIndicators(long ? .automatic : .never)
                .frame(height: min(pageHeight, Metrics.maxPage))
                .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .black.opacity(long ? 0 : 1)], startPoint: .top, endPoint: .bottom).frame(height: 24) } }      // it goes on below
                .onChange(of: model.focus) { if model.byKeyboard { r.scrollTo(model.focus) } }
        }
    }
}

/// What is going on, and the one switch.
struct TopLine: View {
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel
    var body: some View {
        let s = engine.status, on = engine.settings.started
        HStack(spacing: 8) {
            icon(s.kind).frame(width: 16)
            Text(engine.trouble ?? s.text).font(.system(size: 13, weight: .semibold)).foregroundStyle(engine.trouble != nil ? Ink.low : Ink.strong).lineLimit(2).minimumScaleFactor(0.9).help(s.text)
            Spacer(minLength: 8)
            IconButton(icon: "gearshape.fill", name: "Settings", focused: model.rings("gear")) { model.go(.settings) }
            Pill(text: on ? "Pause" : "Start", icon: on ? "pause.fill" : "play.fill", look: on ? .plain : .main, focused: model.rings("switch")) { model.start(!on) }
                .help(on ? "Starts nothing new. A running task is finished first." : "Works through the list")
        }
        .padding(.leading, 12).frame(height: 48)
    }
    @ViewBuilder private func icon(_ k: Status.Kind) -> some View {
        switch k {
        case .working: Ring()
        case .waiting: image("clock", Ink.normal)
        case .paused: image("pause.circle.fill", Ink.quiet)
        case .needsYou: image("exclamationmark.bubble.fill", Ink.needs)
        case .idle: image("checkmark", Ink.good)
        }
    }
    private func image(_ n: String, _ c: Color) -> some View { Image(systemName: n).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(c) }
}

struct Ring: View {
    var body: some View { Circle().stroke(Ink.link, style: StrokeStyle(lineWidth: 2.2, dash: [2.4, 2.4])).frame(width: 13, height: 13) }
}

struct BackLine<T: View>: View {
    let title: String
    @ObservedObject var model: PanelModel
    @ViewBuilder let trailing: () -> T
    var body: some View {
        HStack(spacing: 4) {
            Button { model.go(.list) } label: {
                HStack(spacing: 6) { Image(systemName: "chevron.left").font(.system(size: 11, weight: .bold)); Text(title).font(.system(size: 13, weight: .semibold)) }
                    .foregroundStyle(Ink.strong).padding(.horizontal, 8).frame(height: 26).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Back to the list").focusRing(model.rings("back"), radius: 7)
            Spacer()
            trailing()
        }
        .padding(.leading, 2).frame(height: 48)
    }
}

// MARK: Adding

struct AddBox: View {
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel
    @State private var height: CGFloat = TextArea.least

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            card {
                TextArea(text: $model.text, focused: model.focus == "text", height: $height, took: { model.focus = "text"; model.byKeyboard = false }, submit: { model.add(engine) })
                    .frame(height: height)
                    .overlay(alignment: .topLeading) { if model.text.isEmpty { Text("What should be done?").font(.system(size: 15)).foregroundStyle(Color(white: 0.5)).allowsHitTesting(false) } }
                    .padding(.horizontal, 14).padding(.top, 13).padding(.bottom, 12)
                HStack(spacing: 7) {
                    folder
                    Choice(items: Provider.allCases.map { ($0, $0.name) }, chosen: model.provider, focused: model.rings("provider")) { model.provider = $0 }
                    Choice(items: Permission.allCases.map { ($0, $0.name) }, chosen: model.permission, focused: model.rings("permission")) { model.permission = $0 }
                    Spacer(minLength: 0)
                    let empty = model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    Pill(text: "Add", icon: "return", look: empty ? .plain : .main, focused: model.rings("add")) { model.add(engine) }.opacity(empty ? 0.55 : 1)
                }
                .padding(.horizontal, 10).padding(.bottom, 10)
            }
            Text(model.problem ?? model.permission.meaning(model.provider)).font(.system(size: 11)).foregroundStyle(model.problem == nil ? Ink.quiet : Ink.needs)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12).padding(.top, 7).padding(.bottom, 2)
        }
    }

    private var folder: some View {
        Button { model.folderMenu() } label: {
            HStack(spacing: 5) {
                Image(systemName: "folder.fill").font(.system(size: 10)).foregroundStyle(model.folder == nil ? Ink.link : Ink.quiet)
                Text(model.folder.map { ($0 as NSString).lastPathComponent } ?? "Choose a folder").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(model.folder == nil ? Ink.link : Ink.strong)
                    .lineLimit(1).truncationMode(.middle)
                Image(systemName: "chevron.down").font(.system(size: 8, weight: .bold)).foregroundStyle(Ink.quiet)
            }
            .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(Color.white.opacity(0.10))).contentShape(Capsule())
        }
        .buttonStyle(.plain).frame(maxWidth: 170, alignment: .leading).fixedSize(horizontal: true, vertical: false).focusRing(model.rings("folder"), radius: 12)
        .background(MenuAnchor()).help(model.folder.map(shortPath) ?? "The project folder to work in").accessibilityLabel("Project folder, \(model.folder.map(shortPath) ?? "none chosen")")
    }
}

/// The view the folder menu opens under.
struct MenuAnchor: NSViewRepresentable {
    static weak var view: NSView?
    func makeNSView(context: Context) -> NSView { let v = NSView(); Self.view = v; return v }
    func updateNSView(_ v: NSView, context: Context) { Self.view = v }
}

/// The text field. Return adds the task, Shift + Return makes a new line. It grows with the text.
struct TextArea: NSViewRepresentable {
    static let least: CGFloat = 40, most: CGFloat = 180, width = Metrics.width - 2 * Metrics.side - 28
    @Binding var text: String
    let focused: Bool
    @Binding var height: CGFloat
    let took: () -> Void, submit: () -> Void

    final class Area: NSTextView {
        var took: () -> Void = {}, submit: () -> Void = {}, widened: () -> Void = {}
        /// It gets its real width only after it was filled, and the height depends on that.
        override func setFrameSize(_ s: NSSize) { let w = frame.width; super.setFrameSize(s); if frame.width != w { widened() } }
        override func keyDown(with e: NSEvent) {
            guard [36, 76].contains(e.keyCode), !hasMarkedText() else { return super.keyDown(with: e) }      // Return, unless it ends a word in Hindi, Japanese and so on
            if e.modifierFlags.contains(.shift) || e.modifierFlags.contains(.option) { insertNewlineIgnoringFieldEditor(nil) } else { submit() }
        }
        override func becomeFirstResponder() -> Bool { took(); return super.becomeFirstResponder() }
        override func paste(_ sender: Any?) { pasteAsPlainText(sender) }
    }
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: TextArea
        init(_ p: TextArea) { parent = p }
        func textDidChange(_ n: Notification) {
            guard let t = n.object as? NSTextView else { return }
            parent.text = t.string; parent.fit(t)
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        let t = Area(usingTextLayoutManager: false)
        t.delegate = context.coordinator
        t.isRichText = false; t.allowsUndo = true; t.drawsBackground = false; t.font = .systemFont(ofSize: 15); t.textColor = .white; t.insertionPointColor = .white
        t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false; t.isAutomaticTextReplacementEnabled = false
        t.textContainerInset = .zero; t.textContainer?.lineFragmentPadding = 0; t.textContainer?.widthTracksTextView = true
        t.isVerticallyResizable = true; t.autoresizingMask = [.width]; t.frame = NSRect(x: 0, y: 0, width: Self.width, height: Self.least); t.maxSize = NSSize(width: 1e6, height: 1e6)
        t.setAccessibilityLabel("What should be done?")
        let s = NSScrollView(); s.documentView = t; s.drawsBackground = false; s.hasVerticalScroller = true; s.autohidesScrollers = true; s.scrollerStyle = .overlay
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {
        context.coordinator.parent = self
        guard let t = s.documentView as? Area else { return }
        t.took = took; t.submit = submit; t.widened = { [weak t] in if let t { fit(t) } }
        if t.string != text { t.string = text; fit(t) }
        guard let w = s.window else { return }
        if focused, w.firstResponder !== t { DispatchQueue.main.async { if w.firstResponder !== t { w.makeFirstResponder(t) } } }
        if !focused, w.firstResponder === t { DispatchQueue.main.async { if w.firstResponder === t { w.makeFirstResponder(nil) } } }
    }
    private func fit(_ t: NSTextView) {
        guard t.frame.width > 0, let c = t.textContainer, let l = t.layoutManager else { return }
        l.ensureLayout(for: c)
        let h = min(Self.most, max(Self.least, l.usedRect(for: c).height.rounded(.up)))
        if h != height { DispatchQueue.main.async { height = h } }
    }
}
