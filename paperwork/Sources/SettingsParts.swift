import SwiftUI

// What the settings are made of. A name on the left, what changes it on the right, and no sentences: those are behind the small "i".

func section<C: View>(_ name: String, note: String = "", @ViewBuilder _ content: @escaping () -> C) -> some View { section(name, note: note, content) { EmptyView() } }
func section<C: View, T: View>(_ name: String, note: String = "", @ViewBuilder _ content: @escaping () -> C, @ViewBuilder trailing: @escaping () -> T) -> some View {
    VStack(spacing: 2) { Heading(text: name, note: note, trailing: trailing); Card(content: content) }
}
/// Next to each other over the whole width, each as high as it needs to be.
func columns<A: View, B: View>(@ViewBuilder _ a: () -> A, @ViewBuilder _ b: () -> B) -> some View { HStack(alignment: .top, spacing: 18) { column(a); column(b) } }
func columns<A: View, B: View, C: View>(@ViewBuilder _ a: () -> A, @ViewBuilder _ b: () -> B, @ViewBuilder _ c: () -> C) -> some View { HStack(alignment: .top, spacing: 18) { column(a); column(b); column(c) } }
private func column<C: View>(@ViewBuilder _ c: () -> C) -> some View { VStack(spacing: 18, content: c).frame(maxWidth: .infinity) }
private extension View {
    /// A line above. The card cuts off the one above its first row.
    func ruled() -> some View { overlay(alignment: .top) { Line(inset: 42).offset(y: -1) } }
}

struct Setting<C: View>: View {
    let icon: String, name: String
    var info = ""
    @ViewBuilder let control: () -> C
    var body: some View {
        HStack(spacing: 8) {
            Name(icon: icon, name: name)
            if !info.isEmpty { Info(text: info).padding(.leading, -4) }
            Spacer(minLength: 8)
            control()
        }.font(.system(size: 13)).padding(.horizontal, 14).frame(minHeight: 44).ruled()
    }
}
private struct Name: View {
    let icon: String, name: String
    var body: some View { Image(systemName: icon).font(.system(size: 12.5)).foregroundStyle(Ink.quiet).frame(width: 20); Text(name).foregroundStyle(Ink.strong).lineLimit(1).truncationMode(.middle).layoutPriority(1) }
}

/// Something you fill in once: one line that says what is in it, and opens to change it.
struct Fold<C: View>: View {
    let icon: String, name: String, says: String
    var isMissing = false
    @Binding var open: String?
    @ViewBuilder let content: () -> C
    @State private var on = false
    var body: some View {
        let isOpen = open == name
        VStack(spacing: 0) {
            Button { open = isOpen ? nil : name } label: {
                HStack(spacing: 8) {
                    Name(icon: icon, name: name)
                    Spacer(minLength: 16)
                    if !isOpen { Text(isMissing ? "Missing" : says.isEmpty ? "None" : says).foregroundStyle(isMissing ? Ink.needs : Ink.quiet).lineLimit(1).truncationMode(.tail) }
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(on ? Ink.strong : Ink.quiet).rotationEffect(.degrees(isOpen ? 90 : 0))
                }.font(.system(size: 13)).padding(.horizontal, 14).frame(height: 44).background(Color.white.opacity(on ? 0.03 : 0)).contentShape(Rectangle())
            }.buttonStyle(.plain).onHover { on = $0 }.accessibilityLabel("\(name), \(isMissing ? "missing" : says)").accessibilityHint(isOpen ? "Closes it" : "Opens it to change it")
            if isOpen { VStack(spacing: 6, content: content).padding(.leading, 42).padding(.trailing, 14).padding(.bottom, 14) }
        }.ruled()
    }
}

/// A box to type in, with its name in front when there are several.
struct Field: View {
    var name = ""
    let label: String
    @Binding var text: String
    var lines = 1
    init(_ name: String, _ text: Binding<String>, lines: Int = 1) { self.name = name; label = name; _text = text; self.lines = lines }
    init(only label: String, _ text: Binding<String>, lines: Int) { self.label = label; _text = text; self.lines = lines }
    var body: some View {
        HStack(alignment: lines > 1 ? .top : .center, spacing: 8) {
            if !name.isEmpty { Text(name).font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 66, alignment: .leading).padding(.top, lines > 1 ? 7 : 0) }
            TextField("", text: $text, axis: lines > 1 ? .vertical : .horizontal).lineLimit(lines...max(lines, 8)).font(.system(size: 13)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel(label)
        }
    }
}

/// The first lines of a longer text. A click opens all of it to change it, and it closes with Done, Escape or when you go on.
struct LongText: View {
    let hint: String, name: String, lines: Int
    @Binding var text: String
    @State private var isOpen: Bool
    @FocusState private var typing: Bool
    init(hint: String, name: String, text: Binding<String>, lines: Int) { self.hint = hint; self.name = name; self.lines = lines; _text = text; _isOpen = State(initialValue: UserDefaults.standard.string(forKey: "open") == name) }
    var body: some View {
        Group {
            if isOpen {
                VStack(alignment: .trailing, spacing: 8) { TextField("", text: $text, prompt: Text(hint).foregroundColor(Ink.quiet), axis: .vertical).lineLimit(lines...30).foregroundStyle(Ink.strong).textFieldStyle(.plain).focused($typing).padding(.horizontal, 8).padding(.vertical, 6)
                    .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.1))).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(Ink.link.opacity(0.8), lineWidth: 1)).accessibilityLabel(name)
                    .onAppear(perform: start).onChange(of: typing) { _, on in if !on { isOpen = false } }.onExitCommand { isOpen = false }
                    LinkText(text: "Done") { isOpen = false } }
            } else {
                Button { isOpen = true } label: { Text(text.isEmpty ? hint : text).foregroundStyle(text.isEmpty ? Ink.quiet : Ink.normal).lineSpacing(2).lineLimit(lines).multilineTextAlignment(.leading).frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading).padding(.horizontal, 8).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(0.05))).contentShape(Rectangle()) }
                    .buttonStyle(.plain).help("Click to read all of it or to change it").accessibilityLabel("\(name), \(text)").accessibilityHint("Opens it to change it")
            }
        }.font(.system(size: 13))
    }
    /// At the end of it. A field that gets the keyboard selects everything, and then one key would replace the whole text.
    private func start() {
        DispatchQueue.main.async {
            typing = true
            DispatchQueue.main.async { NSApp.windows.compactMap { $0.firstResponder as? NSTextView }.first { $0.string == text }?.moveToEndOfDocument(nil) }
        }
    }
}

/// A number with its unit in the same box.
struct NumberBox: View {
    let value: Int?, name: String
    var before = "", unit = "", none = "Any", least = 1, width: CGFloat = 104
    let set: (Int?) -> Void
    @State private var text = ""
    @FocusState private var typing: Bool
    var body: some View {
        HStack(spacing: 5) {
            if !before.isEmpty { Text(before).foregroundStyle(Ink.quiet).fixedSize() }
            TextField("", text: $text, prompt: Text(none).foregroundColor(Ink.quiet)).textFieldStyle(.plain).focused($typing).foregroundStyle(Ink.strong).accessibilityLabel([name, before, unit].filter { !$0.isEmpty }.joined(separator: ", "))
            if !unit.isEmpty { Text(unit).font(.system(size: 12)).foregroundStyle(Ink.quiet).fixedSize() }
        }.font(.system(size: 13)).padding(.horizontal, 9).frame(width: width, height: 28)
        .background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(typing ? 0.1 : 0.06))).overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(typing ? Ink.link.opacity(0.8) : .clear, lineWidth: 1))
        .contentShape(Rectangle()).onTapGesture { typing = true }
        .onChange(of: text) { _, t in if let n = Int(t), n >= least { if n != value { set(n) } } else if t.isEmpty, value != nil { set(nil) } }
        .onChange(of: value, initial: true) { _, v in if Int(text) != v, !(typing && text.isEmpty) { text = v.map(String.init) ?? "" } }
        .onChange(of: typing) { _, on in if !on { text = value.map(String.init) ?? "" } }
    }
}

struct Switch: ToggleStyle {
    func makeBody(configuration c: Configuration) -> some View {
        Button { c.isOn.toggle() } label: {
            Capsule().fill(c.isOn ? Ink.good.opacity(0.85) : Color.white.opacity(0.18)).frame(width: 34, height: 20).overlay(alignment: c.isOn ? .trailing : .leading) { Circle().fill(.white).padding(2) }.contentShape(Capsule())
        }.buttonStyle(.plain).animation(.easeOut(duration: 0.12), value: c.isOn).accessibilityRepresentation { Toggle(isOn: c.$isOn) { c.label } }
    }
}
func onOff(_ name: String, _ on: Bool, _ set: @escaping (Bool) -> Void) -> some View { Toggle(name, isOn: Binding(get: { on }, set: set)).toggleStyle(Switch()) }

/// Says more when it is clicked, or when the pointer rests on it.
struct Info: View {
    let text: String
    @State private var shown = false
    @State private var on = false
    var body: some View {
        Button { shown.toggle() } label: { Image(systemName: "info.circle").font(.system(size: 11.5)).foregroundStyle(on ? Ink.strong : Ink.quiet.opacity(0.7)).frame(width: 20, height: 22).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { on = $0 }.help(text).accessibilityLabel("More: \(text)")
            .popover(isPresented: $shown, arrowEdge: .bottom) { Text(text).font(.system(size: 12.5)).foregroundStyle(Ink.normal).fixedSize(horizontal: false, vertical: true).frame(width: 250, alignment: .leading).padding(14) }
    }
}

/// A short field to add something with. It is there when Return is pressed.
struct AddBox: View {
    let hint: String, name: String
    @Binding var text: String
    let add: () -> Void
    var body: some View { TextField("", text: $text, prompt: Text(hint).foregroundColor(Ink.quiet)).font(.system(size: 12)).foregroundStyle(Ink.strong).box(always: true, height: 24).frame(width: 120).onSubmit(add).accessibilityLabel(name) }
}

/// One of several, with a cross to take it away.
struct Tag: View {
    let text: String
    var help = ""
    let remove: () -> Void
    @State private var on = false
    var body: some View {
        HStack(spacing: 6) {
            Text(text).font(.system(size: 12)).foregroundStyle(Ink.normal).lineLimit(1).truncationMode(.middle)
            Button(action: remove) { Image(systemName: "xmark").font(.system(size: 8, weight: .bold)).foregroundStyle(on ? Ink.strong : Ink.quiet).frame(width: 16, height: 24).contentShape(Rectangle()) }.buttonStyle(.plain).onHover { on = $0 }.accessibilityLabel("Remove \(text)")
        }.padding(.leading, 10).padding(.trailing, 6).frame(height: 24).background(Capsule().fill(Color.white.opacity(0.08))).help(help)
    }
}
/// Chips next to each other, with their name in front.
struct Tags<C: View>: View {
    let icon: String, name: String
    var info = "", wide = false             // wide: right after the name, for a card as wide as the page
    @ViewBuilder let content: () -> C
    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            HStack(spacing: 8) { Name(icon: icon, name: name); if !info.isEmpty { Info(text: info).padding(.leading, -4) } }.frame(width: wide ? 170 : nil, height: 24, alignment: .leading)
            if !wide { Spacer(minLength: 8) }
            Flow(atEnd: !wide) { content() }
        }.font(.system(size: 13)).padding(.horizontal, 14).padding(.vertical, 10).ruled()
    }
}

struct TallBox: ViewModifier {
    @FocusState private var typing: Bool
    func body(content: Content) -> some View {
        content.focused($typing).textFieldStyle(.plain).padding(.horizontal, 8).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(typing ? 0.1 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(typing ? Ink.link.opacity(0.8) : .clear, lineWidth: 1))
    }
}
/// A folder that was chosen, or not yet.
struct FolderSetting: View {
    let icon: String, name: String, path: String
    var needs = ""
    let set: (String) -> Void
    var body: some View {
        Setting(icon: icon, name: name, info: path.isEmpty ? needs : "") {
            if path.isEmpty { LinkText(text: "Choose") { folder { set(tilde($0)) } } }
            else {
                Text(path).foregroundStyle(Ink.quiet).lineLimit(1).truncationMode(.middle).help(path)
                HStack(spacing: 0) { IconButton(icon: "folder", name: "Choose another folder") { folder { set(tilde($0)) } }; if !needs.isEmpty { IconButton(icon: "xmark", name: "Remove") { set("") } } }.padding(.trailing, -6)
            }
        }
    }
}

@MainActor func folder(_ then: (String) -> Void) {
    let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
    if p.runModal() == .OK, let u = p.url { then(u.path) }
}
