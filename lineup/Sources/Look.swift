import SwiftUI

/// Green is fine or done, orange and red want attention, blue can be clicked or is working, the rest is gray.
enum Ink {
    static let strong = Color.white
    static let normal = Color(white: 0.80)
    static let quiet = Color(white: 0.62)
    static let card = Color(white: 0.105)
    static let alert = Color(red: 0.17, green: 0.13, blue: 0.08)
    static let good = Color(red: 0.42, green: 0.85, blue: 0.58)
    static let needs = Color(red: 1.0, green: 0.68, blue: 0.30)
    static let link = Color(red: 0.45, green: 0.72, blue: 1.0)
    static let low = Color(red: 1.0, green: 0.42, blue: 0.40)
}

enum Metrics {
    static let width: CGFloat = 540, side: CGFloat = 14, gap: CGFloat = 8
    static let header: CGFloat = 26, row: CGFloat = 50, oneLine: CGFloat = 34
    static let iconGap: CGFloat = 10, text: CGFloat = 38     // where text starts, after the icon
    static var maxPage: CGFloat = 560                        // set from the screen height
}

func card<C: View>(_ fill: Color = Ink.card, @ViewBuilder _ content: () -> C) -> some View {
    VStack(spacing: 0, content: content).frame(maxWidth: .infinity).background(fill).clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
}
var divider: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, Metrics.text) }

struct Header<T: View>: View {
    let text: String
    var color = Ink.quiet
    @ViewBuilder var trailing: () -> T
    var body: some View {
        HStack {
            Text(text).font(.system(size: 11, weight: .semibold)).foregroundStyle(color)
            Spacer()
            trailing()
        }
        .padding(.horizontal, 12).frame(height: Metrics.header).padding(.top, 8)      // nearer to its own card than to the one before
    }
}
extension Header where T == EmptyView { init(text: String, color: Color = Ink.quiet) { self.init(text: text, color: color) { EmptyView() } } }

/// A small round button. The main one is white.
struct Pill: View {
    enum Look { case main, plain, bad }
    let text: String
    var icon: String?
    var look = Look.plain
    var focused = false
    let action: () -> Void
    @State private var on = false
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 9.5, weight: .bold)) }
                Text(text).font(.system(size: 12, weight: .semibold))
            }
            .lineLimit(1).fixedSize()
            .foregroundStyle(look == .main ? Color.black : Ink.strong).padding(.horizontal, 12).frame(height: 24)
            .background(Capsule().fill(Color.white.opacity(look == .main ? on ? 1 : 0.92 : on ? 0.22 : 0.15))).contentShape(Capsule())
        }
        .buttonStyle(.plain).onHover { on = $0 }.focusRing(focused, radius: 12)
    }
}

struct IconButton: View {
    let icon: String, name: String
    var focused = false
    let action: () -> Void
    @State private var on = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 12, weight: .semibold)).foregroundStyle(on ? Ink.strong : Ink.quiet)
                .frame(width: 26, height: 24).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(on ? 0.1 : 0))).contentShape(Rectangle())
        }
        .buttonStyle(.plain).onHover { on = $0 }.help(name).accessibilityLabel(name).focusRing(focused, radius: 7)
    }
}

/// Blue words that can be clicked.
struct LinkText: View {
    let text: String
    var focused = false
    let action: () -> Void
    var body: some View {
        Button(action: action) { Text(text).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Ink.link).fixedSize().contentShape(Rectangle()) }
            .buttonStyle(.plain).focusRing(focused, radius: 4, out: 3)
    }
}

/// Two words to choose from.
struct Choice<T: Hashable>: View {
    let items: [(T, String)], chosen: T
    var focused = false
    let choose: (T) -> Void
    var body: some View {
        HStack(spacing: 0) {
            ForEach(items, id: \.0) { v, name in
                Button { choose(v) } label: {
                    Text(name).font(.system(size: 11.5, weight: v == chosen ? .semibold : .regular)).foregroundStyle(v == chosen ? Ink.strong : Ink.quiet)
                        .padding(.horizontal, 10).frame(height: 24).background(Capsule().fill(Color.white.opacity(v == chosen ? 0.16 : 0))).contentShape(Capsule())
                }
                .buttonStyle(.plain).accessibilityAddTraits(v == chosen ? .isSelected : [])
            }
        }
        .fixedSize().background(Capsule().fill(Color.white.opacity(0.06))).focusRing(focused, radius: 12)
    }
}

/// A row that lights up under the pointer.
struct Hover<C: View>: View {
    var picked = false      // with the arrow keys
    var changed: (Bool) -> Void = { _ in }
    let action: () -> Void
    @ViewBuilder let content: () -> C
    @State private var on = false
    var body: some View {
        content().frame(maxWidth: .infinity).background(Color.white.opacity(picked ? 0.14 : on ? 0.05 : 0)).contentShape(Rectangle())
            .onTapGesture(perform: action).onHover { on = $0; changed($0) }.accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
}

extension View {
    func focusRing(_ on: Bool, radius: CGFloat, out: CGFloat = 0) -> some View {
        overlay(RoundedRectangle(cornerRadius: radius, style: .continuous).stroke(Ink.link, lineWidth: 1.6).padding(-1.5 - out).opacity(on ? 1 : 0))
    }
}

extension View {
    /// Tells how tall this is, now and whenever it changes.
    func measured(_ f: @escaping (CGFloat) -> Void) -> some View { onGeometryChange(for: CGFloat.self, of: { $0.size.height }, action: f) }
}
