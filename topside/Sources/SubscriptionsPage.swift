import SwiftUI

// The Subscriptions page: trials that need a decision, other trials, what is paid for, and what was cancelled.

struct SubscriptionsPlan {
    static let done = "t:finished", tile = NumberTile.height, chips: CGFloat = 32, line: CGFloat = 20, buttons: CGFloat = 40, empty: CGFloat = 104
    let broken: Bool, opened: Set<String>, needsLogin: Bool, writing: Bool
    private let all: [Subscription], form: SubscriptionForm
    let kinds: [SubscriptionForm.Kind], kind: SubscriptionForm.Kind?     // the filters, and the one that is on
    let categories: [Category], category: Category?                       // the ones inside that filter
    let known: [String]             // projects to suggest: ones in the list first, then ones with a session
    let decide: [Subscription], trials: [Subscription], active: [Subscription], free: [Subscription], cancelled: [Subscription]
    let bill: CloudBill?, billOff: Bool, billProblem: String?, readingBill: Bool
    private let cloud: String?      // the entry the bill belongs to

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
    /// What Google charged, above the other details.
    func spending(_ t: Subscription, now: Date = Date()) -> [(String, String)] {
        guard isCloud(t) else { return [] }
        guard let b = bill else { return showsSteps ? [] : [("Spending", readingBill ? "Asking Google" : billProblem ?? "Not shown yet")] }
        let p = b.projects(now), more = p.count - 3
        return [("This month", "\(cents(b.used(now), b.currency)) used, \(cents(b.toPay(now), b.currency)) to pay after credits"),
                ("Used by", p.prefix(3).map { "\($0.name) \(cents($0.used, b.currency))" }.joined(separator: ", ") + (more > 0 ? " and \(more) more" : "")),
                ("Updated", readingBill ? "Asking Google" : billProblem ?? "Google's numbers go up to \(shortTime(max(0, now.timeIntervalSince(b.upTo)))) ago")].filter { !$0.1.isEmpty }
    }
    func lines(_ t: Subscription) -> [(String, String)] { spending(t) + Self.details(t) }
    static func details(_ t: Subscription) -> [(String, String)] {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "EEEE d MMMM"
        let yearly = t.status == .active && t.every != "year" ? t.monthly.map { money(($0 * 1200).rounded() / 100, t.currency) } : nil
        return [("Cancel by", t.status == .trial && t.charges ? t.cancelBy.map(f.string) ?? "" : ""), ("Renews", t.nextRenewal().map(f.string) ?? ""), ("Per year", yearly ?? ""),
                ("Category", t.category?.rawValue ?? ""), ("Projects", t.projects.joined(separator: ", ")), ("Account", t.account), ("Card", t.card), ("UPI", t.upi), ("Note", t.note)].filter { !$0.1.isEmpty }
    }
    func height(_ t: Subscription) -> CGFloat { Metrics.row + (opened.contains(t.id) ? CGFloat(lines(t).count + (isCloud(t) && showsSteps ? BillReader.steps.count + 1 : 0)) * Self.line + Self.buttons : 0) }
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
                    Header(text: g.name, color: soon ? SessionState.needsYou.color : Ink.quiet)
                    card(soon ? Ink.alert : Ink.card) { ForEach(Array(g.list.enumerated()), id: \.element.id) { i, t in row(t, soon: soon).overlay(alignment: .top) { if i > 0 { divider } }.id(t.id) } }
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

    private func tile(_ name: String, _ value: String, _ detail: String) -> some View { NumberTile(name: name, value: Text(value), detail: detail) }

    private func row(_ t: Subscription, soon: Bool) -> some View {
        let open = plan.opened.contains(t.id), urgent = t.status == .active ? ChargeAlert.stage(t) != nil : soon && (t.daysLeft() ?? 0) <= 1
        let bill = plan.bill(t), charging = bill?.charges() ?? false || bill.flatMap { t.creditPart($0) } ?? 0 >= 0.8
        let safe = t.isFree || t.status == .trial && !t.charges, missing = t.status == .active && !t.isFree && t.cost == nil
        return VStack(spacing: 0) {
            Hover(picked: model.selected == t.id, action: { model.toggle(t.id) }) {
                HStack(spacing: Metrics.iconGap) {
                    chevron(open)
                    VStack(spacing: 2.5) {
                        HStack(alignment: .firstTextBaseline, spacing: 7) {
                            Text(t.name).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong).layoutPriority(1)
                            Text(t.plan).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                            Spacer(minLength: 8)
                            Text(t.countdown()).font(.system(size: 12, weight: .semibold)).foregroundStyle(urgent ? SessionState.needsYou.color : soon ? Ink.strong : Ink.normal).fixedSize()
                        }
                        HStack(spacing: 0) { Text(bill.map { t.spending($0) } ?? t.outcome()).font(.system(size: 12)).foregroundStyle(charging ? SessionState.needsYou.color : safe ? Ink.good : missing ? SessionState.needsYou.color : soon ? Ink.normal : Ink.quiet).layoutPriority(1)
                            Spacer(minLength: 16)
                            if !open { Text(ProjectNames.short(t.projects)).font(.system(size: 11.5)).foregroundStyle(Ink.quiet) }
                        }
                    }
                }
                .lineLimit(1).monospacedDigit().padding(.horizontal, 12).frame(height: Metrics.row)
            }
            if open {
                if plan.isCloud(t), plan.showsSteps { steps }
                ForEach(plan.lines(t), id: \.0) { name, value in
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(name).foregroundStyle(Ink.quiet).frame(width: 72, alignment: .leading)
                        Text(value).foregroundStyle(Ink.normal).textSelection(.enabled).help(value)
                        Spacer(minLength: 0)
                    }
                    .font(.system(size: 12)).lineLimit(1).padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: SubscriptionsPlan.line)
                }
                HStack(spacing: 8) {
                    if let u = t.page { button(t.status == .active ? "Open billing page" : "Open cancel page", main: true) { model.openPage(u) } }
                    button("I cancelled it") { model.mark(t, .cancelled) }
                    if t.status == .trial { button("Keep it") { model.mark(t, .active) } }
                    else if let e = t.trialEnds, days(from: Date(), to: e) >= 0 { button("Not decided yet") { model.mark(t, .trial) } }
                    if plan.isCloud(t), plan.showsSteps { button("Open Google's page", main: t.page == nil) { model.openPage(BillReader.page) } }
                    if plan.isCloud(t) { button(plan.readingBill ? "Checking" : plan.billOff ? "Check again" : plan.bill == nil ? "Show spending" : "Refresh") { model.readBill() }.disabled(plan.readingBill).opacity(plan.readingBill ? 0.5 : 1) }
                    button("Edit") { model.openForm(t) }
                    Spacer(minLength: 0)
                }
                .padding(.leading, Metrics.text).frame(height: SubscriptionsPlan.buttons, alignment: .center)
            }
        }
    }

    /// Google only tells what was spent through an export, which has to be turned on by hand.
    private var steps: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(plan.billProblem ?? "Google shares spending through an export, which is off. To turn it on:").foregroundStyle(Ink.strong).frame(height: SubscriptionsPlan.line)
            ForEach(Array(BillReader.steps.enumerated()), id: \.offset) { i, s in
                HStack(spacing: 8) { Text("\(i + 1)").fontWeight(.semibold).foregroundStyle(Ink.quiet).frame(width: 12); Text(s).foregroundStyle(Ink.normal); Spacer(minLength: 0) }.frame(height: SubscriptionsPlan.line)
            }
        }
        .font(.system(size: 12)).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, Metrics.text).padding(.trailing, 12)
    }

    @ViewBuilder private var cancelled: some View {
        Hover(picked: model.selected == SubscriptionsPlan.done, action: { model.toggle(SubscriptionsPlan.done) }) {
            HStack(spacing: Metrics.iconGap) {
                chevron(plan.showsCancelled)
                Text("\(plan.cancelled.count) cancelled or ended").foregroundStyle(Ink.normal)
                Spacer(minLength: 8)
            }
            .font(.system(size: 12.5)).lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
        }
        .id(SubscriptionsPlan.done)
        if plan.showsCancelled {
            ForEach(plan.cancelled) { t in
                HStack(spacing: 7) {
                    Text(t.name).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.normal).layoutPriority(1)
                    Text(t.outcome()).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                    Spacer(minLength: 8)
                    Button(model.askStop == t.id ? "Remove it for good" : "Remove") { model.remove(t.id) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(model.askStop == t.id ? SessionState.needsYou.color : link).padding(.trailing, t.status == .cancelled ? 8 : 0).accessibilityLabel("Remove \(t.name)")
                    if t.status == .cancelled { Button("Undo") { model.mark(t, nil) }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(link).accessibilityLabel("Undo for \(t.name)") }
                }
                .lineLimit(1).padding(.leading, Metrics.text).padding(.trailing, 12).frame(height: Metrics.oneLine).overlay(alignment: .top) { divider }
            }
        }
    }

    private func button(_ text: String, main: Bool = false, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(main ? Color.black : Ink.strong).fixedSize()
                .padding(.horizontal, 12).frame(height: 24).background(Capsule().fill(Color.white.opacity(main ? 0.92 : 0.16))).contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }
}
