import SwiftUI

// Every list on the board has the same columns: an icon, the name, what it is about, and what counts on the right.
// The names of a page share one width, so everything after them starts at the same place.

enum Columns {
    static let gap: CGFloat = 12, tool: CGFloat = 14
    private static let font = NSFont.systemFont(ofSize: 13, weight: .semibold)
    /// As wide as the longest name, unless one is very long.
    static func width(_ names: [String], most: CGFloat = 150) -> CGFloat {
        let w = names.map { ($0 as NSString).size(withAttributes: [.font: font]).width.rounded(.up) + 1 }.max() ?? 0
        return w == 0 ? 0 : min(most, max(56, w))
    }
}

extension Columns {
    static func long(_ text: String, _ room: CGFloat) -> Bool { (text as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 12.5)]).width > room }
    /// What a session asks, when there is no room for all it says. Questions come last, so that is the part that would be cut off.
    static func question(_ text: String, _ room: CGFloat) -> String {
        guard text.hasSuffix("?"), long(text, room),
              let r = text.range(of: "[.!?:] +(?=\\S[^.!?]*\\?$)", options: .regularExpression) else { return text }
        return String(text[r.upperBound...])
    }
}

private struct NamesKey: EnvironmentKey { static let defaultValue: CGFloat = 0 }
extension EnvironmentValues {
    /// How wide the names of this page are. 0 where there is no list, such as in a note.
    var names: CGFloat { get { self[NamesKey.self] } set { self[NamesKey.self] = newValue } }
}

/// The name of a row, with the space after it.
struct Name: View {
    let text: String
    var strong = true
    @Environment(\.names) private var width
    var body: some View {
        Text(text).font(.system(size: 13, weight: strong ? .semibold : .medium)).foregroundStyle(strong ? Ink.strong : Ink.normal)
            .lineLimit(1).truncationMode(.middle).frame(width: width == 0 ? nil : width, alignment: .leading).padding(.trailing, width == 0 ? 7 : Columns.gap)
    }
}

extension Provider {
    /// What its logo is called. Antigravity has none of its own in the list, so it has the one of Google.
    var logo: String { self == .claude ? "claude" : self == .codex ? "openai" : "google" }
}

/// The logo of a tool in gray. The limits on top show which one is which.
struct ToolMark: View {
    let tool: Provider
    var size: CGFloat = 12, color = "9E9E9E"
    private static var made: [String: NSImage] = [:]
    static func image(_ p: Provider, _ color: String) -> NSImage? {
        if let i = made[p.logo + color] { return i }
        guard let l = Logos.all[p.logo], let i = NSImage(data: Logos.picture(l, color)) else { return nil }
        made[p.logo + color] = i
        return i
    }
    var body: some View {
        Group {
            if let i = Self.image(tool, color) { Image(nsImage: i).resizable().interpolation(.high).frame(width: size, height: size) }
            else { Text(tool.rawValue.prefix(1)).font(.system(size: size * 0.9, weight: .semibold, design: .rounded)).foregroundStyle(Ink.quiet) }
        }
        .frame(width: Columns.tool).help(tool.rawValue).accessibilityLabel(tool.rawValue)
    }
}

// MARK: Limits

extension Limits {
    /// The one thing to know about them: used up, running out before the reset, or too old to trust. Nothing when all is fine.
    func note(_ now: Date = Date()) -> (text: String, level: Int)? {
        let all = [fiveHour, weekly].compactMap { $0 }
        if let back = all.filter({ $0.left(now) == 0 }).compactMap(\.resets).max() { return ("back in \(longTime(back.timeIntervalSince(now)))", 2) }
        if now.timeIntervalSince(asOf) > 600 { return ("\(shortTime(now.timeIntervalSince(asOf))) old", 0) }
        return all.compactMap { $0.runsOut(now) }.min().map { ("out in \(longTime($0.timeIntervalSince(now)))", 1) }
    }
    /// The limit that has less left.
    func tighter(_ now: Date = Date()) -> Limit? { [fiveHour, weekly].compactMap { $0 }.min { $0.left(now) < $1.left(now) } }
    func isOld(_ now: Date = Date()) -> Bool { now.timeIntervalSince(asOf) > 600 }
}

extension Limit {
    func reset(_ now: Date = Date()) -> String {
        guard let r = resets else { return "unused" }
        return r > now ? longTime(r.timeIntervalSince(now)) : "now"
    }
}

/// A tile for each tool. With only one tool, each of its limits gets one.
struct LimitsCard: View {
    let limits: [Provider: Limits]
    static let line: CGFloat = 17, title: CGFloat = 19

    static func height(_ l: [Provider: Limits]) -> CGFloat {
        let other = l.values.contains { $0.otherInUse != nil }
        if l.isEmpty { return 0 }
        if l.count == 1 { return NumberTile.height * (other ? 2 : 1) + (other ? Metrics.gap : 0) }
        return 16 + title + line * (other ? 3 : 2)
    }

    var body: some View {
        let now = Date(), tools = Provider.allCases.filter { limits[$0] != nil }
        if tools.count == 1, let l = limits[tools[0]] {
            VStack(spacing: Metrics.gap) {
                pair(l, "", now)
                if let o = l.otherInUse { pair(o, ", Claude and GPT", now) }
            }
        } else {
            HStack(spacing: Metrics.gap) { ForEach(tools, id: \.self) { tile($0, limits[$0]!, now) } }
        }
    }

    private func color(_ level: Int) -> Color { level == 2 ? Ink.low : level == 1 ? SessionState.needsYou.color : Ink.quiet }
    private func back<V: View>(_ v: V) -> some View { v.background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card)).contentShape(Rectangle()) }

    private func tile(_ p: Provider, _ l: Limits, _ now: Date) -> some View {
        back(VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                ToolMark(tool: p, size: 11.5, color: "CCCCCC").accessibilityHidden(true)
                Text(p.rawValue).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.strong)
                Spacer(minLength: 4)
                if let n = l.note(now) { Text(n.text).font(.system(size: 11, weight: n.level == 0 ? .regular : .medium)).foregroundStyle(color(n.level)) }
            }
            .frame(height: Self.title, alignment: .top)
            LimitLine(name: "5h", limit: l.fiveHour, now: now); LimitLine(name: "Week", limit: l.weekly, now: now)
            if let o = l.otherInUse, let low = o.tighter(now) {
                HStack(spacing: 6) {
                    Text("Claude and GPT").font(.system(size: 11)).foregroundStyle(Ink.quiet); Spacer(minLength: 0)
                    LimitNumbers(limit: low, now: now)
                }
                .frame(height: Self.line).help([("5-hour", o.fiveHour), ("Weekly", o.weekly)].compactMap { n, l in l.map { "\(n) limit: \($0.left(now))% left, resets in \($0.reset(now))" } }.joined(separator: "\n"))
                .accessibilityElement(children: .combine)
            }
            Spacer(minLength: 0)
        }
        .monospacedDigit().lineLimit(1).opacity(l.isOld(now) ? 0.6 : 1).padding(.horizontal, 12).padding(.vertical, 8).frame(maxWidth: .infinity).frame(height: Self.height(limits)))
    }

    private func pair(_ l: Limits, _ whose: String, _ now: Date) -> some View {
        HStack(spacing: Metrics.gap) { wide("5-hour limit" + whose, l.fiveHour, l, now); wide("Weekly limit" + whose, l.weekly, l, now) }
    }
    private func wide(_ name: String, _ limit: Limit?, _ l: Limits, _ now: Date) -> some View {
        let left = limit?.left(now) ?? 0, out = limit?.runsOut(now).map { longTime($0.timeIntervalSince(now)) }
        return back(VStack(spacing: 2) {
            HStack(spacing: 6) {
                Text(name); Spacer(minLength: 4)
                if let limit { Text(out.map { "out in \($0)" } ?? (limit.resets == nil ? "unused" : "resets in \(limit.reset(now))")).foregroundStyle(out == nil ? Ink.quiet : color(1)) }
            }
            .font(.system(size: 10.5)).foregroundStyle(Ink.quiet)
            HStack(spacing: 12) {
                Text(limit == nil ? "No data" : "\(left)%").font(.system(size: 16, weight: .semibold)).foregroundStyle(limit != nil && left < 15 ? Ink.low : Ink.strong)
                if limit != nil { Bar(part: Double(left) / 100, color: Ink.limit(left)) } else { Spacer() }
            }
            .frame(height: 20)
        }
        .monospacedDigit().lineLimit(1).opacity(l.isOld(now) ? 0.6 : 1).padding(.horizontal, 12).frame(height: NumberTile.height))
        .help((out.map { "May run out in \($0). Resets in \(limit!.reset(now))." } ?? "") + (l.isOld(now) ? "\nFrom \(shortTime(now.timeIntervalSince(l.asOf))) ago" : ""))
        .accessibilityElement(children: .combine)
    }
}

/// What is left, and when it is full again.
struct LimitNumbers: View {
    let limit: Limit, now: Date
    static let percent: CGFloat = 38, reset: CGFloat = 49      // room for "100%" and "23h 59m"
    var body: some View {
        let left = limit.left(now)
        Text("\(left)%").font(.system(size: 12, weight: .semibold)).foregroundStyle(left < 15 ? Ink.low : Ink.strong).fixedSize().frame(width: Self.percent, alignment: .trailing)
        Text(limit.reset(now)).font(.system(size: 11)).foregroundStyle(Ink.quiet).fixedSize().frame(width: Self.reset, alignment: .trailing)
    }
}

/// "Week", a bar, what is left, and when it is full again.
struct LimitLine: View {
    let name: String, limit: Limit?, now: Date
    var body: some View {
        let left = limit?.left(now) ?? 0
        HStack(spacing: 6) {
            Text(name).font(.system(size: 11)).foregroundStyle(Ink.quiet).frame(width: 29, alignment: .leading)
            if let limit {
                Bar(part: Double(left) / 100, color: Ink.limit(left))
                LimitNumbers(limit: limit, now: now)
            } else { Text("no data").font(.system(size: 11)).foregroundStyle(Ink.quiet); Spacer() }
        }
        .frame(height: LimitsCard.line).help(limit.map { l in (l.runsOut(now).map { "May run out in \(longTime($0.timeIntervalSince(now))). " } ?? "") + "Resets in \(l.reset(now))" } ?? "")
        .accessibilityElement(children: .ignore).accessibilityLabel(limit.map { "\(name == "5h" ? "5-hour" : "Weekly") limit, \(left)% left, resets in \($0.reset(now))" } ?? "\(name) limit, no data")
    }
}
