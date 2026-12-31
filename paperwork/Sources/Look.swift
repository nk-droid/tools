import SwiftUI

/// Green is fine or done, orange and red want attention, blue can be clicked or is working, the rest is gray.
enum Ink {
    static let strong = Color.white
    static let normal = Color(white: 0.80)
    static let quiet = Color(white: 0.60)
    static let back = Color(white: 0.075)
    static let side = Color(white: 0.055)
    static let card = Color(white: 0.125)
    static let good = Color(red: 0.42, green: 0.85, blue: 0.58)
    static let needs = Color(red: 1.0, green: 0.68, blue: 0.30)
    static let link = Color(red: 0.45, green: 0.72, blue: 1.0)
    static let low = Color(red: 1.0, green: 0.42, blue: 0.40)
    static let line = Color.white.opacity(0.07)
}

struct Card<C: View>: View {
    var fill = Ink.card
    @ViewBuilder let content: () -> C
    var body: some View { VStack(spacing: 0, content: content).frame(maxWidth: .infinity).background(fill).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous)) }
}
struct Line: View { var inset: CGFloat = 14; var body: some View { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, inset) } }

struct Heading<T: View>: View {
    let text: String
    var note = "", color = Ink.quiet
    @ViewBuilder var trailing: () -> T
    var body: some View {
        HStack(spacing: 8) {
            Text(text).font(.system(size: 12, weight: .semibold)).foregroundStyle(color)
            if !note.isEmpty { Text(note).font(.system(size: 12)).foregroundStyle(Ink.quiet) }
            Spacer()
            trailing()
        }.padding(.horizontal, 4).frame(height: 24)
    }
}
extension Heading where T == EmptyView { init(text: String, note: String = "", color: Color = Ink.quiet) { self.init(text: text, note: note, color: color) { EmptyView() } } }

/// A round button. The main one is white.
struct Pill: View {
    enum Look { case main, plain, quiet }
    let text: String
    var icon: String?
    var look = Look.plain
    var large = false
    let action: () -> Void
    @State private var on = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: large ? 11 : 10, weight: .bold)) }
                Text(text).font(.system(size: large ? 13 : 12, weight: .semibold))
            }
            .lineLimit(1).fixedSize().foregroundStyle(look == .main ? Color.black : Ink.strong).padding(.horizontal, large ? 16 : 12).frame(height: large ? 32 : 25)
            .background(Capsule().fill(Color.white.opacity(look == .main ? on ? 1 : 0.92 : look == .quiet ? on ? 0.1 : 0 : on ? 0.2 : 0.12))).contentShape(Capsule())
        }.buttonStyle(.plain).onHover { on = $0 }.opacity(enabled ? 1 : 0.4)
    }
}

struct IconButton: View {
    let icon: String, name: String
    var color = Ink.quiet
    let action: () -> Void
    @State private var on = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .medium)).foregroundStyle(on ? Ink.strong : color)
                .frame(width: 26, height: 26).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(on ? 0.1 : 0))).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { on = $0 }.help(name).accessibilityLabel(name)
    }
}

struct LinkText: View {
    let text: String
    var color = Ink.link
    let action: () -> Void
    @State private var on = false
    var body: some View {
        Button(action: action) { Text(text).font(.system(size: 12, weight: .medium)).foregroundStyle(color).underline(on).fixedSize().contentShape(Rectangle()) }.buttonStyle(.plain).onHover { on = $0 }
    }
}

struct Chip: View {
    let text: String
    var icon: String?
    var color = Ink.quiet
    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).font(.system(size: 9, weight: .bold)) }
            Text(text).font(.system(size: 11, weight: .semibold))
        }.foregroundStyle(color).padding(.horizontal, 8).frame(height: 20).background(Capsule().fill(color.opacity(0.14))).fixedSize()
    }
}

/// A chip that can be clicked.
struct ChipButton: View {
    let text: String
    var icon: String? = "plus"
    let action: () -> Void
    @State private var on = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 8.5, weight: .bold)).foregroundStyle(Ink.link) }
                Text(text).font(.system(size: 11.5)).lineLimit(1).truncationMode(.middle)
            }.foregroundStyle(on ? Ink.strong : Ink.normal).padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(Color.white.opacity(on ? 0.14 : 0.07))).contentShape(Capsule())
        }.buttonStyle(.plain).onHover { on = $0 }.help(text)
    }
}

/// Text that can be typed into, with a box that shows when the pointer is over it.
struct Box: ViewModifier {
    var wrong = false, always = false, height: CGFloat = 28
    @State private var on = false
    @FocusState private var typing: Bool
    func body(content: Content) -> some View {
        content.focused($typing).textFieldStyle(.plain).padding(.horizontal, 8).frame(height: height)
            .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(typing ? 0.1 : on || always ? 0.06 : 0)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(wrong ? Ink.needs : typing ? Ink.link.opacity(0.8) : .clear, lineWidth: 1)).onHover { on = $0 }
    }
}
extension View { func box(wrong: Bool = false, always: Bool = false, height: CGFloat = 28) -> some View { modifier(Box(wrong: wrong, always: always, height: height)) } }

/// One fact with its name above it.
struct Tile<C: View>: View {
    let name: String
    @ViewBuilder let content: () -> C
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet)
            content().frame(height: 26)
        }.padding(.horizontal, 14).padding(.vertical, 9).frame(maxWidth: .infinity, alignment: .leading).background(Ink.card).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Puts things next to each other and goes on below when there is no more room.
struct Flow: Layout {
    var gap: CGFloat = 6, rows = Int.max
    var atEnd = false                       // against the right side
    private func place(_ width: CGFloat, _ s: Subviews) -> ([CGRect?], CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, high: CGFloat = 0, row = 1, out: [CGRect?] = []
        for v in s {
            var z = v.sizeThatFits(.unspecified); z.width = min(z.width, width)
            if x > 0, x + z.width > width { x = 0; y += high + gap; high = 0; row += 1 }
            if row > rows { out.append(nil); continue }
            out.append(CGRect(x: x, y: y, width: z.width, height: z.height)); x += z.width + gap; high = max(high, z.height)
        }
        if atEnd { let ends = Dictionary(grouping: out.compactMap { $0 }, by: \.minY).mapValues { $0.map(\.maxX).max()! }; out = out.map { r in r.map { $0.offsetBy(dx: width - ends[$0.minY]!, dy: 0) } } }
        return (out, out.compactMap { $0?.maxY }.max() ?? 0)
    }
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { let w = proposal.width ?? 500; return CGSize(width: w, height: place(w, subviews).1) }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (v, r) in zip(subviews, place(b.width, subviews).0) {
            if let r { v.place(at: CGPoint(x: b.minX + r.minX, y: b.minY + r.minY), proposal: ProposedViewSize(r.size)) } else { v.place(at: CGPoint(x: -9999, y: -9999), proposal: .zero) }
        }
    }
}

struct Progress: View {
    let part: Double, color: Color
    var body: some View { GeometryReader { g in Capsule().fill(Color.white.opacity(0.1)).overlay(alignment: .leading) { Capsule().fill(color).frame(width: max(4, g.size.width * min(1, part))) } }.frame(height: 5) }
}

/// Tells how far down the mouse was dragged from here.
struct DragHandle: NSViewRepresentable {
    let moved: (CGFloat) -> Void, ended: () -> Void
    final class Handle: NSView {
        var moved: (CGFloat) -> Void = { _ in }, ended: () -> Void = {}
        private var from: CGFloat = 0, going = false
        override func mouseDown(with e: NSEvent) { from = e.locationInWindow.y; going = false }
        override func mouseDragged(with e: NSEvent) { let y = from - e.locationInWindow.y; if going || abs(y) > 3 { going = true; moved(y) } }
        override func mouseUp(with e: NSEvent) { if going { ended() }; going = false }
        override func resetCursorRects() { addCursorRect(bounds, cursor: .openHand) }
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override var mouseDownCanMoveWindow: Bool { false }
    }
    func makeNSView(context: Context) -> Handle { Handle() }
    func updateNSView(_ v: Handle, context: Context) { v.moved = moved; v.ended = ended }
}

/// A time of the day, in half hours.
struct TimePick: View {
    let minutes: Int, name: String
    let set: (Int) -> Void
    var body: some View {
        // From 5 in the morning on, so the evening isn't far down.
        Menu(Clock.text(minutes)) { Picker("", selection: Binding(get: { minutes }, set: set)) { ForEach((10..<58).map { $0 * 30 % 1440 }, id: \.self) { Text(Clock.text($0)).tag($0) } }.pickerStyle(.inline).labelsHidden() }
            .menuStyle(.borderlessButton).fixedSize().font(.system(size: 13)).padding(.horizontal, 10).frame(height: 28).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.07))).accessibilityLabel(name)
    }
}
