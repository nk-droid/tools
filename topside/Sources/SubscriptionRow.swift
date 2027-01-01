import SwiftUI

// One entry on the Subscriptions page: a row with its logo and price, and the details under it when it is open.

/// The logo of a service, or the first letter of its name.
struct LogoTile: View {
    let name: String
    var size: CGFloat = 28
    private static var made: [String: NSImage] = [:]
    private static func image(_ name: String) -> NSImage? {
        if let i = made[name] { return i }
        guard let l = Logos.find(name), let i = NSImage(data: Logos.picture(l)) else { return nil }
        made[name] = i
        return i
    }
    var body: some View {
        RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(Color.white.opacity(0.09)).frame(width: size, height: size).overlay {
            if let i = Self.image(name) { Image(nsImage: i).resizable().interpolation(.high).frame(width: size * 0.58, height: size * 0.58) }
            else { Text(Logos.letter(name)).font(.system(size: size * 0.46, weight: .semibold, design: .rounded)).foregroundStyle(Ink.normal) }
        }
        .accessibilityHidden(true)
    }
}

/// What an open entry shows, and how tall that is.
struct SubscriptionDetails {
    static let text: CGFloat = 46, pad: CGFloat = 5, bar: CGFloat = 38, cell: CGFloat = 38, line: CGFloat = 20, buttons: CGFloat = 42
    /// How far along something is: a paid period or a credit.
    struct Progress { let part: Double, left: String, right: String, warn: Bool }
    struct Fact { let name: String, value: String }
    let progress: Progress?, facts: [Fact], wide: [Fact], steps: [String]
    /// Side by side. Four short ones still fit in one row.
    private var across: Int { facts.count == 4 && facts.allSatisfy { $0.value.count <= 18 } ? 4 : 3 }

    init(_ t: Subscription, bill: CloudBill?, problem: String?, isCloud: Bool, steps: [String], reading: Bool, now: Date = Date()) {
        func date(_ d: Date, _ format: String) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = format + (abs(days(from: now, to: d)) > 300 ? " yyyy" : ""); return f.string(from: d) }
        var l: [Fact] = [], long: [Fact] = [], bar: Progress?
        func add(_ name: String, _ value: String) { if !value.isEmpty { if value.count > 30 { long.append(Fact(name: name, value: value)) } else { l.append(Fact(name: name, value: value)) } } }
        if isCloud, let b = bill {
            if let c = t.credit, let part = t.creditPart(b), let used = b.creditUsed(c.currency) {
                bar = Progress(part: part, left: "\(money(used.rounded(), c.currency)) of the credit used", right: "\(money(max(0, c.amount - used).rounded(), c.currency)) left", warn: part >= 0.8)
            }
            add("Used this month", cents(b.used(now), b.currency)); add("To pay after credits", cents(b.toPay(now), b.currency))
            add("Google's numbers", reading ? "Asking Google" : problem ?? "up to \(shortTime(max(0, now.timeIntervalSince(b.upTo)))) ago")
            let p = b.projects(now), more = p.count - 3
            if !p.isEmpty { long.append(Fact(name: "Used by", value: p.prefix(3).map { "\($0.name) \(cents($0.used, b.currency))" }.joined(separator: ", ") + (more > 0 ? " and \(more) more" : ""))) }
        } else if isCloud, steps.isEmpty { add("Spending", reading ? "Asking Google" : problem ?? "Not shown yet") }
        if let p = t.period(now), bar == nil {
            bar = Progress(part: p.passed, left: date(p.from, "d MMM"), right: date(p.to, "EEEE d MMMM"), warn: ChargeAlert.stage(t, now) != nil)
        } else if let n = t.nextRenewal(now) { add("Renews", date(n, "EEE d MMMM")) }
        if t.status == .trial, t.charges { add("Cancel by", t.cancelBy.map { date($0, "EEEE d MMMM") } ?? "") }
        if t.status == .active, t.every != "year", let m = t.monthly { add("Per year", money((m * 1200).rounded() / 100, t.currency)) }
        if t.status == .active, t.every == "year", let m = t.monthly { add("Per month", money((m * 100).rounded() / 100, t.currency)) }
        add("Account", t.account); add("Card", t.card.count == 4 && t.card.allSatisfy(\.isNumber) ? "ending \(t.card)" : t.card); add("UPI", t.upi); add("Projects", t.projects.joined(separator: ", ")); add("Category", t.category?.rawValue ?? "")
        if !t.note.isEmpty { long.append(Fact(name: "Note", value: t.note)) }
        progress = bar; facts = l; wide = long; self.steps = steps
    }
    private var rows: Int { (facts.count + across - 1) / across + wide.count }
    var boxHeight: CGFloat { let h = (progress == nil ? 0 : Self.bar) + CGFloat(rows) * Self.cell + CGFloat(steps.count) * Self.line + (steps.isEmpty ? 0 : 8); return h == 0 ? 0 : h + Self.pad * 2 }
    var height: CGFloat { boxHeight + Self.buttons }

    @ViewBuilder var view: some View {
        if boxHeight > 0 {
            VStack(alignment: .leading, spacing: 0) {
                if let p = progress { bar(p).frame(height: Self.bar) }
                if !steps.isEmpty { list.frame(height: CGFloat(steps.count) * Self.line + 8) }
                ForEach(Array(stride(from: 0, to: facts.count, by: across)), id: \.self) { i in
                    HStack(spacing: 12) { ForEach(0..<across, id: \.self) { n in if i + n < facts.count { cell(facts[i + n]) } else { Color.clear.frame(maxWidth: .infinity) } } }.frame(height: Self.cell)
                }
                ForEach(wide, id: \.name) { cell($0).frame(height: Self.cell) }
            }
            .padding(.vertical, Self.pad).padding(.horizontal, 12).frame(height: boxHeight)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white.opacity(0.05)))
            .padding(.leading, Self.text).padding(.trailing, 12)
        }
    }
    private func bar(_ p: Progress) -> some View {
        VStack(spacing: 6) {
            Bar(part: p.part, color: p.warn ? SessionState.needsYou.color : Ink.bar)
            HStack { Text(p.left).foregroundStyle(Ink.quiet); Spacer(minLength: 8); Text(p.right).foregroundStyle(Ink.normal) }.font(.system(size: 11.5)).monospacedDigit().lineLimit(1)
        }
    }
    private func cell(_ f: Fact) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(f.name).font(.system(size: 10.5)).foregroundStyle(Ink.quiet)
            Text(f.value).font(.system(size: 12, weight: .medium)).foregroundStyle(Color(white: 0.92)).monospacedDigit().textSelection(.enabled).help(f.value)
        }
        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
    /// What has to be done once, after a line that says why.
    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                HStack(spacing: 8) {
                    if i > 0 { Text("\(i)").fontWeight(.semibold).foregroundStyle(Ink.quiet).frame(width: 12) }
                    Text(s).foregroundStyle(i == 0 ? Ink.strong : Ink.normal)
                }
                .frame(height: Self.line)
            }
        }
        .font(.system(size: 12)).lineLimit(1)
    }
}
