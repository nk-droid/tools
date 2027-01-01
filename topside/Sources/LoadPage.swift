import SwiftUI

// The tiles for CPU, GPU and memory on the System page, and the card with the apps that use them.

/// The last two minutes, the newest on the right. The top is always 100%.
struct LoadGraph: View {
    let values: [Double], color: Color
    var body: some View {
        GeometryReader { g in
            let step = g.size.width / CGFloat(Load.kept - 1), from = g.size.width - step * CGFloat(values.count - 1)
            let points = values.enumerated().map { CGPoint(x: from + CGFloat($0) * step, y: (g.size.height - 1.5) * (1 - $1 / 100) + 0.75) }
            if let first = points.first, let last = points.last, points.count > 1 {
                Path { p in p.move(to: CGPoint(x: first.x, y: g.size.height)); points.forEach { p.addLine(to: $0) }; p.addLine(to: CGPoint(x: last.x, y: g.size.height)) }.fill(color.opacity(0.18))
                Path { p in p.addLines(points) }.stroke(color, style: StrokeStyle(lineWidth: 1.2, lineJoin: .round))
            }
        }
        .frame(height: 20)
    }
}

struct LoadTile: View {
    let kind: LoadKind, load: Load, open: Bool, picked: Bool, action: () -> Void
    @State private var hover = false

    var body: some View {
        let t = load.words(kind), color = t.level == 2 ? Ink.low : t.level == 1 ? SessionState.needsYou.color : nil
        Button(action: action) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 2) {
                    Text(kind.rawValue)
                    Spacer(minLength: 4)
                    Text(t.corner).monospacedDigit()
                    chevron(open).scaleEffect(0.85).frame(width: 12)
                }
                .font(.system(size: 10.5)).foregroundStyle(Ink.quiet)
                HStack(spacing: 5) {
                    Text(t.value).font(.system(size: 16, weight: .semibold)).foregroundStyle(color ?? Ink.strong).monospacedDigit().fixedSize()
                    Spacer(minLength: 4)
                    switch kind {
                    case .cpu: LoadGraph(values: load.cpu, color: color ?? Ink.bar).frame(width: 72)
                    case .gpu: LoadGraph(values: load.gpu, color: color ?? Ink.bar).frame(width: 72)
                    case .memory: if let m = load.memory { Bar(part: m.used / m.total, color: color ?? Ink.bar).frame(width: 72) }
                    }
                }
                .frame(height: 20)
            }
            .lineLimit(1).padding(.leading, 12).padding(.trailing, 10).frame(height: NumberTile.height)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.white.opacity(picked ? 0.14 : hover || open ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { hover = $0 }
        .accessibilityLabel("\(kind.rawValue) \(t.value) \(t.corner)").accessibilityHint(open ? "Hides the details" : "Shows the details")
    }
}

/// One line about it, and the apps that use the most.
struct LoadCard: View {
    static let row: CGFloat = 26
    let kind: LoadKind, facts: [String], apps: [AppUse]?, openMonitor: () -> Void

    static func height(_ k: LoadKind, _ apps: [AppUse]?) -> CGFloat { Metrics.oneLine + rows(k, apps) * row + 8 }
    private static func rows(_ k: LoadKind, _ apps: [AppUse]?) -> CGFloat { CGFloat(apps.map { max(1, $0.count) } ?? (k == .gpu ? 3 : AppReader.most)) }

    var body: some View {
        card {
            HStack(spacing: 8) {
                Text(facts.joined(separator: ", ")).foregroundStyle(Ink.quiet).help(facts.joined(separator: "\n"))
                Spacer(minLength: 8)
                Button("Activity Monitor", action: openMonitor).buttonStyle(.plain).fontWeight(.medium).foregroundStyle(link).fixedSize()
            }
            .font(.system(size: 11.5)).monospacedDigit().lineLimit(1).padding(.horizontal, 12).frame(height: Metrics.oneLine)
            VStack(spacing: 0) {
                if let apps, !apps.isEmpty {
                    ForEach(apps) { a in
                        HStack(spacing: 8) {
                            Text(a.name).foregroundStyle(Ink.normal).layoutPriority(1)
                            Text(a.detail).font(.system(size: 11)).foregroundStyle(Ink.quiet)
                            Spacer(minLength: 8)
                            Text(kind == .memory ? memoryText(a.amount) : shareText(a.amount)).foregroundStyle(Ink.normal).monospacedDigit().fixedSize()
                        }
                        .font(.system(size: 12)).lineLimit(1).truncationMode(.middle).padding(.horizontal, 12).frame(height: Self.row).accessibilityElement(children: .combine)
                    }
                    Spacer(minLength: 0)
                } else { Text(apps == nil ? "Looking at your apps" : "No apps to show").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, maxHeight: .infinity) }
            }
            .frame(height: Self.rows(kind, apps) * Self.row + 8, alignment: .top)
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 0.5).padding(.leading, 12) }
        }
    }
}
