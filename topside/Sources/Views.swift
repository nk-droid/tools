import SwiftUI

extension SessionState {
    var color: Color {
        switch self {
        case .needsYou: return Color(red: 1.0, green: 0.68, blue: 0.30)
        case .working: return Color(red: 0.45, green: 0.72, blue: 1.0)
        case .finished: return Color(red: 0.42, green: 0.85, blue: 0.58)
        case .idle: return Color(white: 0.62)
        }
    }
    var icon: String {
        switch self {
        case .needsYou: return "bubble.left.and.exclamationmark.bubble.right.fill"
        case .working: return "circle.dotted"
        case .finished: return "checkmark"
        case .idle: return "moon.fill"
        }
    }
}

enum Ink {
    static let strong = Color.white
    static let normal = Color(white: 0.80)
    static let quiet = Color(white: 0.62)
    static let card = Color(white: 0.105)
    static let alert = Color(red: 0.17, green: 0.13, blue: 0.08)
    static let bar = Color(white: 0.62)
    static let low = Color(red: 1.0, green: 0.42, blue: 0.40)
    /// Fine, done or free. Orange and red want attention, blue can be clicked, and the rest is gray.
    static let good = SessionState.finished.color
    static func limit(_ left: Int) -> Color { left < 15 ? low : left < 35 ? SessionState.needsYou.color : good }
}

/// Sizes shared by the views and the window.
enum Metrics {
    static let wing: CGFloat = 46, wingGap: CGFloat = 5, earClosed: CGFloat = 6, earOpen: CGFloat = 12
    static let width: CGFloat = 708, side: CGFloat = 14, gap: CGFloat = 8
    static let header: CGFloat = 30, row: CGFloat = 50, extraLine: CGFloat = 15, oneLine: CGFloat = 33
    static let noticeWidth: CGFloat = 460, notice: CGFloat = 54
    static let helper: CGFloat = 21, offer: CGFloat = 48, review: CGFloat = 28
    static let iconGap: CGFloat = 10, text: CGFloat = 38     // where text starts, after the icon
    static var maxList: CGFloat = 540          // set from the screen height
    static let detailFont = NSFont.systemFont(ofSize: 12)

    /// Questions get a second line when they need one.
    static func twoLines(_ s: Session) -> Bool {
        s.state == .needsYou && (s.detail as NSString).size(withAttributes: [.font: detailFont]).width > 553
    }
    static func limitsHeight(_ l: [Provider: Limits]) -> CGFloat { l.isEmpty ? 0 : 38 + 24 * CGFloat(l.count + l.values.filter { $0.otherInUse != nil }.count) }
}

/// A prompt on the board: what a session wants to do or asks, and how tall that is.
enum AskPlan {
    static let title: CGFloat = 19, line: CGFloat = 14, option: CGFloat = 29, buttons: CGFloat = 38
    static let font = NSFont.systemFont(ofSize: 12.5, weight: .medium)
    static var step: [Int: Int] = [:]          // which question a prompt is at

    static func question(_ a: Ask) -> Ask.Question { a.questions[min(step[a.id] ?? 0, a.questions.count - 1)] }
    static func text(_ q: Ask.Question) -> CGFloat {
        let h = (q.text as NSString).boundingRect(with: CGSize(width: 626, height: 400), options: [.usesLineFragmentOrigin], attributes: [.font: font]).height
        return min(3, (h / 16).rounded()) * 16 + 8
    }
    static func height(_ a: Ask) -> CGFloat {
        if a.questions.isEmpty { return Metrics.oneLine + title + CGFloat(a.lines.count) * line + 12 + buttons }
        let q = question(a)
        return Metrics.oneLine + text(q) + CGFloat(q.options.count) * option + (q.several ? buttons : 8)
    }
}

/// How much room rows take. The board uses the first one that fits the screen.
enum Density: Int, CaseIterable {
    case full, steps, workingShort, counts   // steps: without what is left. counts: agents are only counted

    /// Only sessions that need you or are working get a second line.
    func oneLine(_ s: Session) -> Bool { s.state == .idle || s.state == .finished || s.state == .working && self.rawValue > Self.steps.rawValue }
    /// Lines for agents, commands and monitors. If there are more, the last line counts the rest.
    func showsLeft(_ p: Pending) -> Bool { self == .full && !p.left.isEmpty && !p.isStale() }
    func showsYou(_ p: Pending) -> Bool { self != .counts && !p.you.isEmpty && !p.isStale() }
    func helperLines(_ s: Session) -> Int { min(s.helpers.count, self == .counts ? 0 : self == .workingShort ? 2 : 5) }
}

/// Something the arrow keys can stop at.
struct Pick { let id: String; let go: () -> Void }

/// What the open board shows, and how tall that is. The window needs the
/// height before the views are drawn.
struct Board {
    let tab: Tab
    let panel: CGFloat?, room: CGFloat     // the height of the Summary or System page, and the most there is
    private let waiting: [Session]
    private(set) var density = Density.full
    let sessions: [Session]
    let limits: [Provider: Limits]
    let showIdle: Bool, offer: Bool         // offer: suggest answering prompts from here
    let reviews: [String: Review]
    let pendings: [String: Pending]
    let paper: String?                      // one line about Paperwork
    static let paperID = "paper"
    private let most: CGFloat               // room for the list

    init(_ store: SessionStore, _ model: BoardModel) {
        let f = model.filter
        sessions = store.sessions.filter { f == nil || $0.provider == f }
        tab = model.tab
        panel = tab == .today ? model.span == .week ? WeekPlan(store, model).height : model.span == .tonight ? NightPlan(store, model).height : TodayPlan(store, model).height : tab == .mac ? MacPlan(store, model).height : tab == .subscriptions ? SubscriptionsPlan(store, model).height : nil
        room = Metrics.maxList + Metrics.limitsHeight(store.limits)
        waiting = tab == .today && (model.span == .today || model.span == .yesterday) ? TodayPlan(store, model).waiting : []
        offer = tab == .sessions && model.offersAnswers && sessions.contains { $0.provider == .claude }
        paper = tab == .sessions ? Paper.line(store.papers) : nil
        most = Metrics.maxList - (offer ? Metrics.offer : 0) - (paper == nil ? 0 : Metrics.offer)
        limits = store.limits.filter { f == nil || $0.key == f }
        showIdle = model.showIdle; reviews = store.reviews; pendings = store.pendings
        density = Density.allCases.first { height($0) <= most } ?? .counts
    }

    /// An idle session with a review stays in sight.
    func group(_ g: SessionState) -> [Session] { sessions.filter { s in (s.state == .idle && s.away == nil && (reviews[s.id] != nil || pendings[s.id] != nil) ? .finished : s.state) == g } }
    /// What was put away comes first, because it can be put back.
    var idle: [Session] { let l = group(.idle); return l.filter { $0.away != nil } + l.filter { $0.away == nil } }
    var snoozed: Int { idle.filter { $0.away?.until != nil }.count }
    /// What the arrow keys go through, in the order it appears, and what Return does there.
    func picks(_ store: SessionStore, _ model: BoardModel) -> [Pick] {
        func open(_ l: [Session]) -> [Pick] { l.map { s in Pick(id: s.id) { model.openSession(s) } } }
        func toggle(_ id: String) -> Pick { Pick(id: "p:" + id) { model.toggle(id) } }
        switch tab {
        case .sessions:
            return (paper == nil ? [] : [Pick(id: Self.paperID) { model.openPaper() }]) + open(SessionState.allCases.filter { $0 != .idle }.flatMap(group)) + (idle.isEmpty ? [] : [Pick(id: "idle") { model.showIdle.toggle() }]) + (showIdle ? open(idle) : [])
        case .today:
            if model.span == .tonight { return NightPlan(store, model).picks(model) }
            return model.span == .week ? WeekPlan(store, model).groups.flatMap { $0.projects.map { toggle($0.id) } } : {
                let p = TodayPlan(store, model)
                return open(p.waiting) + p.push.rows.map { u in Pick(id: PushPlan.id(u)) { model.toggle(PushPlan.id(u)) } } + (p.push.folded > 0 ? [Pick(id: PushPlan.more) { model.toggle(PushPlan.more) }] : []) + p.projects.map { toggle($0.name) }
            }()
        case .subscriptions:
            let p = SubscriptionsPlan(store, model)
            if p.showsForm { return [Pick(id: "form") { model.type(.name) }] }
            return p.groups.flatMap(\.list).map { t in Pick(id: t.id) { model.toggle(t.id) } } + (p.cancelled.isEmpty ? [] : [Pick(id: SubscriptionsPlan.done) { model.toggle(SubscriptionsPlan.done) }])
        case .mac:
            let p = MacPlan(store, model)
            return p.kinds.map { k in Pick(id: k.id) { model.openLoad = model.openLoad == k ? nil : k } } + (p.folders.isEmpty ? [] : [Pick(id: "disk") { model.showFolders.toggle() }]) + (p.open ? p.folders.map { f in Pick(id: f.path) { model.showFolder(f.path) } } : [])
                + (p.hasCleanup ? [Pick(id: "cleanup") { model.showCleanup.toggle() }] : []) + (p.cleaning ? p.listed.map { l in Pick(id: l.id) { model.trash(l) } } + (p.listed.count < p.leftovers.count ? [Pick(id: MacPlan.more) { model.toggle(MacPlan.more) }] : []) : [])
                + (p.servers ?? []).map { s in Pick(id: s.id) { if let port = s.web.min() { model.openPort(port) } else { NSSound.beep() } } }
        }
    }

    var listHeight: CGFloat { sessions.isEmpty ? 64 : height(density) }
    var scrolls: Bool { listHeight > most }
    var listRoom: CGFloat { most }

    static func helpersHeight(_ s: Session, _ d: Density) -> CGFloat {
        let n = d.helperLines(s)
        return n == 0 ? 0 : CGFloat(n) * Metrics.helper + 7
    }
    /// The lines of a second opinion under a session.
    static func reviewHeight(_ r: Review?) -> CGFloat { r.map { Metrics.review + CGFloat($0.findings.count) * Metrics.helper + 6 } ?? 0 }
    /// What is left, under a session. `line` is all there is room for until it is opened.
    static func pendingHeight(_ p: Pending?, _ d: Density) -> CGFloat {
        guard let p else { return 0 }
        if p.opened { return Metrics.review + (p.problem == nil ? CGFloat(p.left.count + p.you.count) * Metrics.helper : 0) + 6 }
        let n = (d.showsLeft(p) ? 1 : 0) + (d.showsYou(p) ? 1 : 0)
        return n == 0 ? 0 : CGFloat(n) * Metrics.helper + 7
    }
    /// Without the lines for agents.
    static func rowHeight(_ s: Session, _ d: Density) -> CGFloat {
        s.ask.map(AskPlan.height) ?? (d.oneLine(s) ? Metrics.oneLine : Metrics.row + (Metrics.twoLines(s) ? Metrics.extraLine : 0))
    }

    private func height(_ d: Density) -> CGFloat {
        var h: CGFloat = 0
        h += (SessionState.allCases.filter { $0 != .idle }.flatMap(group) + (showIdle ? idle : [])).map { Self.reviewHeight(reviews[$0.id]) + Self.pendingHeight(pendings[$0.id], d) }.reduce(0, +)
        for state in [SessionState.needsYou, .working] where !group(state).isEmpty {
            h += Metrics.header + group(state).map { Self.rowHeight($0, d) + Self.helpersHeight($0, d) }.reduce(0, +)
        }
        let quiet = group(.finished).count + (idle.isEmpty ? 0 : 1) + (showIdle ? idle.count : 0)
        return h + (quiet == 0 ? 0 : Metrics.header + CGFloat(quiet) * Metrics.oneLine)
    }

    func size(notch: CGFloat) -> CGSize {
        CGSize(width: Metrics.width + Metrics.earOpen * 2,
               height: notch + 6 + (panel.map { min($0, room) } ?? Metrics.limitsHeight(limits) + (offer ? Metrics.offer : 0) + (paper == nil ? 0 : Metrics.offer) + min(listHeight, most)) + Metrics.side)
    }
    static func noticeSize(_ n: Notice, notch: CGSize) -> CGSize {
        if let a = n.ask { return CGSize(width: Metrics.width + Metrics.earOpen * 2, height: notch.height + AskPlan.height(a) + 10) }
        return CGSize(width: Metrics.noticeWidth + Metrics.earOpen * 2, height: notch.height + Metrics.notice)
    }
    /// wing: how wide each side is, 0 when there is nothing to show.
    static func closedSize(wing: CGFloat, notch: CGSize) -> CGSize {
        CGSize(width: notch.width + (wing > 0 ? (wing + Metrics.earClosed) * 2 : 0), height: notch.height)
    }
}

/// The notch, grown: it flares out where it meets the top of the screen and
/// is rounded at the bottom.
struct NotchShape: Shape {
    var ear: CGFloat, radius: CGFloat
    var animatableData: AnimatablePair<CGFloat, CGFloat> {
        get { .init(ear, radius) } set { ear = newValue.first; radius = newValue.second }
    }
    func path(in r: CGRect) -> Path {
        let l = r.minX + ear, t = r.maxX - ear
        return Path { p in
            p.move(to: CGPoint(x: r.minX, y: r.minY))
            p.addQuadCurve(to: CGPoint(x: l, y: r.minY + ear), control: CGPoint(x: l, y: r.minY))
            p.addLine(to: CGPoint(x: l, y: r.maxY - radius))
            p.addArc(tangent1End: CGPoint(x: l, y: r.maxY), tangent2End: CGPoint(x: l + radius, y: r.maxY), radius: radius)
            p.addLine(to: CGPoint(x: t - radius, y: r.maxY))
            p.addArc(tangent1End: CGPoint(x: t, y: r.maxY), tangent2End: CGPoint(x: t, y: r.maxY - radius), radius: radius)
            p.addLine(to: CGPoint(x: t, y: r.minY + ear))
            p.addQuadCurve(to: CGPoint(x: r.maxX, y: r.minY), control: CGPoint(x: t, y: r.minY))
            p.closeSubpath()
        }
    }
}


/// Both limits of every tool in one table.
struct LimitsCard: View {
    let limits: [Provider: Limits]
    private var names: CGFloat { limits[.antigravity] == nil ? 44 : 80 }

    var body: some View {
        let now = Date()
        card {
            HStack(spacing: 22) {
                Color.clear.frame(width: names, height: 1)
                ForEach(["5-hour limit", "Weekly limit"], id: \.self) { n in HStack { Text(n); Spacer(); Text("resets in") } }
            }
            .font(.system(size: 10.5)).foregroundStyle(Ink.quiet).frame(height: 18)
            ForEach(Provider.allCases, id: \.self) { p in
                if let l = limits[p] {
                    let old = now.timeIntervalSince(l.asOf) > 600 ? "From \(shortTime(now.timeIntervalSince(l.asOf))) ago" : ""
                    row(Text(p.rawValue).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.strong), l, old).help(old)
                    if let o = l.otherInUse {
                        row(Text("Claude, GPT").font(.system(size: 12)).foregroundStyle(Ink.quiet), o, old).help("Claude and GPT models in Antigravity have limits of their own" + (old.isEmpty ? "" : ".\n" + old))
                    }
                }
            }
        }
        .padding(.horizontal, 12).padding(.top, 9).padding(.bottom, 11)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card))
    }
    private func row(_ name: Text, _ l: Limits, _ old: String) -> some View {
        HStack(spacing: 22) {
            name.frame(width: names, alignment: .leading)
            LimitCell(name: "5-hour", limit: l.fiveHour); LimitCell(name: "Weekly", limit: l.weekly)
        }
        .frame(height: 24).opacity(old.isEmpty ? 1 : 0.6)
    }
}

struct LimitCell: View {
    let name: String, limit: Limit?

    var body: some View {
        let now = Date(), left = limit?.left(now) ?? 0
        HStack(spacing: 8) {
            if let limit {
                let out = limit.runsOut(now).map { longTime($0.timeIntervalSince(now)) }
                Bar(part: Double(left) / 100, color: Ink.limit(left))
                Text("\(left)%").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(left < 15 ? Ink.low : Ink.strong).frame(width: 40, alignment: .trailing)
                // At this pace it would be used up before the reset.
                Text(out.map { "out in \($0)" } ?? reset(limit, now)).font(.system(size: 11)).foregroundStyle(out == nil ? Ink.quiet : SessionState.needsYou.color)
                    .frame(width: 84, alignment: .trailing)
                    .help(out.map { "May run out in \($0). Resets in \(reset(limit, now))." } ?? "")
            } else { Text("no data").font(.system(size: 11)).foregroundStyle(Ink.quiet); Spacer() }
        }
        .monospacedDigit().lineLimit(1).accessibilityElement(children: .ignore)
        .accessibilityLabel(limit.map { "\(name) limit, \(left)% left, resets in \(reset($0, now))" } ?? "\(name) limit, no data")
    }

    private func reset(_ l: Limit, _ now: Date) -> String {
        guard let r = l.resets else { return "unused" }
        return r > now ? longTime(r.timeIntervalSince(now)) : "now"
    }
}


struct StateIcon: View {
    let session: Session
    var body: some View {
        let color = session.state.color, elapsed = Date().timeIntervalSince(session.since)
        Group {
            if session.state == .working {
                let line = StrokeStyle(lineWidth: 2.2, lineCap: .round)
                ZStack {
                    switch session.eta {
                    case .left(_, let to):
                        Circle().stroke(color.opacity(0.28), lineWidth: 2.2)
                        Circle().trim(from: 0, to: max(0.05, elapsed / (elapsed + to))).stroke(color, style: line).rotationEffect(.degrees(-90))
                    case .overdue: Circle().stroke(color, style: line)
                    case nil: Circle().stroke(color, style: StrokeStyle(lineWidth: 2.2, dash: [2.4, 2.4]))
                    }
                }
                .frame(width: 13, height: 13)
            } else if session.state != .idle {
                Image(systemName: session.state == .needsYou ? "exclamationmark.bubble.fill" : "checkmark").font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
            } else if session.away?.until != nil { Image(systemName: "alarm").font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet) } else { Color.clear }
        }
        .frame(width: 16, height: 16)
    }
}

/// Review on a session that stopped, Snooze and Remove on one that needs you, and Put back on one that was put away. Shown while the row is
/// pointed at or picked. With the arrow keys on the row, a letter says which key does it.
struct AwayButtons: View {
    let session: Session, picked: Bool
    var opened = false       // what is left is shown already
    @ObservedObject var model: BoardModel

    var body: some View {
        HStack(spacing: 5) {
            if session.away != nil {
                button("Put back", "P", "Show it under Needs you again") { model.bringBack(session) }
            } else if model.snoozing == session.id {
                ForEach(Array(Snooze.allCases.enumerated()), id: \.offset) { i, s in
                    button(s.rawValue, "\(i + 1)", "Comes back at \(s.end().formatted(date: .omitted, time: .shortened))") { model.putAway(session, s.end()) }
                }
                Button { model.snoozing = nil } label: { Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Ink.quiet).frame(width: 18, height: 21).contentShape(Rectangle()) }
                    .buttonStyle(.plain).accessibilityLabel("Don't snooze")
            } else {
                if model.tab == .sessions, session.canCheck, !opened { button("Pending", "E", "Reads the log and lists what is left, and what waits for you.\nUses a little of your \(session.provider.rawValue) limits") { model.openPending(session) } }
                if model.tab == .sessions, session.canReview { button("Review", "V", "\(session.provider.reviewer.rawValue) reads the uncommitted changes, or the last day's commits if there are none, and reports real problems.\nIt can use a good part of your \(session.provider.reviewer.rawValue) 5-hour limit") { model.review(session) } }
                if session.state == .needsYou { button("Snooze", "S", "Hide it for a while") { model.snoozing = session.id } }
                if session.state == .needsYou { button("Remove", "R", "Off this list until the session does something new" + (session.ask == nil ? "" : ".\nClaude keeps waiting in its window")) { model.putAway(session, nil) } }
            }
        }
        .fixedSize().frame(height: 15)         // taller than the line it is on, which must not move
    }

    private func button(_ name: String, _ key: String, _ help: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(name).foregroundStyle(Ink.normal)
                if picked { Text(key).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.quiet) }
            }
            .font(.system(size: 11.5, weight: .medium)).padding(.horizontal, 9).frame(height: 21)
            .background(Capsule().fill(Color.white.opacity(0.13))).contentShape(Capsule())
        }
        .buttonStyle(.plain).help(help).accessibilityLabel("\(name), \(session.project)")
    }
}

/// Two lines with four things: which session, how long, what it is doing or asking, and which tool.
struct SessionRow: View {
    let session: Session
    let density: Density
    let tagged: Bool        // several tools are on the list
    var picked = false      // with the arrow keys
    var review: Review?
    var pending: Pending?
    @ObservedObject var model: BoardModel
    let open: () -> Void
    @State private var hover = false

    private var single: Bool { density.oneLine(session) }
    private var lines: Int { density.helperLines(session) }

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Metrics.iconGap) {
                StateIcon(session: session)
                VStack(spacing: 2.5) {
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(session.project).font(.system(size: 13, weight: single && session.state != .working ? .medium : .semibold))
                            .foregroundStyle(single && session.state != .working ? Ink.normal : Ink.strong).layoutPriority(1)
                        Text(session.title).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                        Spacer(minLength: 8)
                        if hasButtons, hover || picked { AwayButtons(session: session, picked: picked, opened: pending?.opened == true, model: model) }
                        if lines == 0 && !session.helpers.isEmpty {
                            Label("\(session.helpers.count)", systemImage: "arrow.triangle.branch").font(.system(size: 11)).foregroundStyle(Ink.quiet)
                        }
                        if single { tool }
                        Text(time).font(.system(size: 12, weight: single ? .regular : .medium)).foregroundStyle(single ? Ink.quiet : Ink.strong)
                            .monospacedDigit().frame(minWidth: single ? 58 : 0, alignment: .trailing).fixedSize()
                    }
                    .lineLimit(1)
                    if !single {
                        HStack(alignment: .firstTextBaseline, spacing: 12) {
                            Text(session.detail).font(.system(size: 12)).foregroundStyle(session.state == .needsYou ? Ink.strong : Ink.normal)
                                .lineLimit(Metrics.twoLines(session) ? 2 : 1).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                            tool
                        }
                    }
                }
            }
            .frame(height: Board.rowHeight(session, density))
            if lines > 0 {
                HelperLines(helpers: session.helpers, lines: lines)
                    .frame(height: Board.helpersHeight(session, density), alignment: .top).padding(.leading, 16 + Metrics.iconGap)
            }
            if let pending, case let h = Board.pendingHeight(pending, density), h > 0 {
                PendingLines(pending: pending, session: session, density: density, picked: picked, model: model).frame(height: h, alignment: .top).padding(.leading, 16 + Metrics.iconGap)
            }
            if let review { ReviewLines(review: review, session: session, picked: picked, model: model).frame(height: Board.reviewHeight(review), alignment: .top).padding(.leading, 16 + Metrics.iconGap) }
        }
        .padding(.horizontal, 12).background(Color.white.opacity(picked ? 0.14 : hover ? 0.07 : 0))
        .contentShape(Rectangle()).onTapGesture(perform: open)
        .onHover { on in hover = on; if !on, !picked, model.snoozing == session.id { model.snoozing = nil } }
        .help("\(session.title)\n\(session.detail)\(session.state == .working ? "\nRunning \(age)" : "")")
        .accessibilityElement(children: .ignore).accessibilityAddTraits(.isButton)
        .accessibilityLabel("\(session.project), \(session.provider.rawValue), \(session.state.label), \(session.title), \(session.detail), \(time)" + (pending.map { ($0.left.isEmpty ? "" : ". Left: \(Pending.line($0.left))") + ($0.you.isEmpty ? "" : ". For you: \(Pending.line($0.you))") } ?? ""))
        .accessibilityAction(.default, open)
        .accessibilityActions {
            if session.away != nil { Button("Put back") { model.bringBack(session) } }
            if model.tab == .sessions, session.canCheck { Button("Show what is left") { model.openPending(session) } }
            if model.tab == .sessions, session.canReview { Button("Ask for a review") { model.review(session) } }
            if session.away == nil, canPutAway { ForEach(Snooze.allCases, id: \.self) { s in Button("Snooze, \(s.rawValue)") { model.putAway(session, s.end()) } }; Button("Remove") { model.putAway(session, nil) } }
        }
    }

    private var canPutAway: Bool { session.state == .needsYou || session.away != nil }
    private var hasButtons: Bool { canPutAway || model.tab == .sessions && (session.canReview || session.canCheck) }

    @ViewBuilder private var tool: some View {
        if tagged { Text(session.provider.rawValue).font(.system(size: 11)).foregroundStyle(Ink.quiet).fixedSize() }
    }
    private var age: String { shortTime(Date().timeIntervalSince(session.since)) }
    private var time: String {
        if let until = session.away?.until { return "back in \(longTime(max(60, until.timeIntervalSinceNow)))" }
        switch session.state {
        case .needsYou: return age
        case .finished, .idle: return "\(age) ago"
        case .working:
            switch session.eta {
            case .left(let a, let b): return rangeText(a, b)
            case .overdue: return "longer than usual"
            case nil: return "running \(age)"
            }
        }
    }
}

/// What a session still has to do and what waits for you. One line of each, or all of it after a click.
struct PendingLines: View {
    let pending: Pending, session: Session, density: Density, picked: Bool
    let model: BoardModel

    var body: some View {
        VStack(spacing: 0) {
            if pending.opened {
                HStack(spacing: 7) {
                    icon("checklist", pending.problem != nil ? Ink.quiet : pending.at == nil ? link : pending.isEmpty ? Ink.good : Ink.quiet)
                    Text(pending.title).font(.system(size: 12, weight: .medium)).foregroundStyle(pending.at == nil || pending.problem != nil ? Ink.normal : Ink.strong)
                    Text(about).foregroundStyle(Ink.quiet).monospacedDigit()
                    Spacer(minLength: 8)
                    if pending.started == nil { LineButton(name: "Check again", key: "E", help: "Reads the log once more", picked: picked) { model.openPending(session) } }
                    LineButton(name: "Close", key: "X", help: session.state == .working ? "Back to one line" : "Takes it off the board", picked: picked) { model.closePending(session) }.padding(.trailing, -5)
                }
                .frame(height: Metrics.review)
                if pending.problem == nil {
                    ForEach(Array(pending.left.enumerated()), id: \.offset) { i, t in line("\(i + 1)", Ink.quiet, t, Ink.normal) }
                    ForEach(Array(pending.you.enumerated()), id: \.offset) { _, t in line(nil, SessionState.needsYou.color, t, Ink.strong) }
                }
            } else {
                Hover(action: { model.openPending(session) }) {
                    VStack(spacing: 0) {
                        if density.showsLeft(pending) { short("checklist", "Left", Ink.quiet, pending.left, Ink.normal) }
                        if density.showsYou(pending) { short("person.fill", "For you", SessionState.needsYou.color, pending.you, Ink.strong) }
                    }
                }
            }
        }
        .font(.system(size: 11.5)).lineLimit(1).accessibilityElement(children: .contain)
        .help((pending.left.isEmpty ? "" : "What is left:\n" + pending.left.map { "  \($0)" }.joined(separator: "\n")) + (pending.you.isEmpty ? "" : "\n\nFor you:\n" + pending.you.map { "  \($0)" }.joined(separator: "\n")))
    }

    private var about: String {
        if let s = pending.started { return pending.at == nil ? shortTime(Date().timeIntervalSince(s)) : "checking again" }
        if pending.problem != nil { return "" }
        return pending.at.map { "checked \(shortTime(Date().timeIntervalSince($0))) ago" } ?? ""
    }
    private func icon(_ n: String, _ c: Color) -> some View { Image(systemName: n).font(.system(size: 10, weight: .semibold)).foregroundStyle(c).frame(width: 14) }
    private func short(_ i: String, _ name: String, _ c: Color, _ l: [String], _ text: Color) -> some View {
        HStack(spacing: 7) { icon(i, c); Text(name).foregroundStyle(c).fixedSize(); Text(Pending.line(l)).foregroundStyle(text); Spacer(minLength: 0) }.frame(height: Metrics.helper)
    }
    private func line(_ n: String?, _ c: Color, _ t: String, _ text: Color) -> some View {
        HStack(spacing: 7) {
            if let n { Text(n).foregroundStyle(c).monospacedDigit().frame(width: 14) } else { icon("person.fill", c); Text("For you").foregroundStyle(c).fixedSize() }
            Text(t).foregroundStyle(text); Spacer(minLength: 0)
        }.frame(height: Metrics.helper)
    }
}

/// A blue word at the end of a line under a session.
struct LineButton: View {
    let name: String, key: String, help: String, picked: Bool
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Text(name).foregroundStyle(link)
                if picked { Text(key).font(.system(size: 10, weight: .medium)).foregroundStyle(Ink.quiet) }
            }
            .font(.system(size: 11.5, weight: .medium)).padding(.horizontal, 5).frame(height: 21).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help(help).fixedSize()
    }
}

/// What the other tool said about a session's work.
struct ReviewLines: View {
    let review: Review, session: Session, picked: Bool
    let model: BoardModel

    var body: some View {
        let problems = review.findings, bad = !problems.isEmpty, ended = bad || review.state == .done([])
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Group {
                    if review.isRunning { Image(systemName: "eyeglasses").foregroundStyle(link) }
                    else if case .done = review.state { Image(systemName: bad ? "exclamationmark.triangle.fill" : "checkmark.seal.fill").foregroundStyle(bad ? SessionState.needsYou.color : Ink.good) }
                    else { Image(systemName: "eyeglasses").foregroundStyle(Ink.quiet) }
                }
                .font(.system(size: 10.5, weight: .semibold)).frame(width: 14)
                Text(review.title).font(.system(size: 12, weight: .medium)).foregroundStyle(ended ? Ink.strong : Ink.normal).layoutPriority(1)
                Text(about).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).monospacedDigit()
                Spacer(minLength: 8)
                if bad { LineButton(name: "Copy and open", key: "C", help: "Copies the problems and opens the session, so you can paste them there", picked: picked) { model.useReview(session) } }
                LineButton(name: review.isRunning ? "Stop" : "Close", key: "X", help: review.isRunning ? "Stops the review" : "Takes it off the board", picked: picked) { model.closeReview(session) }.padding(.trailing, -5)
            }
            .frame(height: Metrics.review)
            ForEach(Array(problems.enumerated()), id: \.offset) { _, f in
                Hover(action: { model.openFile(review, f) }) {
                    HStack(spacing: 10) {
                        Text(f.title).foregroundStyle(Ink.normal).layoutPriority(1)
                        Spacer(minLength: 8)
                        Text(f.place).foregroundStyle(link).truncationMode(.middle).frame(maxWidth: 190, alignment: .trailing)
                    }
                    .padding(.leading, 21).frame(height: Metrics.helper)
                }
                .help("\(f.title)\n\n\(f.detail)\n\n\(f.file)\(f.line.map { ", line \($0)" } ?? "")").accessibilityLabel("\(f.title), \(f.place). \(f.detail)")
            }
        }
        .font(.system(size: 11.5)).lineLimit(1).accessibilityElement(children: .contain)
    }

    private var about: String {
        if review.isRunning { return shortTime(Date().timeIntervalSince(review.started)) }
        if case .done = review.state { return "in \(review.more > 0 ? "the last " : "")\(review.files) \(review.uncommitted ? "uncommitted " : "")file\(review.files == 1 ? "" : "s") of \((review.folder as NSString).lastPathComponent)" }
        return ""
    }
}

/// A prompt that can be answered right here.
struct AskRow: View {
    let session: Session, ask: Ask
    let tagged: Bool, picked: Bool
    @ObservedObject var model: BoardModel
    var close: (() -> Void)?
    let open: () -> Void
    @State private var hover = false
    @State private var overTop = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 0) {
                HStack(spacing: Metrics.iconGap) {
                    StateIcon(session: session)
                    HStack(alignment: .firstTextBaseline, spacing: 7) {
                        Text(session.project).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong).layoutPriority(1)
                        Text(session.title).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                        Spacer(minLength: 8)
                        if close == nil, hover || picked { AwayButtons(session: session, picked: picked, model: model) }
                        if tagged { Text(session.provider.rawValue).font(.system(size: 11)).foregroundStyle(Ink.quiet).fixedSize() }
                        Text(shortTime(-ask.at.timeIntervalSinceNow)).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.strong).monospacedDigit().fixedSize()
                    }
                    .lineLimit(1)
                }
                .padding(.horizontal, 12).frame(height: Metrics.oneLine)
                .background(Color.white.opacity(overTop ? 0.07 : 0)).contentShape(Rectangle())
                .onTapGesture(perform: open).onHover { overTop = $0 }.help("Open this session")
                .accessibilityElement(children: .contain).accessibilityAction(named: "Open this session", open)
                if let close {
                    Button(action: close) { Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.quiet).frame(width: 26, height: 26).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Dismiss")
                }
            }
            if ask.questions.isEmpty { permission } else { question(AskPlan.question(ask)) }
        }
        .background(Color.white.opacity(picked ? 0.07 : 0)).accessibilityElement(children: .contain)
        .onHover { on in hover = on; if !on, !picked, model.snoozing == session.id { model.snoozing = nil } }
    }

    @ViewBuilder private var permission: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(ask.title).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.strong).layoutPriority(1)
            Text(ask.note).font(.system(size: 12)).foregroundStyle(Ink.quiet)
        }
        .lineLimit(1).padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: AskPlan.title, alignment: .top)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(ask.lines.enumerated()), id: \.offset) { _, l in Text(verbatim: l.isEmpty ? " " : l).frame(height: AskPlan.line) }
        }
        .font(.system(size: 11, design: .monospaced)).foregroundStyle(Ink.normal).lineLimit(1).fixedSize(horizontal: true, vertical: false)
        .padding(.horizontal, 9).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.35))).clipped()
        .padding(.leading, Metrics.text).padding(.trailing, 12)
        HStack(spacing: 8) {
            if ask.tooLong { button("Open to check", main: true, open) } else { button("Allow", key: "A", main: true) { model.allow(ask) } }
            button("Deny", key: "D") { model.deny(ask) }
            if ask.tooLong { Text("Too long to allow from here").font(.system(size: 11)).foregroundStyle(Ink.quiet) }
            Spacer(minLength: 0)
            more
        }
        .padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: AskPlan.buttons)
    }

    @ViewBuilder private var more: some View {
        if session.asksMore > 0 { Text("\(session.asksMore) more after this").font(.system(size: 11)).foregroundStyle(Ink.quiet) }
    }

    @ViewBuilder private func question(_ q: Ask.Question) -> some View {
        let step = min(model.answers[ask.id]?.count ?? 0, ask.questions.count - 1), marked = model.marked[ask.id] ?? []
        Text(q.text).font(Font(AskPlan.font as CTFont)).foregroundStyle(Ink.strong).lineLimit(3).fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: AskPlan.text(q), alignment: .top).help(q.text)
        ForEach(Array(q.options.enumerated()), id: \.offset) { i, o in
            Hover(action: { model.choose(ask, i) }) {
                HStack(spacing: 8) {
                    Group { if q.several { Image(systemName: marked.contains(i) ? "checkmark.square.fill" : "square") } else { Text("\(i + 1)") } }
                        .font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.quiet).frame(width: 16)
                    Text(o.label).font(.system(size: 12, weight: .medium)).foregroundStyle(link).layoutPriority(1)
                    Text(o.detail).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                    Spacer(minLength: 0)
                }
                .lineLimit(1).padding(.leading, Metrics.text - 6).padding(.trailing, 12).frame(height: AskPlan.option)
            }
            .help(o.detail.isEmpty ? o.label : "\(o.label)\n\(o.detail)").accessibilityLabel("\(o.label), \(o.detail)")
        }
        if q.several {
            HStack(spacing: 8) {
                button(step + 1 < ask.questions.count ? "Next" : "Send", main: true) { model.send(ask) }.disabled(marked.isEmpty).opacity(marked.isEmpty ? 0.5 : 1)
                Text("Choose one or more").font(.system(size: 11)).foregroundStyle(Ink.quiet)
                Spacer(minLength: 0)
            }
            .padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: AskPlan.buttons)
        } else { Color.clear.frame(height: 8) }
    }

    /// With the arrow keys on this row, the letter says which key does it.
    private func button(_ name: String, key: String? = nil, main: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Text(name).font(.system(size: 12, weight: .semibold))
                if picked, let key { Text(key).font(.system(size: 10.5, weight: .medium)).opacity(0.6) }
            }
            .foregroundStyle(main ? Color.black : Ink.strong).padding(.horizontal, 13).frame(height: 24)
            .background(Capsule().fill(Color.white.opacity(main ? 0.92 : 0.15))).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}

/// The agents, commands and monitors a session has running.
struct HelperLines: View {
    let helpers: [BackgroundTask], lines: Int
    var body: some View {
        let shown = helpers.count > lines ? lines - 1 : helpers.count
        VStack(spacing: 0) {
            ForEach(Array(helpers.prefix(shown).enumerated()), id: \.offset) { _, h in
                HStack(spacing: 7) {
                    Image(systemName: h.kind == .agent ? "sparkle" : h.kind == .command ? "terminal" : "eye")
                        .font(.system(size: 9.5, weight: .semibold)).foregroundStyle(Ink.quiet).frame(width: 14)
                    Text(h.name.isEmpty ? h.kind.rawValue.capitalized : h.name).foregroundStyle(Ink.normal).layoutPriority(1)
                    if !h.activity.isEmpty { Text(h.activity).foregroundStyle(Ink.quiet) }
                    Spacer(minLength: 8)
                    Text(shortTime(Date().timeIntervalSince(h.started))).foregroundStyle(Ink.quiet).monospacedDigit().fixedSize()
                }
                .frame(height: Metrics.helper)
            }
            if shown < helpers.count {
                HStack { Text("and \(helpers.count - shown) more").foregroundStyle(Ink.quiet).padding(.leading, 21); Spacer() }.frame(height: Metrics.helper)
            }
        }
        .font(.system(size: 11.5)).lineLimit(1)
    }
}

/// Rows on one card, with thin lines between them.
struct Rows: View {
    let sessions: [Session], density: Density, tagged: Bool, selected: String?
    var follows = false     // there are rows above
    var reviews: [String: Review] = [:]
    var pendings: [String: Pending] = [:]
    let model: BoardModel
    var body: some View {
        ForEach(Array(sessions.enumerated()), id: \.element.id) { i, s in
            Group {
                if let a = s.ask { AskRow(session: s, ask: a, tagged: tagged, picked: s.id == selected, model: model) { model.openSession(s) } }
                else { SessionRow(session: s, density: density, tagged: tagged, picked: s.id == selected, review: reviews[s.id], pending: pendings[s.id], model: model) { model.openSession(s) } }
            }
                .overlay(alignment: .top) { if i > 0 || follows { divider } }
        }
    }
}

struct SessionList: View {
    let board: Board
    let tagged: Bool
    let selected: String?
    let model: BoardModel

    var body: some View {
        VStack(spacing: 0) {
            if board.sessions.isEmpty {
                Text("No sessions are open").font(.system(size: 12.5)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity).frame(height: 64)
            }
            section("Needs you", .needsYou)
            section("Working", .working)
            let finished = board.group(.finished)
            if !finished.isEmpty || !board.idle.isEmpty {
                Header(text: "Earlier")
                card {
                    rows(finished)
                    if !board.idle.isEmpty {
                        Hover(picked: selected == "idle", action: { model.showIdle.toggle() }) {
                            HStack(spacing: Metrics.iconGap) {
                                chevron(board.showIdle)
                                Text(idleCount).font(.system(size: 12)).foregroundStyle(Ink.normal)
                                if !board.showIdle { Text(idleNames).font(.system(size: 11.5)).foregroundStyle(Ink.quiet) }
                                Spacer(minLength: 8)
                            }
                            .lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
                        }
                        .overlay(alignment: .top) { if !finished.isEmpty { divider } }.id("idle")
                        .accessibilityLabel("\(idleCount) sessions, \(board.showIdle ? "hide" : "show")")
                        if board.showIdle { rows(board.idle, follows: true) }
                    }
                }
            }
        }
    }

    private func rows(_ s: [Session], follows: Bool = false) -> Rows {
        Rows(sessions: s, density: board.density, tagged: tagged, selected: selected, follows: follows, reviews: board.reviews, pendings: board.pendings, model: model)
    }
    @ViewBuilder private func section(_ name: String, _ state: SessionState) -> some View {
        let group = board.group(state), alert = state == .needsYou
        if !group.isEmpty {
            Header(text: name, color: alert ? state.color : Ink.quiet)
            card(alert ? Ink.alert : Ink.card) { rows(group) }
        }
    }

    private var idleCount: String {
        let snoozed = board.snoozed, idle = board.idle.count - snoozed
        return [idle == 0 ? nil : "\(idle) idle", snoozed == 0 ? nil : "\(snoozed) snoozed"].compactMap { $0 }.joined(separator: ", ")
    }
    private var idleNames: String {
        var seen: [String] = []
        for s in board.idle where !seen.contains(s.project) { seen.append(s.project) }
        return seen.joined(separator: ", ")
    }
}

/// Something worth telling: sessions are done, or can go on after a limit.
struct Notice {
    enum Kind { case ask, done, usage, snooze, disk, charge, bill, review, paper, night }
    let kind: Kind
    let sessions: [Session]
    var disk: Disk?, ask: Ask?, charges: [Subscription] = [], bill: (title: String, text: String)?, review: Review?, papers: [Paper] = [], night: (title: String, text: String, good: Bool)?

    var state: SessionState { if let night { return night.good ? .finished : .needsYou }; if let review { return review.findings.isEmpty ? .finished : .needsYou }; return kind == .bill || kind == .paper || kind == .disk || kind == .ask || kind == .charge || kind == .snooze ? .needsYou : kind == .done && sessions.contains { $0.state == .needsYou } ? .needsYou : .finished }
    var icon: String { kind == .night ? "moon.fill" : kind == .paper ? papers.first?.icon ?? "doc.text.fill" : kind == .review ? "eyeglasses" : kind == .bill ? "cloud.fill" : kind == .disk ? "internaldrive.fill" : kind == .charge ? "creditcard.fill" : kind == .usage ? "arrow.clockwise" : kind == .snooze ? "alarm.fill" : state == .needsYou ? "exclamationmark.bubble.fill" : "checkmark" }
    var title: String {
        if let disk { return disk.level == 2 ? "The disk is nearly full" : "Disk space is getting low" }
        if let bill { return bill.title }
        if let night { return night.title }
        if kind == .paper { return Paper.note(papers).title }
        if let review { if case .failed = review.state { return "No review of \(review.project)" }; return "\(review.title) in \(review.project)" }
        if kind == .charge {
            guard charges.count == 1, let t = charges.first else { return "\(charges.count) subscriptions need a look" }
            if t.status == .active { return "\(t.name) renews \(t.countdown())" }
            let left = t.daysLeft() ?? 0
            return t.overdue() ? (t.trialEnds.map { days(from: Date(), to: $0) == 0 } ?? false ? "\(t.name) charges today" : "\(t.name) may have charged you")
                : left <= 0 ? "Last day to cancel \(t.name)" : left == 1 ? "1 day left to cancel \(t.name)" : "\(left) days left to cancel \(t.name)"
        }
        if kind == .usage {
            return Provider.allCases.filter { p in sessions.contains { $0.provider == p } }.map(\.rawValue).joined(separator: " and ") + " usage is back"
        }
        if kind == .snooze { return sessions.count == 1 ? "\(sessions[0].project) is back from snooze" : "\(sessions.count) sessions are back from snooze" }
        guard sessions.count == 1 else { return "\(sessions.count) sessions are done" }
        let s = sessions[0]
        return s.state != .needsYou ? "\(s.project) is done" : s.detail.hasSuffix("?") ? "\(s.project) has a question" : "\(s.project) stopped"
    }
    var text: String {
        if kind == .charge {
            if charges.count == 1, let t = charges.first, t.status == .active, let e = t.nextRenewal() { return t.price.map { "Charges \(money($0, t.currency)) on \(shortDay(e))" } ?? "On \(shortDay(e))" }
            return charges.count == 1 ? charges[0].outcome() : charges.map(\.name).joined(separator: ", ")
        }
        if let disk { return "\(gigabytes(disk.free)) free of \(gigabytes(disk.total))" }
        if let bill { return bill.text }
        if let night { return night.text }
        if kind == .paper { return Paper.note(papers).text }
        if let review { return review.findings.first?.title ?? (review.state == .done([]) ? "It read \(review.files) changed file\(review.files == 1 ? "" : "s")" : review.title) }
        guard sessions.count == 1 else {
            return (kind == .usage ? "\(sessions.count) sessions can continue: " : "") + sessions.map(\.project).joined(separator: ", ")
        }
        let s = sessions[0]
        return kind == .usage ? "\(s.project) can continue: \(s.title)" : s.detail.isEmpty ? s.title : s.detail
    }
}

/// Drops out of the notch to show a notice.
struct NoticeView: View {
    let notice: Notice
    let open: () -> Void, close: () -> Void
    var body: some View {
        let color = notice.state.color
        HStack(spacing: 11) {
            Button(action: open) {
                HStack(spacing: 11) {
                    Image(systemName: notice.icon).font(.system(size: 14, weight: .semibold)).foregroundStyle(color).frame(width: 18)
                    VStack(alignment: .leading, spacing: 2.5) {
                        Text(notice.title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                        Text(notice.text).font(.system(size: 12)).foregroundStyle(Ink.normal)
                    }
                    .lineLimit(1)
                    Spacer(minLength: 6)
                    Text(notice.kind == .paper || notice.sessions.count == 1 && notice.review == nil ? "Open" : "Show").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.strong)
                        .padding(.horizontal, 11).frame(height: 23).background(Capsule().fill(Color.white.opacity(0.14)))
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            Button(action: close) {
                Image(systemName: "xmark").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.quiet).frame(width: 20, height: 25).contentShape(Rectangle())
            }
            .buttonStyle(.plain).accessibilityLabel("Dismiss")
        }
        .padding(.leading, 14).padding(.trailing, 10)
        .frame(width: Metrics.noticeWidth, height: Metrics.notice - 4)
    }
}

struct Wing: View {
    private static let gap: CGFloat = 4, iconSize: CGFloat = 11, textSize: CGFloat = 12.5
    let icon: String, text: String, color: Color, label: String
    var width: CGFloat {
        let i = NSImage(systemSymbolName: icon, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: Self.iconSize, weight: .bold))?.size.width ?? 18
        return (i + Self.gap + (text as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: Self.textSize, weight: .bold)]).width).rounded(.up)
    }
    var body: some View {
        HStack(spacing: Self.gap) {
            Image(systemName: icon).font(.system(size: Self.iconSize, weight: .bold))
            Text(text).font(.system(size: Self.textSize, weight: .bold)).monospacedDigit()
        }
        .foregroundStyle(color).fixedSize()
        .accessibilityElement(children: .ignore).accessibilityLabel(label)
    }
}

final class BoardModel: ObservableObject {
    @Published var expanded = false
    @Published var notch = CGSize(width: 185, height: 33)
    @Published var opensAtLogin = false
    @Published var filter: Provider?                  // nil shows every tool
    @Published var kind: SubscriptionForm.Kind?       // nil shows every subscription
    @Published var category: Category?                // and nil every category
    @Published var showFolders = false
    @Published var tab = Tab.sessions { didSet { if tab != oldValue { askStop = nil; tabChanged() } } }
    enum Span: String, CaseIterable { case today = "Today", yesterday = "Yesterday", week = "Week", tonight = "Tonight" }
    @Published var span = Span.today { didSet { if span != oldValue { openedProjects = []; tabChanged() } } }
    @Published var openedProjects = Set<String>()     // on the Summary page, showing everything
    @Published var showCleanup = false
    @Published var openLoad: LoadKind? { didSet { if openLoad != oldValue { tabChanged() } } }      // the tile on the System page that shows its apps
    var openMonitor: () -> Void = {}
    @Published var answers: [Int: [String]] = [:] { didSet { AskPlan.step = answers.mapValues(\.count) } }     // to the questions of a prompt so far
    @Published var marked: [Int: Set<Int>] = [:]      // options chosen where several are allowed
    @Published var answersOn = true
    @Published var offerHidden = UserDefaults.standard.bool(forKey: "offerHidden") {
        didSet { UserDefaults.standard.set(offerHidden, forKey: "offerHidden") }
    }
    @Published var problem: String?
    var offersAnswers: Bool { !answersOn && !offerHidden }
    var allow: (Ask) -> Void = { _ in }
    var deny: (Ask) -> Void = { _ in }
    var choose: (Ask, Int) -> Void = { _, _ in }
    var send: (Ask) -> Void = { _ in }
    var setAnswers: (Bool) -> Void = { _ in }
    var trash: (Leftover) -> Void = { _ in }
    var mark: (Subscription, Subscription.Status?) -> Void = { _, _ in }      // nil goes back
    var openList: () -> Void = {}
    @Published var form: SubscriptionForm?            // what is being added or changed
    @Published var formTried = false                  // Save was pressed and something is wrong
    @Published var formProblem: String?
    @Published var typing: SubscriptionForm.Field?    // the field that has the keyboard
    var formStart = SubscriptionForm()                // the form before anything was typed
    var openForm: (Subscription?) -> Void = { _ in }  // nil adds a new one
    var closeForm: () -> Void = {}
    var saveForm: () -> Void = {}
    var type: (SubscriptionForm.Field) -> Void = { _ in }
    var remove: (String) -> Void = { _ in }
    var openPage: (URL) -> Void = { _ in }
    @Published var chosen = Set<String>()             // what should go on tonight
    func choose(_ o: NightOffer, _ i: Int?) {         // nil: all of the session
        let all = o.left.indices.map { NightPlan.id(o, $0) }
        if let i { if chosen.remove(all[i]) == nil { chosen.insert(all[i]) } } else if chosen.isSuperset(of: all) { chosen.subtract(all) } else { chosen.formUnion(all) }
    }
    var startNight: () -> Void = {}
    var openLineup: () -> Void = {}
    @Published var nightHour = UserDefaults.standard.object(forKey: "nightHour") as? Int ?? Tonight.usual {      // -1: never
        didSet { UserDefaults.standard.set(nightHour, forKey: "nightHour") }
    }
    var push: (Unpushed) -> Void = { _ in }
    var openLine: (String, Int?) -> Void = { _, _ in }      // a file, at a line
    var putBack: (Moved) -> Void = { _ in }
    func toggle(_ project: String) { if openedProjects.remove(project) == nil { openedProjects.insert(project) } }
    @Published var stopping: [String: Date] = [:]     // servers asked to stop
    @Published var askStop: String?                   // waits for the second click
    var tabChanged: () -> Void = {}
    var stop: (Server, Bool) -> Void = { _, _ in }
    var openPort: (Int) -> Void = { _ in }
    var testSpeed: () -> Void = {}
    var showFolder: (String) -> Void = { _ in }
    @Published var showIdle = false
    @Published var selected: String?       // session picked with the arrow keys
    @Published var notice: Notice?
    @Published var alerts = UserDefaults.standard.object(forKey: "alerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(alerts, forKey: "alerts") }
    }
    @Published var doneAlerts = UserDefaults.standard.object(forKey: "doneAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(doneAlerts, forKey: "doneAlerts") }
    }
    @Published var checksPending = UserDefaults.standard.object(forKey: "checksPending") as? Bool ?? true {
        didSet { UserDefaults.standard.set(checksPending, forKey: "checksPending") }
    }
    @Published var askAlerts = UserDefaults.standard.object(forKey: "askAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(askAlerts, forKey: "askAlerts") }
    }
    @Published var diskAlerts = UserDefaults.standard.object(forKey: "diskAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(diskAlerts, forKey: "diskAlerts") }
    }
    @Published var chargeAlerts = UserDefaults.standard.object(forKey: "chargeAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(chargeAlerts, forKey: "chargeAlerts") }
    }
    @Published var paperAlerts = UserDefaults.standard.object(forKey: "paperAlerts") as? Bool ?? true {
        didSet { UserDefaults.standard.set(paperAlerts, forKey: "paperAlerts") }
    }
    var openNotice: () -> Void = {}
    var closeNotice: () -> Void = {}
    var preview = false
    var toggleLogin: () -> Void = {}
    var openSession: (Session) -> Void = { _ in }
    @Published var snoozing: String?       // session that shows for how long
    var putAway: (Session, Date?) -> Void = { _, _ in }       // until then, or for good
    var bringBack: (Session) -> Void = { _ in }
    var openPending: (Session) -> Void = { _ in }
    var closePending: (Session) -> Void = { _ in }
    var review: (Session) -> Void = { _ in }                  // asks the other tool for a second opinion
    var closeReview: (Session) -> Void = { _ in }
    var useReview: (Session) -> Void = { _ in }               // copies it and opens the session
    var openFile: (Review, Finding) -> Void = { _, _ in }
    var readBill: () -> Void = {}
    var openPaper: () -> Void = {}
}

extension SessionStore {
    /// The ones with a session.
    var tools: Set<Provider> { Set(sessions.map(\.provider)) }
    /// The lowest limit, when little of it is left.
    var lowLimit: Int? {
        let now = Date()
        return limits.values.flatMap { [$0.fiveHour, $0.weekly, $0.other?.fiveHour, $0.other?.weekly] }.compactMap { $0?.left(now) }.min().flatMap { $0 < 15 ? $0 : nil }
    }
    /// Trials on their last day to cancel, or past it.
    var urgentTrials: Int { (subscriptions ?? []).filter { ChargeAlert.stage($0) ?? 0 >= 4 }.count }

    /// Left of the closed notch: what is working.
    var leftWing: Wing? {
        let n = count(.working)
        return n > 0 ? Wing(icon: "circle.dotted", text: "\(n)", color: SessionState.working.color, label: "\(n) working") : nil
    }
    /// Right of it: the one thing that matters most.
    var rightWing: Wing? {
        let needs = count(.needsYou), done = count(.finished), trials = urgentTrials
        func space(_ d: Disk) -> Wing { Wing(icon: "internaldrive.fill", text: "\(Int(d.free / 1e9)) GB", color: d.level == 2 ? Ink.low : SessionState.needsYou.color, label: "\(gigabytes(d.free)) of disk space left") }
        if trials > 0 { return Wing(icon: "creditcard.fill", text: "\(trials)", color: SessionState.needsYou.color, label: "\(trials) free trials to cancel today") }
        if let d = disk, d.level == 2 { return space(d) }
        if needs > 0 { return Wing(icon: "exclamationmark.bubble.fill", text: "\(needs)", color: SessionState.needsYou.color, label: "\(needs) need you") }
        if let low = lowLimit { return Wing(icon: "gauge.low", text: "\(low)%", color: Ink.low, label: "\(low)% of a limit left") }
        if done > 0 { return Wing(icon: "checkmark.circle.fill", text: "\(done)", color: SessionState.finished.color, label: "\(done) just finished") }
        if let d = disk, d.level == 1 { return space(d) }
        return nil
    }
    /// How wide each side is. Both are the same, so the notch stays in the middle, and wide enough for the longer one.
    var wing: CGFloat { [leftWing, rightWing].compactMap { $0?.width }.max().map { max(Metrics.wing, $0 + Metrics.wingGap * 2) } ?? 0 }
}

struct BoardView: View {
    @ObservedObject var store: SessionStore
    @ObservedObject var model: BoardModel

    var body: some View {
        let open = model.expanded, wing = store.wing, board = Board(store, model)
        let notice = open ? nil : model.notice
        let size = open ? board.size(notch: model.notch.height)
                        : notice != nil ? Board.noticeSize(notice!, notch: model.notch) : Board.closedSize(wing: wing, notch: model.notch)
        let ear = open || notice != nil ? Metrics.earOpen : wing > 0 ? Metrics.earClosed : 0
        let shape = NotchShape(ear: ear, radius: open ? 26 : notice != nil ? 20 : 10)

        ZStack(alignment: .top) {
            shape.fill(.black)
            VStack(spacing: 0) {
                HStack(spacing: 0) {
                    // An empty side keeps its room, or the other one would move under the notch.
                    ZStack { Color.clear; if open { title } else { store.leftWing } }.frame(maxWidth: .infinity)
                    Color.clear.frame(width: model.notch.width)
                    ZStack { Color.clear; if open { controls } else { store.rightWing } }.frame(maxWidth: .infinity)
                }
                .frame(height: model.notch.height)
                .padding(.horizontal, ear)
                if open { Group { if board.panel == nil { content(board) } else { panel(board) } }.transition(.opacity) }
                if let notice {
                    Group {
                        if let a = notice.ask, let s = notice.sessions.first {
                            AskRow(session: s, ask: a, tagged: both, picked: false, model: model, close: model.closeNotice, open: model.openNotice).padding(.horizontal, 8).frame(width: Metrics.width)
                        } else { NoticeView(notice: notice, open: model.openNotice, close: model.closeNotice) }
                    }
                    .transition(.opacity)
                }
            }
        }
        .frame(width: size.width, height: size.height, alignment: .top)
        .clipShape(shape)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .environment(\.colorScheme, .dark)
    }

    @ViewBuilder private func panel(_ board: Board) -> some View {
        let view = Group {
            if board.tab == .mac { MacView(plan: MacPlan(store, model), model: model) }
            else if board.tab == .subscriptions { SubscriptionsView(plan: SubscriptionsPlan(store, model), model: model) }
            else if model.span == .tonight { TonightView(plan: NightPlan(store, model), selected: model.selected, model: model) }
            else if model.span == .week { WeekView(plan: WeekPlan(store, model), model: model) }
            else { TodayView(plan: TodayPlan(store, model), tagged: both, selected: model.selected, model: model) }
        }
        Group { if board.panel! > board.room { scrolling(board.room) { view } } else { view } }
            .padding(.horizontal, Metrics.side).padding(.top, 6).frame(width: Metrics.width)
    }

    /// Follows the arrow keys. The fade says there is more below.
    private func scrolling<C: View>(_ height: CGFloat, @ViewBuilder _ content: @escaping () -> C) -> some View {
        ScrollViewReader { scroll in
            ScrollView(showsIndicators: false) { content().padding(.bottom, 26) }
                .onChange(of: model.selected) { _, id in if let id { scroll.scrollTo(id, anchor: .center) } }
        }
        .frame(height: height)
        .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 1 - 40 / height), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
    }

    /// What Paperwork is waiting for.
    private func paper(_ text: String) -> some View {
        Hover(picked: model.selected == Board.paperID, action: model.openPaper) {
            HStack(spacing: Metrics.iconGap) {
                Image(systemName: "doc.text.fill").font(.system(size: 12)).foregroundStyle(SessionState.needsYou.color).frame(width: 16)
                Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong).lineLimit(1)
                Spacer(minLength: 8)
                Text("Open Paperwork").font(.system(size: 12, weight: .semibold)).foregroundStyle(link)
            }
            .padding(.horizontal, 12).frame(height: 40)
        }
        .background(Ink.card).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous)).accessibilityLabel("\(text). Opens Paperwork")
    }

    /// Shown until it is turned on or put away.
    private var offer: some View {
        HStack(spacing: Metrics.iconGap) {
            Image(systemName: "hand.tap").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 16)
            Text(model.problem ?? "Answer Claude's prompts and questions right here").font(.system(size: 12)).foregroundStyle(model.problem == nil ? Ink.normal : SessionState.needsYou.color)
                .lineLimit(1).help(model.problem ?? "Adds one entry to Claude Code's settings. Works in sessions that are already open.")
            Spacer(minLength: 8)
            Button("Turn on") { model.setAnswers(true) }.foregroundStyle(link)
            Button { model.offerHidden = true } label: { Image(systemName: "xmark").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Ink.quiet).frame(width: 18, height: 22).contentShape(Rectangle()) }
                .accessibilityLabel("Not now")
        }
        .buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).padding(.horizontal, 12).frame(height: 40)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card))
    }

    private var both: Bool { store.tools.count > 1 }

    private func content(_ board: Board) -> some View {
        VStack(spacing: 0) {
            if !board.limits.isEmpty {
                Button { model.span = .week; model.tab = .today } label: { LimitsCard(limits: board.limits) }.buttonStyle(.plain).help("See which projects used the weekly limit")
                    .frame(height: Metrics.limitsHeight(board.limits))
            }
            if board.offer { offer.padding(.top, 8).frame(height: Metrics.offer) }
            if let p = board.paper { paper(p).padding(.top, 8).frame(height: Metrics.offer) }
            let list = SessionList(board: board, tagged: both && model.filter == nil, selected: model.selected, model: model)
            if board.scrolls { scrolling(board.listRoom) { list } } else { list }
        }
        .padding(.horizontal, Metrics.side).padding(.top, 6)
        .frame(width: Metrics.width)
    }

    /// Left of the notch: which page.
    private var title: some View {
        HStack(spacing: 0) {
            ForEach(Tab.allCases, id: \.self) { t in
                let on = model.tab == t
                Button { model.tab = t } label: {
                    Text(t.rawValue).font(.system(size: 11, weight: on ? .semibold : .medium)).foregroundStyle(on ? Ink.strong : Ink.quiet)
                        .fixedSize().padding(.horizontal, 3.5).frame(height: 22).background(Capsule().fill(Color.white.opacity(on ? 0.15 : 0))).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .lineLimit(1).padding(.leading, Metrics.side)
    }

    /// Right of the notch: options for that page, and settings.
    private var controls: some View {
        HStack(spacing: 4) {
            Spacer(minLength: 0)
            if model.tab == .sessions, both || model.filter != nil {
                Options(items: [("All", model.filter == nil, { model.filter = nil })] + Provider.allCases.filter { store.tools.contains($0) || model.filter == $0 }.map { p in (p.rawValue, model.filter == p, { model.filter = p }) })
            } else if model.tab == .today {
                Options(items: BoardModel.Span.allCases.map { s in (s.rawValue, model.span == s, { model.span = s }) })
            } else if model.tab == .subscriptions {
                let plan = SubscriptionsPlan(store, model)
                if !plan.showsForm, !store.listBroken {
                    if !plan.kinds.isEmpty { Options(items: [("All", plan.kind == nil, { model.kind = nil })] + plan.kinds.map { k in (k.rawValue, plan.kind == k, { model.kind = k }) }) }
                    Button { model.openForm(nil) } label: { Label("Add", systemImage: "plus").labelStyle(.titleAndIcon).font(.system(size: 12, weight: .semibold)).foregroundStyle(link).padding(.horizontal, 7).frame(height: 22).contentShape(Rectangle()) }
                        .buttonStyle(.plain).accessibilityLabel("Add a subscription")
                }
            }
            if model.preview { gear } else {
                Menu {
                    Button(model.opensAtLogin ? "Don't open at login" : "Open at login") { model.toggleLogin() }
                    Toggle("Answer Claude's prompts here", isOn: Binding(get: { model.answersOn }, set: { model.setAnswers($0) }))
                    Toggle("Check what is left by itself", isOn: $model.checksPending)
                    Picker("Ask what goes on at night", selection: $model.nightHour) {
                        Text("Never").tag(-1)
                        ForEach(Tonight.hours, id: \.self) { h in Text("At \(h == 0 ? "midnight" : Tonight.name(h))").tag(h) }
                    }
                    .pickerStyle(.menu)
                    if let p = model.problem { Text(p) }
                    Divider()
                    if model.answersOn { Toggle("Alert when Claude asks something", isOn: $model.askAlerts) }
                    Toggle("Alert when a session is done", isOn: $model.doneAlerts)
                    Toggle("Alert when usage is back", isOn: $model.alerts)
                    Toggle("Alert when the disk gets low", isOn: $model.diskAlerts)
                    Toggle("Alert before a trial or long plan charges", isOn: $model.chargeAlerts)
                    if FileManager.default.fileExists(atPath: Paper.path) { Toggle("Alert when Paperwork has something", isOn: $model.paperAlerts) }
                    Divider()
                    Text("\(Shortcut.label) opens and closes")
                    Text("Up, down: choose. Return: open")
                    Text("Left, right: change page. Tab: change the option")
                    Text("A: allow. D: deny. 1 to 9: answer")
                    Text("S: snooze. R: remove. P: put back")
                    Text("E: what is left. V: review by the other tool")
                    Text("N: add a subscription, C: category, on that page")
                    Divider()
                    Button("Quit Topside") { NSApp.terminate(nil) }
                } label: { gear }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                .accessibilityLabel("Topside settings")
            }
        }
        .padding(.trailing, Metrics.side + 2)
    }
    private var gear: some View { Image(systemName: "gearshape.fill").font(.system(size: 12)).foregroundStyle(Ink.quiet) }
}
