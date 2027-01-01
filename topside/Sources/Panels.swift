import SwiftUI

// Building blocks shared by the pages. Every row starts with a 16 pt icon, so text lines up everywhere.

let link = SessionState.working.color      // blue text can be clicked

struct Header: View {
    let text: String
    var color = Ink.quiet
    var body: some View {
        Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            .frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 12).frame(height: Metrics.header)
    }
}

func card<C: View>(_ fill: Color = Ink.card, @ViewBuilder _ content: () -> C) -> some View {
    VStack(spacing: 0, content: content).background(fill).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
}

struct Bar: View {
    let part: Double, color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                if part > 0 { Capsule().fill(color).frame(width: max(4, g.size.width * min(1, part))) }
            }
        }
        .frame(height: 4)
    }
}

/// Two or three words to choose from, beside the notch.
struct Options: View {
    let items: [(String, Bool, () -> Void)]
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { _, i in
                Button(action: i.2) {
                    Text(i.0).font(.system(size: 11.5, weight: i.1 ? .semibold : .regular)).foregroundStyle(i.1 ? Ink.strong : Ink.quiet).lineLimit(1).minimumScaleFactor(0.8)
                        .padding(.horizontal, items.map(\.0.count).reduce(0, +) > 14 ? 5 : 7).frame(height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityAddTraits(i.1 ? .isSelected : [])
            }
        }
    }
}

/// A row that lights up under the pointer.
struct Hover<C: View>: View {
    var picked = false      // with the arrow keys
    let action: () -> Void
    @ViewBuilder let content: () -> C
    @State private var on = false
    var body: some View {
        Button(action: action) { content().background(Color.white.opacity(picked ? 0.14 : on ? 0.07 : 0)).contentShape(Rectangle()) }
            .buttonStyle(.plain).onHover { on = $0 }
    }
}

func chevron(_ open: Bool) -> some View {
    Image(systemName: "chevron.right").font(.system(size: 9.5, weight: .bold)).foregroundStyle(Ink.quiet)
        .rotationEffect(.degrees(open ? 90 : 0)).frame(width: 16)
}

// MARK: Summary

/// What the Summary page shows and how tall it is.
struct TodayPlan {
    static let tiles: CGFloat = 52, line: CGFloat = 23, second: CGFloat = 14
    let loaded: Bool, yesterday: Bool
    let projects: [ProjectDay], waiting: [Session], opened: Set<String>
    let push: PushPlan              // empty for yesterday

    init(_ store: SessionStore, _ model: BoardModel) {
        let today = dayStart(Date())
        loaded = store.work != nil; yesterday = model.span == .yesterday; opened = model.openedProjects
        projects = projectDays(store.work ?? [], from: yesterday ? dayStart(today.addingTimeInterval(-6 * 3600)) : today, to: yesterday ? today : .distantFuture)
        waiting = yesterday ? [] : waitingOnYou(store.work ?? [], open: store.sessions, away: store.away)
        push = PushPlan(yesterday ? [] : store.unpushed ?? [], pushed: yesterday ? [] : store.pushed, states: store.pushStates, failed: store.pushFailed, opened: opened)
    }
    var isEmpty: Bool { projects.isEmpty && waiting.isEmpty && push.isEmpty }

    static func twoLines(_ f: Finish) -> Bool { (f.text as NSString).size(withAttributes: [.font: Metrics.detailFont]).width > 543 }
    static func height(_ f: Finish) -> CGFloat { line + (twoLines(f) ? second : 0) }
    func height(_ p: ProjectDay) -> CGFloat { Metrics.row + (opened.contains(p.name) ? p.done.map(Self.height).reduce(0, +) + 8 : 0) }
    var height: CGFloat {
        guard loaded, !isEmpty else { return 64 }
        return Self.tiles + push.height + (waiting.isEmpty ? 0 : Metrics.header + waiting.map { Board.rowHeight($0, .full) }.reduce(0, +))
            + (projects.isEmpty ? 0 : Metrics.header + projects.map(height).reduce(0, +))
    }
}

struct TodayView: View {
    let plan: TodayPlan, tagged: Bool, selected: String?
    @ObservedObject var model: BoardModel

    var body: some View {
        if !plan.loaded || plan.isEmpty {
            Text(plan.loaded ? "Nothing finished \(plan.yesterday ? "yesterday" : "yet today")" : "Reading your sessions")
                .font(.system(size: 12.5)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity).frame(height: 64)
        } else {
            VStack(spacing: 0) {
                HStack(spacing: Metrics.gap) {
                    tile("\(plan.projects.map(\.done.count).reduce(0, +))", "finished", plan.projects.isEmpty ? Ink.strong : Ink.good)
                    tile(longTime(plan.projects.map(\.total).reduce(0, +)), "of work")
                    tile("\(plan.projects.count)", plan.projects.count == 1 ? "project" : "projects")
                }
                if !plan.waiting.isEmpty {
                    Header(text: "Waiting on you", color: SessionState.needsYou.color)
                    card(Ink.alert) { Rows(sessions: plan.waiting, density: .full, tagged: tagged, selected: selected, model: model) }
                }
                if !plan.push.isEmpty { PushView(plan: plan.push, selected: selected, model: model) }
                if !plan.projects.isEmpty {
                    Header(text: plan.yesterday ? "Finished yesterday" : "Finished today")
                    card { ForEach(Array(plan.projects.enumerated()), id: \.element.id) { i, p in project(p, first: i == 0) } }
                }
            }
        }
    }

    private func tile(_ value: String, _ name: String, _ color: Color = Ink.strong) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(value).font(.system(size: 18, weight: .semibold)).foregroundStyle(color).monospacedDigit()
            Text(name).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
        }
        .lineLimit(1).frame(maxWidth: .infinity).frame(height: TodayPlan.tiles)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card)).accessibilityElement(children: .combine)
    }

    /// The newest result, and all of them when it is open.
    private func project(_ p: ProjectDay, first: Bool) -> some View {
        let open = plan.opened.contains(p.name)
        return VStack(spacing: 0) {
            Hover(picked: selected == "p:" + p.name, action: { model.toggle(p.name) }) {
                HStack(spacing: Metrics.iconGap) {
                    chevron(open)
                    VStack(spacing: 2.5) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                            Spacer(minLength: 8)
                            Text("\(p.done.count) finished").font(.system(size: 11.5)).foregroundStyle(Ink.normal)
                        }
                        HStack(alignment: .firstTextBaseline) {
                            Text(open ? p.tools.map(\.rawValue).joined(separator: " and ") : p.done[0].text).font(.system(size: 12)).foregroundStyle(Ink.quiet)
                            Spacer(minLength: 16)
                            Text(longTime(p.total)).font(.system(size: 11)).foregroundStyle(Ink.quiet).fixedSize()
                        }
                    }
                }
                .lineLimit(1).monospacedDigit().padding(.horizontal, 12).frame(height: Metrics.row)
            }
            .help(open ? "" : p.done[0].text)
            .accessibilityLabel("\(p.name), \(p.done.count) finished in \(longTime(p.total)). Latest: \(p.done[0].text)")
            if open {
                ForEach(Array(p.done.enumerated()), id: \.offset) { _, f in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(f.text).font(.system(size: 12)).foregroundStyle(Ink.normal).lineLimit(TodayPlan.twoLines(f) ? 2 : 1).fixedSize(horizontal: false, vertical: true)
                        Spacer(minLength: 0)
                        Text(f.at, style: .time).font(.system(size: 11)).foregroundStyle(Ink.quiet).monospacedDigit().fixedSize()
                    }
                    .padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: TodayPlan.height(f))
                    .help(f.question.map { "\(f.text)\n\($0)" } ?? f.text)
                }
                Color.clear.frame(height: 8)
            }
        }
        .overlay(alignment: .top) { if !first { divider } }.id("p:" + p.name)
    }
}

/// Which projects used the weekly limits.
struct WeekPlan {
    static let rows = 8, sessions = 6, line: CGFloat = 23
    struct Group { let provider: Provider, limit: Limit?, projects: [ProjectUse], others: (count: Int, share: Double)? }
    let loaded: Bool, groups: [Group], opened: Set<String>

    init(_ store: SessionStore, _ model: BoardModel, now: Date = Date()) {
        loaded = store.use != nil; opened = model.openedProjects
        groups = Provider.allCases.compactMap { p in
            let l = store.limits[p]?.weekly, resets = l?.resets.flatMap { $0 > now ? $0 : nil }
            // Without a running week, this shows how the last seven days were split.
            let all = splitUse(store.use ?? [], provider: p, since: resets.map { $0.addingTimeInterval(-(l?.window ?? 604800)) } ?? now.addingTimeInterval(-604800), used: resets == nil ? 100 : l!.used)
            guard !all.isEmpty else { return nil }
            let shown = all.count > Self.rows ? Array(all.prefix(Self.rows - 1)) : all, rest = all.dropFirst(shown.count)
            return Group(provider: p, limit: resets == nil ? nil : l, projects: shown, others: rest.isEmpty ? nil : (rest.count, rest.map(\.share).reduce(0, +)))
        }
    }
    func lines(_ p: ProjectUse) -> Int { opened.contains(p.id) ? min(p.sessions.count, Self.sessions) + (p.sessions.count > Self.sessions ? 1 : 0) : 0 }
    func height(_ p: ProjectUse) -> CGFloat { Metrics.oneLine + (lines(p) == 0 ? 0 : CGFloat(lines(p)) * Self.line + 8) }
    var height: CGFloat {
        guard loaded, !groups.isEmpty else { return 64 }
        return groups.map { g in Metrics.header + g.projects.map(height).reduce(0, +) + (g.others == nil ? 0 : Metrics.oneLine) }.reduce(0, +)
    }
}

struct WeekView: View {
    let plan: WeekPlan
    @ObservedObject var model: BoardModel

    var body: some View {
        if !plan.loaded || plan.groups.isEmpty {
            Text(plan.loaded ? "No sessions in the last week" : "Adding up the week").font(.system(size: 12.5)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity).frame(height: 64)
        } else {
            VStack(spacing: 0) {
                ForEach(plan.groups, id: \.provider) { g in
                    let left = g.limit?.left(Date()) ?? 100
                    HStack {
                        Text(g.limit.map { "\(g.provider.rawValue), \(percent($0.used)) of the weekly limit used" } ?? "\(g.provider.rawValue), the last 7 days").fontWeight(.semibold).foregroundStyle(left < 35 ? Ink.limit(left) : Ink.quiet)
                        Spacer()
                        if let r = g.limit?.resets { Text("resets in \(longTime(r.timeIntervalSinceNow))") }
                    }
                    .font(.system(size: 11)).foregroundStyle(Ink.quiet).padding(.horizontal, 12).frame(height: Metrics.header)
                    .help("Estimated from the tokens each session on this Mac used, agents included. Other computers and claude.ai aren't counted.")
                    card {
                        let top = g.projects.map(\.share).max() ?? 1
                        ForEach(Array(g.projects.enumerated()), id: \.element.id) { i, p in
                            project(p, top).overlay(alignment: .top) { if i > 0 { divider } }.id("p:" + p.id)
                        }
                        if let o = g.others {
                            HStack { Text("\(o.count) other projects"); Spacer(); Text(percent(o.share)) }
                                .font(.system(size: 12)).foregroundStyle(Ink.quiet).padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: Metrics.oneLine).overlay(alignment: .top) { divider }
                        }
                    }
                }
            }
        }
    }

    private func project(_ p: ProjectUse, _ top: Double) -> some View {
        let open = plan.opened.contains(p.id)
        return VStack(spacing: 0) {
            Hover(picked: model.selected == "p:" + p.id, action: { model.toggle(p.id) }) {
                HStack(spacing: Metrics.iconGap) {
                    chevron(open)
                    Text(p.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                    Spacer(minLength: 8)
                    Bar(part: p.share / top, color: Ink.bar).frame(width: 170)
                    Text(percent(p.share)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.strong).monospacedDigit().frame(width: 62, alignment: .trailing)
                }
                .lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
            }
            .accessibilityLabel("\(p.name), \(percent(p.share)) of the weekly limit")
            if open {
                ForEach(Array(p.sessions.prefix(WeekPlan.sessions).enumerated()), id: \.offset) { _, s in line(s.title, s.share) }
                if p.sessions.count > WeekPlan.sessions {
                    line("\(p.sessions.count - WeekPlan.sessions) more", p.sessions.dropFirst(WeekPlan.sessions).map(\.share).reduce(0, +))
                }
                Color.clear.frame(height: 8)
            }
        }
    }
    private func line(_ title: String, _ share: Double) -> some View {
        HStack { Text(title).foregroundStyle(Ink.normal); Spacer(minLength: 12); Text(percent(share)).foregroundStyle(Ink.quiet).monospacedDigit().fixedSize() }
            .font(.system(size: 12)).lineLimit(1).padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: WeekPlan.line)
    }
}

var divider: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.5).padding(.leading, Metrics.text) }

/// A small name with a big number under it.
struct NumberTile: View {
    static let height: CGFloat = 52
    let name: String, value: Text, detail: String
    var action = ""                 // blue text in the corner
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(name).foregroundStyle(Ink.quiet)
                Spacer(minLength: 0)
                Text(action).fontWeight(.medium).foregroundStyle(link)
            }
            .font(.system(size: 10.5))
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                value.font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.strong).monospacedDigit().minimumScaleFactor(0.7).layoutPriority(1)
                Text(detail).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
            }
        }
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: Self.height)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card)).accessibilityElement(children: .combine)
    }
}

// MARK: Mac

struct MacPlan {
    static let folder: CGFloat = 26, shown = 8
    let servers: [Server]?, databases: [Server], disk: Disk?, folders: [Folder], measuring: Bool, open: Bool, measured: Date?
    static let more = "l:more"
    let speed: Speed?, test: SpeedTest?, testing: Bool, failed: Bool
    let leftovers: [Leftover], listed: [Leftover], moved: [Moved], moving: Set<String>, kept: [Kept], cleaning: Bool, looking: Bool
    let morePorts: Set<String>      // servers that show all their ports
    let load: Load, kinds: [LoadKind], openLoad: LoadKind?, facts: [String], apps: [AppUse]?

    init(_ store: SessionStore, _ model: BoardModel) {
        servers = store.servers?.filter(\.canStop); databases = (store.servers ?? []).filter { !$0.canStop }
        morePorts = Set((store.servers ?? []).filter { !$0.morePorts.isEmpty && model.openedProjects.contains(ServerRow.ports($0)) }.map(\.id))
        load = store.load; let shown = store.load.kinds; kinds = shown
        let tile = model.openLoad.flatMap { shown.contains($0) ? $0 : nil }
        openLoad = tile; facts = tile.map { store.loadFacts.line($0, store.load) } ?? []; apps = tile.flatMap { store.apps[$0] }
        speed = store.speed; test = store.speedTest; testing = store.testingSpeed; failed = store.testFailed
        disk = store.disk; measured = store.foldersAt; measuring = store.measuring
        // All caches make one row.
        let caches = store.folders.filter { $0.isCache && $0.bytes > 1e8 }, rest = store.folders.filter { !$0.isCache }
        let one = caches.first.map { Folder(path: $0.path, name: "Caches", bytes: caches.map(\.bytes).reduce(0, +), isCache: true,
                                            detail: caches.prefix(4).map(\.name).joined(separator: ", ") + ", downloaded again if cleared") }
        folders = Array((rest + (one.map { [$0] } ?? [])).sorted { $0.bytes > $1.bytes }.prefix(Self.shown))
        open = model.showFolders && !folders.isEmpty
        let all = store.leftovers ?? []
        leftovers = all; listed = all.count < 10 || model.openedProjects.contains(Self.more) ? all : Array(all.prefix(8)); moved = store.moved; moving = store.moving
        kept = store.kept.filter { !$0.why.hasPrefix("used in") && $0.why != "in use" }        // the rest is simply not old
        looking = store.leftovers == nil && store.looking
        cleaning = model.showCleanup && !(leftovers.isEmpty && moved.isEmpty)
    }
    var hasCleanup: Bool { !leftovers.isEmpty || !moved.isEmpty || looking }
    /// "14 old copies and 22 build folders"
    var cleanup: String {
        if looking { return "Looking for old copies and builds, this takes a few minutes" }
        let n = { (k: Leftover.Kind) in leftovers.filter { $0.kind == k }.map(\.paths.count).reduce(0, +) }, c = n(.copies), b = n(.builds)
        let parts = [c == 0 ? nil : "\(c) old project \(c == 1 ? "copy" : "copies")", b == 0 ? nil : "\(b) old build \(b == 1 ? "folder" : "folders")"].compactMap { $0 }
        return parts.isEmpty ? "Moved to the Trash" : parts.joined(separator: " and ")
    }
    var cleanupHeight: CGFloat {
        guard hasCleanup else { return 0 }
        return Metrics.gap + 40 + (cleaning ? CGFloat(listed.count + moved.count + (listed.count < leftovers.count ? 1 : 0)) * Metrics.oneLine + (note == nil ? 0 : Self.folder) + 4 : 0)
    }
    var note: String? {
        if !moved.isEmpty { return "Empty the Trash to get the space back" }
        return kept.isEmpty ? nil : "Left alone: \(kept.count) \(kept.count == 1 ? "copy" : "copies") with work that isn't saved elsewhere"
    }
    /// The three biggest, by their last folder name.
    var biggest: String? {
        folders.isEmpty ? (measuring ? "Measuring folders, this takes a few minutes" : nil)
            : folders.prefix(3).map { "\(($0.name as NSString).lastPathComponent) \(gigabytes($0.bytes))" }.joined(separator: ", ")
    }
    var loadHeight: CGFloat { NumberTile.height + Metrics.gap + (openLoad.map { LoadCard.height($0, apps) + Metrics.gap } ?? 0) }
    var diskHeight: CGFloat { (biggest == nil ? 54 : 74) + (open ? CGFloat(folders.count) * Self.folder + 8 : 0) }
    var height: CGFloat {
        let list = (servers ?? []).map { Metrics.oneLine + (morePorts.contains($0.id) ? ServerRow.height($0.morePorts) : 0) }.reduce(0, +)
        return loadHeight + NumberTile.height + (disk == nil ? 0 : Metrics.gap + diskHeight) + cleanupHeight + Metrics.header + (list == 0 ? 48 : list) + (databases.isEmpty ? 0 : Metrics.oneLine)
    }
}

struct MacView: View {
    let plan: MacPlan
    @ObservedObject var model: BoardModel

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: Metrics.gap) {
                ForEach(plan.kinds, id: \.self) { k in
                    LoadTile(kind: k, load: plan.load, open: plan.openLoad == k, picked: model.selected == k.id) { model.openLoad = model.openLoad == k ? nil : k }.id(k.id)
                }
            }
            .padding(.bottom, Metrics.gap)
            if let k = plan.openLoad { LoadCard(kind: k, facts: plan.facts, apps: plan.apps, openMonitor: model.openMonitor).padding(.bottom, Metrics.gap) }
            HStack(spacing: Metrics.gap) {
                now("Download", plan.speed?.down); now("Upload", plan.speed?.up); test
            }
            if let d = plan.disk { card { disk(d) }.padding(.top, Metrics.gap).id("disk") }
            if plan.hasCleanup { card { cleanup }.padding(.top, Metrics.gap).id("cleanup") }
            Header(text: "Running servers")
            card {
                if let list = plan.servers, !list.isEmpty {
                    ForEach(Array(list.enumerated()), id: \.element.id) { i, s in
                        ServerRow(server: s, open: plan.morePorts.contains(s.id), model: model).overlay(alignment: .top) { if i > 0 { divider } }.id(s.id)
                    }
                } else {
                    Text(plan.servers == nil ? "Looking for servers" : "No servers are running")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity).frame(height: 48)
                }
                if !plan.databases.isEmpty {
                    HStack(spacing: Metrics.iconGap) {
                        Image(systemName: "cylinder").font(.system(size: 11)).frame(width: 16)
                        Text(plan.databases.map { "\($0.name) \($0.ports.map(String.init).joined(separator: " "))" }.joined(separator: ", "))
                        Spacer()
                    }
                    .font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
                    .overlay(alignment: .top) { divider }
                }
            }
        }
    }

    private func now(_ name: String, _ bits: Double?) -> some View {
        let t = bits.map(speedText)
        return NumberTile(name: name, value: Text(t?.0 ?? "Measuring"), detail: t.map { "\($0.1) now" } ?? "")
            .help(bits.map { String(format: "%.1f MB a second, all apps together", $0 / 8e6) } ?? "")
    }
    /// The most the connection can do. It moves a lot of data, so it needs a click.
    private var test: some View {
        let arrow = { (n: String, bits: Double) in Text("\(Text(Image(systemName: n)).font(.system(size: 11, weight: .bold)).foregroundStyle(Ink.quiet)) \(megabits(bits))") }
        return Button { model.testSpeed() } label: {
            if plan.testing { NumberTile(name: "Speed test", value: Text("Testing"), detail: "about 15 seconds") }
            else if plan.failed { NumberTile(name: "Speed test", value: Text("No result"), detail: "", action: "Try again") }
            else if let t = plan.test {
                NumberTile(name: "Speed test, \(shortTime(-t.at.timeIntervalSinceNow)) ago", value: Text("\(arrow("arrow.down", t.down))  \(arrow("arrow.up", t.up))"), detail: "Mbps", action: "Test again")
            } else { NumberTile(name: "Speed test", value: Text("Test now").foregroundStyle(link), detail: "") }
        }
        .buttonStyle(.plain)
        .help("Finds the most your connection can do, with the test that comes with macOS.\nIt can use a few hundred MB. Key: T")
        .accessibilityLabel(plan.test.map { "Speed test: \(megabits($0.down)) megabits down, \(megabits($0.up)) up. Test again" } ?? "Run a speed test")
    }

    @ViewBuilder private var cleanup: some View {
        Hover(picked: model.selected == "cleanup", action: { model.showCleanup.toggle() }) {
            HStack(spacing: 7) {
                Text("Cleanup").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                Text(plan.cleanup).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                Spacer(minLength: 8)
                if !plan.leftovers.isEmpty { Text(gigabytes(plan.leftovers.map(\.bytes).reduce(0, +))).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.good).monospacedDigit() }
                if !plan.looking { chevron(plan.cleaning) }
            }
            .lineLimit(1).padding(.horizontal, 12).frame(height: 40)
        }
        if plan.cleaning {
            ForEach(plan.moved, id: \.at) { m in
                HStack(spacing: 7) {
                    Text(m.project).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.normal).layoutPriority(1)
                    Text("\(gigabytes(m.bytes)) moved to the Trash").font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                    Spacer(minLength: 8)
                    Button("Put back") { model.putBack(m) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(link)
                }
                .lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine).overlay(alignment: .top) { line }
            }
            ForEach(plan.listed) { l in LeftoverRow(item: l, busy: plan.moving.contains(l.id), model: model).overlay(alignment: .top) { line }.id(l.id) }
            if plan.listed.count < plan.leftovers.count {
                Hover(picked: model.selected == MacPlan.more, action: { model.toggle(MacPlan.more) }) {
                    HStack(spacing: 7) {
                        Text("\(plan.leftovers.count - plan.listed.count) smaller ones").foregroundStyle(link)
                        Spacer()
                        Text(gigabytes(plan.leftovers.dropFirst(plan.listed.count).map(\.bytes).reduce(0, +))).foregroundStyle(Ink.normal).monospacedDigit()
                    }
                    .font(.system(size: 12)).padding(.horizontal, 12).frame(height: Metrics.oneLine)
                }
                .overlay(alignment: .top) { line }.id(MacPlan.more)
            }
            if let n = plan.note {
                Text(n).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: MacPlan.folder)
                    .help(plan.kept.map { "\($0.project), \(($0.path as NSString).lastPathComponent): \($0.why)" }.joined(separator: "\n"))
            }
            Color.clear.frame(height: 4)
        }
    }
    private var line: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.5).padding(.leading, 12) }

    private func disk(_ d: Disk) -> some View {
        let color = d.level == 2 ? Ink.low : d.level == 1 ? SessionState.needsYou.color : Ink.good
        return VStack(spacing: 0) {
            Hover(picked: model.selected == "disk", action: { model.showFolders.toggle() }) {
                VStack(spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 5) {
                        Text("Disk").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                        Spacer()
                        Text("\(gigabytes(d.free)) free").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(d.level > 0 ? color : Ink.strong)
                        Text("of \(gigabytes(d.total))").font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                    }
                    Bar(part: 1 - d.free / d.total, color: color)
                    if let b = plan.biggest {
                        HStack(spacing: 4) {
                            Text(plan.open ? "Biggest folders" : b)
                            Spacer(minLength: 8)
                            if !plan.folders.isEmpty { chevron(plan.open) }
                        }
                        .font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1)
                    }
                }
                .monospacedDigit().padding(.horizontal, 12).frame(height: plan.biggest == nil ? 54 : 74)
            }
            .help(plan.measured.map { "Folders measured \(shortTime(-$0.timeIntervalSinceNow)) ago" } ?? "")
            if plan.open {
                ForEach(plan.folders) { f in
                    Hover(picked: model.selected == f.path, action: { model.showFolder(f.path) }) {
                        HStack(spacing: 8) {
                            Text(f.name).foregroundStyle(Ink.normal).layoutPriority(1)
                            Text(f.detail).font(.system(size: 11)).foregroundStyle(Ink.quiet)
                            Spacer(minLength: 8)
                            Text(gigabytes(f.bytes)).foregroundStyle(Ink.normal).monospacedDigit().fixedSize()
                        }
                        .font(.system(size: 12)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 12).frame(height: MacPlan.folder)
                    }
                    .help("Show in Finder")
                }
                Color.clear.frame(height: 8)
            }
        }
    }
}

struct LeftoverRow: View {
    let item: Leftover, busy: Bool
    @ObservedObject var model: BoardModel
    @State private var hover = false

    var body: some View {
        let picked = model.selected == item.id, asked = model.askStop == item.id
        HStack(spacing: 7) {
            Text(item.project).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.normal).layoutPriority(1)
            Text("\(item.detail), \(shortTime(-item.lastUsed.timeIntervalSinceNow)) old").font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
            Spacer(minLength: 8)
            if busy { Text("Moving").font(.system(size: 11.5)).foregroundStyle(Ink.quiet) }
            else {
                if hover || picked || asked {
                    Button { model.trash(item) } label: {
                        Text(asked ? "Move it?" : "Move to Trash").font(.system(size: 11.5, weight: .medium)).foregroundStyle(asked ? Color.white : Ink.normal).fixedSize()
                            .padding(.horizontal, 9).frame(height: 21).background(Capsule().fill(asked ? Color(red: 0.75, green: 0.22, blue: 0.20) : Color.white.opacity(0.13))).contentShape(Capsule())
                    }
                    .buttonStyle(.plain).accessibilityLabel(asked ? "Confirm moving \(item.project) to the Trash" : "Move \(item.project) to the Trash")
                }
                Text(item.bytes < 1e8 ? "\(Int(item.bytes / 1e6)) MB" : gigabytes(item.bytes)).font(.system(size: 12)).foregroundStyle(Ink.normal).monospacedDigit().frame(width: 54, alignment: .trailing)
            }
        }
        .lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
        .background(Color.white.opacity(picked ? 0.14 : hover ? 0.05 : 0)).contentShape(Rectangle()).onHover { hover = $0 }
        .help((item.kind == .copies ? "Everything in these copies is committed, and the commits stay in the main project.\n" : "These are made again the next time the project is installed or built.\n")
              + item.paths.prefix(20).map { $0.hasPrefix(home) ? "~" + $0.dropFirst(home.count) : $0 }.joined(separator: "\n"))
    }
}

struct ServerRow: View {
    let server: Server, open: Bool
    @ObservedObject var model: BoardModel
    @State private var hover = false

    static let across = 12, line: CGFloat = 24
    static func ports(_ s: Server) -> String { "ports:\(s.id)" }
    static func height(_ more: [Int]) -> CGFloat { more.isEmpty ? 0 : CGFloat((more.count + across - 1) / across) * line + 6 }

    private var warning: String? {
        server.isPublic ? server.detail : server.clashes.min { $0.key < $1.key }.map { "Shares port \($0.key) with \($0.value)" }
    }

    var body: some View {
        VStack(spacing: 0) {
            row
            if open { more }
        }
    }

    private func port(_ p: Int) -> some View {
        Button { model.openPort(p) } label: {
            Text(String(p)).font(.system(size: 12, weight: .medium)).foregroundStyle(link).monospacedDigit().fixedSize().frame(height: 22).contentShape(Rectangle())
        }
        .buttonStyle(.plain).help("Open localhost:\(String(p))").accessibilityLabel("Open port \(String(p))")
    }

    private var more: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0, alignment: .leading), count: Self.across), alignment: .leading, spacing: 0) {
            ForEach(server.morePorts, id: \.self) { port($0).frame(height: Self.line) }
        }
        .padding(.leading, Metrics.text).padding(.trailing, 12).padding(.bottom, 6)
    }

    private var row: some View {
        HStack(spacing: Metrics.iconGap) {
            Image(systemName: server.isPublic ? "globe" : server.containers.isEmpty ? "terminal" : "shippingbox")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(warning == nil ? Ink.quiet : SessionState.needsYou.color).frame(width: 16)
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text(server.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong).layoutPriority(1)
                Text(warning ?? server.detail).font(.system(size: 11.5)).foregroundStyle(warning == nil ? Ink.quiet : SessionState.needsYou.color)
            }
            Spacer(minLength: 6)
            ForEach(server.firstPorts, id: \.self, content: port)
            if !server.morePorts.isEmpty {
                Button { model.toggle(Self.ports(server)) } label: {
                    Text(open ? "Fewer" : "\(server.morePorts.count) more").font(.system(size: 11.5)).foregroundStyle(Ink.normal).fixedSize().frame(height: 22).contentShape(Rectangle())
                }
                .buttonStyle(.plain).accessibilityLabel(open ? "Show fewer ports" : "Show \(server.morePorts.count) more ports")
            }
            ZStack(alignment: .trailing) {
                Color.clear
                if hover || model.askStop == server.id || model.stopping[server.id] != nil { stop }
                else { Text(shortTime(-server.since.timeIntervalSinceNow)).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).monospacedDigit() }
            }
            .frame(width: 78, height: 22)
        }
        .lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
        .background(Color.white.opacity(model.selected == server.id ? 0.14 : hover ? 0.05 : 0)).contentShape(Rectangle()).onHover { hover = $0 }
        .help(tip)
        .accessibilityElement(children: .contain).accessibilityAction(named: "Stop") { model.stop(server, false) }
    }

    private var tip: String {
        let ports = server.ports.isEmpty ? "" : "\nPort\(server.ports.count == 1 ? "" : "s") \(server.ports.map(String.init).joined(separator: ", "))"
        return "\(server.name), \(server.detail)\(ports)\nRunning since \(server.since.formatted(date: .abbreviated, time: .shortened))"
    }

    /// Stopping takes a second click, because the board opens when the pointer passes by.
    @ViewBuilder private var stop: some View {
        let since = model.stopping[server.id].map { Date().timeIntervalSince($0) }, asked = model.askStop == server.id
        let stuck = (since ?? 0) > 6 && server.containers.isEmpty
        if since != nil && !stuck {
            Text("Stopping").font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
        } else {
            Button { model.stop(server, stuck) } label: {
                Text(asked ? (stuck ? "Force it?" : server.containers.count > 1 ? "Stop all \(server.containers.count)?" : "Stop it?") : stuck ? "Force stop" : "Stop")
                    .font(.system(size: 11.5, weight: .medium)).foregroundStyle(asked ? Color.white : Ink.normal).fixedSize()
                    .padding(.horizontal, 9).frame(height: 21)
                    .background(Capsule().fill(asked ? Color(red: 0.75, green: 0.22, blue: 0.20) : Color.white.opacity(0.13))).contentShape(Capsule())
            }
            .buttonStyle(.plain).accessibilityLabel(asked ? "Confirm stopping \(server.name)" : "Stop \(server.name)")
        }
    }
}
