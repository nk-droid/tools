import SwiftUI

// The Subscriptions page: trials that need a decision, other trials, what is paid for, and what was cancelled.

/// What the columns of a row say.
struct SubscriptionCells {
    var about = "", remark = false, projects = ""       // remark: something to know, in place of the plan
    var before = "", price = "", after = ""
    var day = "", month = "", left = ""
    /// Words without a period, such as "pay as you go", go over both columns of the price.
    var words: Bool { after.isEmpty && price.first?.isLetter == true && price != "Free" && price != "No charge" }
}

/// Each column is as wide as the longest thing in it, so prices, periods and dates line up in every section.
struct SubscriptionColumns {
    static let day: CGFloat = 16, gap: CGFloat = 4, apart: CGFloat = 15
    private(set) var name: CGFloat = 0, price: CGFloat = 0, every: CGFloat = 0, month: CGFloat = 0, left: CGFloat = 0
    var cost: CGFloat { price + (every == 0 ? 0 : Self.gap + every) }

    init(_ rows: [SubscriptionCells] = [], names: [String] = []) {
        func wide(_ s: String, _ size: CGFloat, _ w: NSFont.Weight = .regular) -> CGFloat { s.isEmpty ? 0 : (s as NSString).size(withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: size, weight: w)]).width.rounded(.up) + 1 }
        func most(_ f: (SubscriptionCells) -> CGFloat) -> CGFloat { rows.map(f).max() ?? 0 }
        func amount(_ r: SubscriptionCells) -> CGFloat { (r.before.isEmpty ? 0 : wide(r.before, 11.5) + Self.gap) + wide(r.price, 12.5, .semibold) }
        price = most { $0.words ? 0 : amount($0) }; every = most { wide($0.after, 11.5) }; month = most { wide($0.month, 12) }; left = most { wide($0.left, 12, .semibold) }
        // A long name only gets room that the plans and projects don't need.
        let about = most { r in [wide(r.about, 12), r.projects.isEmpty ? 0 : 16 + wide(r.projects, 12)].filter { $0 > 0 }.reduce(0) { $0 + $1 + ($0 > 0 ? 10 : 0) } }
        let right = max(cost, most { $0.words ? amount($0) : 0 }) + (month == 0 ? 0 : Self.apart + Self.day + Self.gap + month) + (left == 0 ? 0 : Self.apart + left) + 20
        let room = Metrics.width - Metrics.side * 2 - 24 - SubscriptionsPlan.logo - Metrics.iconGap - Columns.gap * 2
        name = Columns.width(names, most: max(150, room - right - about))
    }
}

struct SubscriptionsPlan {
    static let done = "t:finished", tile = NumberTile.height, row: CGFloat = 36, logo: CGFloat = 24, chips: CGFloat = 32, empty: CGFloat = 104
    let broken: Bool, opened: Set<String>, needsLogin: Bool, writing: Bool
    private let all: [Subscription], form: SubscriptionForm
    let kinds: [SubscriptionForm.Kind], kind: SubscriptionForm.Kind?     // the filters, and the one that is on
    let categories: [Category], category: Category?                       // the ones inside that filter
    let known: [String]             // projects to suggest: ones in the list first, then ones with a session
    let decide: [Subscription], trials: [Subscription], active: [Subscription], free: [Subscription], cancelled: [Subscription]
    let bill: CloudBill?, billOff: Bool, billProblem: String?, readingBill: Bool
    private let cloud: String?      // the entry the bill belongs to
    private(set) var columns = SubscriptionColumns()

    init(_ store: SessionStore, _ model: BoardModel, now: Date = Date()) {
        bill = store.bill.flatMap { $0.lines.isEmpty ? nil : $0 }; billOff = store.billOff; readingBill = store.readingBill; cloud = store.cloud?.id
        billProblem = store.billProblem ?? (store.bill?.lines.isEmpty == true ? "The export is on, but nothing has arrived yet" : nil)
        broken = store.listBroken; opened = model.openedProjects; writing = model.form != nil; form = model.form ?? model.formStart; all = store.subscriptions ?? []
        let there = Set(all.compactMap(\.kind)), shown = there.count > 1 ? SubscriptionForm.Kind.allCases.filter(there.contains) : []
        let only = model.kind.flatMap { shown.contains($0) ? $0 : nil }     // the last trial may just have been cancelled
        kinds = shown; kind = only
        let inside = all.filter { only == nil || $0.kind == only }, some = Set(inside.compactMap(\.category))
        // Not worth a row when everything is in the same one.
        categories = some.count > 1 || some.count == 1 && inside.contains { $0.category == nil } ? Category.allCases.filter(some.contains) : []
        let about = model.category.flatMap { [categories] c in categories.contains(c) ? c : nil }
        category = about
        var names: [String] = []
        let often = Dictionary(grouping: all.flatMap(\.projects), by: { $0 }).sorted { ($0.value.count, $1.key) > ($1.value.count, $0.key) }.map(\.key)
        for n in often + store.sessions.map(\.project) where !n.isEmpty && !names.contains(where: { $0.caseInsensitiveCompare(n) == .orderedSame }) { names.append(n) }
        known = names
        func pick(_ g: Subscription.Group) -> [Subscription] {
            inside.filter { $0.group(now) == g && (about == nil || $0.category == about) }.sorted { a, b in
                let x = a.status == .trial ? a.cancelBy ?? .distantPast : a.nextRenewal(now) ?? .distantFuture, y = b.status == .trial ? b.cancelBy ?? .distantPast : b.nextRenewal(now) ?? .distantFuture
                return (x, a.name) < (y, b.name)
            }
        }
        decide = pick(.decide); trials = pick(.trial); active = pick(.active); free = pick(.free); cancelled = pick(.cancelled)
        needsLogin = !model.opensAtLogin && there.contains { $0 != .free }
        let list = groups.flatMap(\.list)
        columns = SubscriptionColumns(list.map { cells($0, now) }, names: (list + cancelled).map(\.name))
    }
    /// What a row says, apart from the name.
    func cells(_ t: Subscription, _ now: Date = Date()) -> SubscriptionCells {
        var c = SubscriptionCells(), b = bill(t)
        (c.before, c.price, c.after) = t.amount()
        if let b, b.charges() { (c.before, c.price, c.after) = ("", cents(b.toPay(), b.currency), "this month") }
        if let b { c.about = b.charges() ? "Google is charging you" : t.spent(b) }
        else if t.overdue() || t.nextDay(now) == nil && !t.isFree { c.about = t.next(now) }
        c.remark = !c.about.isEmpty
        if !c.remark {
            c.about = t.plan.caseInsensitiveCompare(c.price) == .orderedSame ? "" : t.plan      // not "Free" twice
            c.projects = t.projects.isEmpty ? "" : ProjectNames.short(t.projects)
        }
        if let d = t.nextDay(now) { (c.day, c.month) = dayAndMonth(d, now: now) }
        c.left = t.countdown(now)
        return c
    }
    var isEmpty: Bool { all.isEmpty }
    /// The form takes the place of the list. An empty list shows it right away.
    var showsForm: Bool { !broken && (writing || isEmpty) }
    /// The card or email that most entries have.
    func used(_ k: KeyPath<Subscription, String>) -> String? { Dictionary(grouping: all.map { $0[keyPath: k] }.filter { !$0.isEmpty }, by: { $0 }).max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key }
    /// The one that charges first.
    var next: Subscription? { (decide + trials + active).filter { $0.nextCharge() != nil }.min { $0.nextCharge()! < $1.nextCharge()! } }
    var paying: String? { monthlyTotal(active) }
    var added: String? { monthlyTotal((decide + trials).filter(\.charges)) }
    var hasTiles: Bool { next != nil || paying != nil || added != nil }
    var showsCancelled: Bool { opened.contains(Self.done) }
    var groups: [(name: String, list: [Subscription])] { [("Decide soon", decide), ("Free trials", trials), ("Paid plans", active), ("Free plans", free)].filter { !$0.1.isEmpty } }

    /// The bill of the entry that is the Google Cloud account.
    func bill(_ t: Subscription) -> CloudBill? { t.id == cloud ? bill : nil }
    func isCloud(_ t: Subscription) -> Bool { t.id == cloud }
    var showsSteps: Bool { billOff && !readingBill }
    func details(_ t: Subscription) -> SubscriptionDetails {
        SubscriptionDetails(t, bill: bill(t), problem: billProblem, isCloud: isCloud(t), steps: isCloud(t) && showsSteps ? [billProblem ?? "Google shares spending through an export, which is off. To turn it on:"] + BillReader.steps : [], reading: readingBill)
    }
    var names: CGFloat { columns.name }
    func height(_ t: Subscription) -> CGFloat { Self.row + (opened.contains(t.id) ? details(t).height : 0) }
    var height: CGFloat {
        if broken { return Self.empty }
        if showsForm { return FormView.height(form) }
        let picker = categories.isEmpty ? 0 : Self.chips + (hasTiles ? 0 : -Metrics.gap)       // a header brings its own space
        let lists = groups.map { Metrics.header + $0.list.map(height).reduce(0, +) }.reduce(0, +)
        let old = cancelled.isEmpty ? 0 : (groups.isEmpty && categories.isEmpty ? 0 : Metrics.gap) + Metrics.oneLine * CGFloat(1 + (showsCancelled ? cancelled.count : 0))
        return picker + (hasTiles ? Self.tile : 0) + lists + old + (needsLogin ? Metrics.offer : 0)
    }
}

struct SubscriptionsView: View {
    let plan: SubscriptionsPlan
    @ObservedObject var model: BoardModel

    var body: some View {
        if plan.showsForm {
            FormView(plan: plan, model: model)
        } else if plan.broken {
            VStack(spacing: 7) {
                Text("The list can't be read").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                Text("Something in the file is off, often a missing comma. Nothing was changed.").font(.system(size: 12)).foregroundStyle(Ink.quiet)
                Button("Open the file") { model.openList() }.buttonStyle(.plain).font(.system(size: 12, weight: .semibold)).foregroundStyle(link)
            }
            .frame(maxWidth: .infinity).frame(height: SubscriptionsPlan.empty)
        } else {
            VStack(spacing: 0) {
                if !plan.categories.isEmpty { chips.frame(height: SubscriptionsPlan.chips - Metrics.gap).padding(.bottom, plan.hasTiles ? Metrics.gap : 0) }
                if plan.hasTiles {
                    HStack(spacing: Metrics.gap) {
                        if let t = plan.next, let e = t.nextCharge() { tile("Next charge", t.price.map { money($0, t.currency) } ?? t.name, "\(t.price == nil ? "" : t.name + ", ")\(shortDay(e))") }
                        if let s = plan.paying { tile("You pay now", s, "a month") }
                        if let s = plan.added { tile("If you keep every trial", (plan.paying == nil ? "" : "+") + s, "a month") }
                    }
                }
                ForEach(plan.groups, id: \.name) { g in
                    let soon = g.name == "Decide soon"
                    Header(text: g.name, count: g.list.count, color: soon ? SessionState.needsYou.color : Ink.quiet)
                    card(soon ? Ink.alert : Ink.card) { ForEach(Array(g.list.enumerated()), id: \.element.id) { i, t in row(t, soon: soon).overlay(alignment: .top) { if i > 0 { line } }.id(t.id) } }
                }
                if !plan.cancelled.isEmpty { card { cancelled }.padding(.top, plan.groups.isEmpty && plan.categories.isEmpty ? 0 : Metrics.gap) }
                if plan.needsLogin {
                    HStack(spacing: Metrics.iconGap) {
                        Image(systemName: "bell").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 16)
                        Text("Alerts only come while Topside is running").foregroundStyle(Ink.normal)
                        Spacer(minLength: 8)
                        Button("Open at login") { model.toggleLogin() }.buttonStyle(.plain).fontWeight(.semibold).foregroundStyle(link)
                    }
                    .font(.system(size: 12)).lineLimit(1).padding(.horizontal, 12).frame(height: 40)
                    .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card)).padding(.top, Metrics.gap)
                }
            }
        }
    }

    /// What it is for, inside the filter that is on.
    private var chips: some View {
        HStack(spacing: 6) {
            ForEach([nil] + plan.categories.map(Optional.some), id: \.self) { c in
                let on = plan.category == c
                Button { model.category = c } label: {
                    HStack(spacing: 5) {
                        if let c { Image(systemName: c.icon).font(.system(size: 9.5, weight: .semibold)) }
                        Text(c?.rawValue ?? "Everything").font(.system(size: 11.5, weight: on ? .semibold : .medium))
                    }
                    .foregroundStyle(on ? Ink.strong : Ink.quiet).fixedSize().padding(.horizontal, 10).frame(height: 24)
                    .background(Capsule().fill(on ? Color.white.opacity(0.18) : Ink.card)).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
    }

    private func folder(_ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) { Image(systemName: "folder").font(.system(size: 9.5)); Text(text) }.foregroundStyle(Ink.quiet)
    }
    private func tile(_ name: String, _ value: String, _ detail: String) -> some View { NumberTile(name: name, value: Text(value), detail: detail) }

    private func row(_ t: Subscription, soon: Bool) -> some View {
        let open = plan.opened.contains(t.id), urgent = t.status == .active ? ChargeAlert.stage(t) != nil : soon && (t.daysLeft() ?? 0) <= 1
        let bill = plan.bill(t), pays = bill?.charges() ?? false, charging = pays || bill.flatMap { t.creditPart($0) } ?? 0 >= 0.8
        let safe = t.isFree || !t.charges, missing = t.status == .active && !t.isFree && t.cost == nil, c = plan.cells(t), w = plan.columns
        return VStack(spacing: 0) {
            Hover(picked: model.selected == t.id, action: { model.toggle(t.id) }) {
                HStack(spacing: 0) {
                    LogoTile(name: t.name, size: SubscriptionsPlan.logo).padding(.trailing, Metrics.iconGap)
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Name(text: t.name)
                        HStack(alignment: .firstTextBaseline, spacing: 10) {
                            if c.remark { Text(c.about).foregroundStyle(charging || t.nextDay() == nil && !safe || t.overdue() ? SessionState.needsYou.color : Ink.normal) }
                            else {
                                if !c.about.isEmpty { Text(c.about).foregroundStyle(Ink.normal).layoutPriority(1) }
                                if !open, let first = t.projects.first {
                                    ViewThatFits(in: .horizontal) {
                                        folder(c.projects)
                                        if t.projects.count > 1 { folder("\(first) and \(t.projects.count - 1) more"); folder("\(t.projects.count) projects") }
                                        Color.clear.frame(width: 0, height: 0)
                                    }
                                }
                            }
                        }
                        Spacer(minLength: Columns.gap)
                        HStack(alignment: .firstTextBaseline, spacing: SubscriptionColumns.gap) {
                            if !c.before.isEmpty { Text(c.before).font(.system(size: 11.5)).foregroundStyle(Ink.quiet) }
                            Text(c.price).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(pays || missing ? SessionState.needsYou.color : safe ? Ink.good : t.price == nil ? Ink.normal : Ink.strong)
                        }
                        .fixedSize().frame(width: c.words ? w.cost : w.price, alignment: .trailing)
                        if !c.words, w.every > 0 { Text(c.after).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).fixedSize().frame(width: w.every, alignment: .leading).padding(.leading, SubscriptionColumns.gap) }
                        if w.month > 0 {
                            Text(c.day).foregroundStyle(Ink.quiet).fixedSize().frame(width: SubscriptionColumns.day, alignment: .trailing).padding(.leading, SubscriptionColumns.apart)
                            Text(c.month).foregroundStyle(Ink.quiet).fixedSize().frame(width: w.month, alignment: .leading).padding(.leading, SubscriptionColumns.gap)
                        }
                        if w.left > 0 {
                            Text(c.left).fontWeight(soon || urgent ? .semibold : .regular).foregroundStyle(urgent ? SessionState.needsYou.color : soon ? Ink.strong : Ink.quiet)
                                .fixedSize().frame(width: w.left, alignment: .trailing).padding(.leading, SubscriptionColumns.apart)
                        }
                    }
                    .font(.system(size: 12))
                    chevron(open).frame(width: 12).padding(.leading, 8)
                }
                .lineLimit(1).monospacedDigit().padding(.horizontal, 12).frame(height: SubscriptionsPlan.row)
            }
            .help(t.next())
            if open {
                plan.details(t).view
                HStack(spacing: 8) {
                    if let u = t.page { button(t.status == .active ? "Open billing page" : "Open cancel page", main: true) { model.openPage(u) } }
                    if plan.isCloud(t), plan.showsSteps { button("Open Google's page", main: t.page == nil) { model.openPage(BillReader.page) } }
                    if plan.isCloud(t) { button(plan.readingBill ? "Checking" : plan.billOff ? "Check again" : plan.bill == nil ? "Show spending" : "Refresh") { model.readBill() }.disabled(plan.readingBill).opacity(plan.readingBill ? 0.5 : 1) }
                    button("I cancelled it") { model.mark(t, .cancelled) }
                    if t.status == .trial { button("Keep it") { model.mark(t, .active) } }
                    else if let e = t.trialEnds, days(from: Date(), to: e) >= 0 { button("Not decided yet") { model.mark(t, .trial) } }
                    Spacer(minLength: 0)
                    button("Edit") { model.openForm(t) }
                }
                .padding(.leading, SubscriptionDetails.text).padding(.trailing, 12).frame(height: SubscriptionDetails.buttons)
            }
        }
    }

    @ViewBuilder private var cancelled: some View {
        Hover(picked: model.selected == SubscriptionsPlan.done, action: { model.toggle(SubscriptionsPlan.done) }) {
            HStack(spacing: Metrics.iconGap) {
                Image(systemName: "archivebox").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: SubscriptionsPlan.logo)
                Text("\(plan.cancelled.count) cancelled or ended").foregroundStyle(Ink.normal)
                Spacer(minLength: 8)
                chevron(plan.showsCancelled).frame(width: 12)
            }
            .font(.system(size: 12.5)).lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
        }
        .id(SubscriptionsPlan.done)
        if plan.showsCancelled {
            ForEach(plan.cancelled) { t in
                HStack(spacing: 0) {
                    LogoTile(name: t.name, size: 20).frame(width: SubscriptionsPlan.logo).padding(.trailing, Metrics.iconGap).opacity(0.7)
                    Name(text: t.name, strong: false)
                    Text(t.outcome()).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                    Spacer(minLength: 8)
                    Button(model.askStop == t.id ? "Remove it for good" : "Remove") { model.remove(t.id) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(model.askStop == t.id ? SessionState.needsYou.color : link).padding(.trailing, t.status == .cancelled ? 8 : 0).accessibilityLabel("Remove \(t.name)")
                    if t.status == .cancelled { Button("Undo") { model.mark(t, nil) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(link).accessibilityLabel("Undo for \(t.name)") }
                }
                .lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine).overlay(alignment: .top) { line }
            }
        }
    }

    private var line: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.5).padding(.leading, SubscriptionDetails.text) }
    private func button(_ text: String, main: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(main ? Color.black : Ink.strong).fixedSize()
                .padding(.horizontal, 12).frame(height: 24).background(Capsule().fill(Color.white.opacity(main ? 0.92 : 0.16))).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
