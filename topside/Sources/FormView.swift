import AppKit
import SwiftUI

/// The form on the Subscriptions page, typed right on the board. It is laid out like the list:
/// the app on top, tiles for when it charges, how much and from where, and rows for the rest.
struct FormView: View {
    static let top: CGFloat = 34, tile: CGFloat = 108, footer: CGFloat = 40
    /// Something free has no date, price or card to ask for.
    static func height(_ f: SubscriptionForm) -> CGFloat { top + (f.kind == .free ? 0 : tile + Metrics.gap) + Metrics.oneLine * (f.category == .tech ? 5 : 4) + footer + Metrics.gap }
    typealias Field = SubscriptionForm.Field
    let plan: SubscriptionsPlan
    @ObservedObject var model: BoardModel

    private var form: SubscriptionForm { model.form ?? model.formStart }
    private func set(_ change: (inout SubscriptionForm) -> Void) { var f = form; change(&f); model.form = f }

    var body: some View {
        VStack(spacing: Metrics.gap) {
            HStack(spacing: Metrics.gap) {
                box(.name, "App name", size: 15, weight: .semibold, height: Self.top, onBlack: true)
                box(.plan, "Plan", height: Self.top, onBlack: true).frame(width: 150)
                Choices(items: [("Trial", .trial), ("Paid", .paid), ("Free", .free)].map { (name: String, k: SubscriptionForm.Kind) in (name, form.kind == k, { set { $0.kind = k } }) }, help: ["Free trial", "Paid plan", "Free plan"], size: 12, height: Self.top, onBlack: true).frame(width: 180)
            }
            if form.kind != .free { HStack(spacing: Metrics.gap) { when.frame(width: 242); cost.frame(width: 242); pays } }
            card {
                category
                if form.category == .tech { projects.overlay(alignment: .top) { divider } }
                row(.account, "person.crop.circle", "Account", "Email you signed up with", used: \.account).overlay(alignment: .top) { divider }
                row(.page, "link", "Cancel page", "Web address where you cancel it").overlay(alignment: .top) { divider }
                row(.note, "square.and.pencil", "Note", "Anything to remember").overlay(alignment: .top) { divider }
            }
            footer.padding(.top, -Metrics.gap)
        }
        .lineLimit(1)
    }

    // MARK: Tiles

    private var when: some View {
        tile(form.trial ? "Trial ends" : "Next renewal") {} main: {
            box(.date, "12 Jan", size: 15, weight: .semibold, height: 30)
        } more: {
            let l = form.trial ? [("7d", "7 days"), ("14d", "14 days"), ("30d", "30 days"), ("3 mo", "3 months"), ("6 mo", "6 months"), ("1 yr", "1 year")]
                               : [("1 wk", "1 week"), ("1 mo", "1 month"), ("3 mo", "3 months"), ("6 mo", "6 months"), ("1 yr", "1 year")]
            Choices(items: l.map { short, long in let day = typedDay(long)!; return (short, form.day() == day, { set { $0[.date] = SubscriptionForm.text(day) } }) }, help: l.map { "In " + $0.1 })
        }
    }

    private var cost: some View {
        let free = form.trial && form.stops, shown = form.shownCurrency
        return tile(form.trial ? "Then costs" : "Costs") {
            if form.trial {
                Button { set { $0.stops.toggle() }; if form.stops, model.typing == .price { model.type(form.byUPI ? .upi : .card) } } label: {
                    HStack(spacing: 5) {
                        Image(systemName: free ? "checkmark.square.fill" : "square").font(.system(size: 11))
                        Text("No charge").font(.system(size: 11.5))
                    }
                    .foregroundStyle(free ? Ink.strong : Ink.quiet).frame(height: 18).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help("The trial ends by itself and nothing is charged").accessibilityAddTraits(free ? .isSelected : [])
            }
        } main: {
            HStack(spacing: 6) {
                box(.price, shown == "INR" ? "499" : "15", size: 15, weight: .semibold, height: 30)
                Choices(items: (["INR", "USD"] + (["INR", "USD"].contains(shown) ? [] : [shown])).map { c in
                    (c, shown == c, { set { f in f.currency = c; if let p = typedPrice(f[.price]), p.1 != nil { f[.price] = p.0 == p.0.rounded() ? "\(Int(p.0))" : "\(p.0)" } } })
                }, height: 30).frame(width: ["INR", "USD"].contains(shown) ? 88 : 124)
            }
            .opacity(free ? 0.35 : 1).allowsHitTesting(!free)
        } more: {
            Choices(items: zip(Subscription.periods, ["Week", "Month", "3 mo", "6 mo", "Year"]).map { p, short in (short, form.every == p.name, { set { $0.every = $0.every == p.name ? "" : p.name } }) }, help: Subscription.periods.map { "Every " + $0.name })
                .opacity(free ? 0.35 : 1).allowsHitTesting(!free)
        }
    }

    private var pays: some View {
        let used = form.byUPI ? plan.used(\.upi) : plan.used(\.card), f = form.byUPI ? Field.upi : .card
        return tile("Paid with") {} main: {
            box(f, form.byUPI ? "name@bank" : "Last 4 digits", size: 13, weight: .medium, height: 30)
        } more: {
            Choices(items: [("Card", !form.byUPI, { set { $0.byUPI = false } }), ("UPI", form.byUPI, { set { $0.byUPI = true } })])
        }
        .overlay(alignment: .topTrailing) {
            // The same card or UPI ID often pays for the next app too.
            if form[f].isEmpty, let used { words(used.replacingOccurrences(of: " ending ", with: " "), link) { set { $0[f] = used } }.frame(maxWidth: 98, alignment: .trailing).truncationMode(.middle).frame(height: 18).padding(.top, 10).padding(.trailing, 12).help("Used before") }
        }
    }

    private func tile<A: View, B: View, C: View>(_ name: String, @ViewBuilder _ corner: () -> A, @ViewBuilder main: () -> B, @ViewBuilder more: () -> C) -> some View {
        VStack(spacing: 7) {
            HStack(spacing: 0) { Text(name).font(.system(size: 11.5)).foregroundStyle(Ink.quiet); Spacer(minLength: 6); corner() }.frame(height: 18)
            main()
            more()
        }
        .padding(.horizontal, 12).frame(maxWidth: .infinity).frame(height: Self.tile)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card))
    }

    // MARK: What it is for

    /// Goes by the name until one is clicked.
    private var category: some View {
        HStack(spacing: Metrics.iconGap) {
            Image(systemName: form.category?.icon ?? "tag").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 16)
            Text("Category").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 76, alignment: .leading)
            Choices(items: Category.allCases.map { c in (c.rawValue, form.category == c, { set { $0.chosen = c } }) }, height: 25)
        }
        .padding(.horizontal, 12).frame(height: Metrics.oneLine)
    }

    /// What is typed can be finished with a click, and so can the whole list.
    private var projects: some View {
        var room = 30
        let offered = ProjectNames.suggestions(form[.projects], from: plan.known).prefix(3).prefix { room -= $0.count + 2; return room >= 0 }
        return row(.projects, "folder", "Projects", "Which ones use it, with commas between") {
            HStack(spacing: 12) { ForEach(offered, id: \.self) { p in words("+ " + p, link) { set { $0[.projects] = ProjectNames.adding(p, to: $0[.projects]) } }.accessibilityLabel("Add \(p)") } }.fixedSize()
        }
    }

    // MARK: Fields

    private func row(_ f: Field, _ icon: String, _ name: String, _ hint: String, used: KeyPath<Subscription, String>? = nil) -> some View {
        let before = form[f].isEmpty ? used.flatMap(plan.used) : nil
        return row(f, icon, name, hint) { if let before { words(before, link) { set { $0[f] = before } }.help("Used before").fixedSize() } }
    }
    private func row<E: View>(_ f: Field, _ icon: String, _ name: String, _ hint: String, @ViewBuilder _ end: () -> E) -> some View {
        HStack(spacing: Metrics.iconGap) {
            Image(systemName: icon).font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 16)
            Text(name).font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 76, alignment: .leading)
            input(f, hint, size: 12.5, weight: .regular)
            end()
        }
        .padding(.horizontal, 12).frame(height: Metrics.oneLine).background(wrong(f) ? SessionState.needsYou.color.opacity(0.16) : Color.white.opacity(model.typing == f ? 0.07 : 0))
    }

    private func box(_ f: Field, _ hint: String, size: CGFloat = 13, weight: Font.Weight = .regular, height: CGFloat, onBlack: Bool = false) -> some View {
        let shape = RoundedRectangle(cornerRadius: onBlack ? 12 : 9, style: .continuous), on = model.typing == f
        return input(f, hint, size: size, weight: weight).padding(.horizontal, onBlack ? 12 : 10).frame(height: height).frame(maxWidth: .infinity)
            .background(shape.fill(Color.white.opacity((on ? 0.11 : 0.07) + (onBlack ? 0.035 : 0))))
            .overlay(shape.strokeBorder(wrong(f) ? SessionState.needsYou.color : on ? link.opacity(0.75) : .clear, lineWidth: 1))
    }
    private func wrong(_ f: Field) -> Bool { model.formTried && form.problem()?.field == f }

    @ViewBuilder private func input(_ f: Field, _ hint: String, size: CGFloat, weight: Font.Weight) -> some View {
        if model.preview {
            HStack(spacing: 0) { Text(form[f].isEmpty ? hint : form[f]).font(.system(size: size, weight: form[f].isEmpty ? .regular : weight)).foregroundStyle(form[f].isEmpty ? Color(white: 0.42) : Ink.strong); Spacer(minLength: 0) }
        } else {
            TypingField(field: f, hint: hint, text: form[f], size: size, weight: weight == .semibold ? .semibold : weight == .medium ? .medium : .regular, model: model) { t in set { $0[f] = t } }
        }
    }

    private func words(_ t: String, _ color: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Text(t).font(.system(size: 12, weight: .medium)).foregroundStyle(color).contentShape(Rectangle()) }.buttonStyle(.plain)
    }

    // MARK: Below

    /// Not about the field someone is still typing in, unless they tried to save.
    private var problem: String? {
        if let p = model.formProblem { return p }
        return model.formTried ? form.problem()?.text : form.wrong().first { $0.field != model.typing }?.text
    }
    private var footer: some View {
        let ready = form.problem() == nil
        return HStack(spacing: 16) {
            HStack(spacing: Metrics.iconGap) {
                let icon = problem != nil ? "exclamationmark.circle" : form.willAlert() ? "bell" : "info.circle"
                Image(systemName: icon).font(.system(size: 12)).frame(width: 16)
                Text(problem ?? form.hint()).font(.system(size: 12)).monospacedDigit()
            }
            .foregroundStyle(problem != nil ? SessionState.needsYou.color : form.day() == nil && form.kind != .free ? Ink.quiet : Ink.normal).opacity(problem == nil && form.hint().isEmpty ? 0 : 1)
            Spacer(minLength: 0)
            if let id = form.id { words(model.askStop == id ? "Remove it for good" : "Remove", model.askStop == id ? SessionState.needsYou.color : link) { model.remove(id) } }
            if !plan.isEmpty || model.form != nil { words(plan.isEmpty ? "Clear" : model.form == model.formStart ? "Back" : "Discard", link) { model.closeForm() } }
            Button { model.saveForm() } label: {
                Text("Save").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(ready ? Color.black : Ink.quiet).padding(.horizontal, 20).frame(height: 28)
                    .background(Capsule().fill(Color.white.opacity(ready ? 0.92 : 0.12))).contentShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12).frame(height: Self.footer, alignment: .bottom)
    }
}

/// One of a few, side by side in one track.
struct Choices: View {
    let items: [(String, Bool, () -> Void)]
    var help: [String] = []
    var size: CGFloat = 11, height: CGFloat = 26, onBlack = false
    var body: some View {
        HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { i, item in
                Button(action: item.2) {
                    Text(item.0).font(.system(size: size, weight: item.1 ? .semibold : .medium)).foregroundStyle(item.1 ? Ink.strong : Ink.quiet).lineLimit(1).fixedSize()
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(RoundedRectangle(cornerRadius: onBlack ? 10 : 7, style: .continuous).fill(Color.white.opacity(item.1 ? 0.2 : 0))).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(i < help.count ? help[i] : "").accessibilityLabel(i < help.count ? help[i] : item.0).accessibilityAddTraits(item.1 ? .isSelected : [])
            }
        }
        .padding(2).frame(height: height).background(RoundedRectangle(cornerRadius: onBlack ? 12 : 9, style: .continuous).fill(Color.white.opacity(onBlack ? 0.105 : 0.07)))
    }
}

/// A text field that works while another app stays in front. The first click already types.
struct TypingField: NSViewRepresentable {
    let field: SubscriptionForm.Field, hint: String, text: String
    var size: CGFloat = 12.5, weight = NSFont.Weight.regular
    let model: BoardModel
    let changed: (String) -> Void

    final class Box: NSTextField {
        var start: () -> Void = {}
        override func acceptsFirstMouse(for e: NSEvent?) -> Bool { true }
        override func mouseDown(with e: NSEvent) { start(); super.mouseDown(with: e) }
        override func becomeFirstResponder() -> Bool {
            let ok = super.becomeFirstResponder()
            if let t = currentEditor() as? NSTextView { t.insertionPointColor = .white; t.isAutomaticTextCompletionEnabled = false; t.isAutomaticSpellingCorrectionEnabled = false }
            return ok
        }
    }
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var me: TypingField
        init(_ me: TypingField) { self.me = me }
        func controlTextDidChange(_ n: Notification) { if let f = n.object as? NSTextField { me.changed(f.stringValue) } }
        func control(_ c: NSControl, textView: NSTextView, doCommandBy s: Selector) -> Bool {
            let model = me.model, form = model.form ?? model.formStart, all = form.fields, at = all.firstIndex(of: me.field) ?? 0
            switch s {
            case #selector(NSResponder.insertTab(_:)): model.type(all[(at + 1) % all.count])
            case #selector(NSResponder.insertBacktab(_:)): model.type(all[(at + all.count - 1) % all.count])
            case #selector(NSResponder.insertNewline(_:)):
                // To the next thing that is asked and still empty, and then it saves.
                if let next = form.asked.first(where: { all.firstIndex(of: $0)! > at && form[$0].isEmpty }) { model.type(next) } else { model.saveForm() }
            case #selector(NSResponder.cancelOperation(_:)): model.closeForm()
            default: return false
            }
            return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> Box {
        let b = Box()
        b.isBordered = false; b.drawsBackground = false; b.focusRingType = .none; b.font = .systemFont(ofSize: size, weight: weight); b.textColor = .white
        b.appearance = NSAppearance(named: .darkAqua); b.cell?.usesSingleLineMode = true; b.cell?.isScrollable = true; b.cell?.wraps = false
        b.setContentHuggingPriority(.defaultLow, for: .horizontal); b.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        b.delegate = context.coordinator
        return b
    }
    func updateNSView(_ b: Box, context: Context) {
        context.coordinator.me = self
        b.start = { [field, model] in model.type(field) }
        if b.stringValue != text { b.stringValue = text }
        b.placeholderAttributedString = NSAttributedString(string: hint, attributes: [.foregroundColor: NSColor(white: 0.42, alpha: 1), .font: NSFont.systemFont(ofSize: size)])
        b.setAccessibilityLabel(["name": "App", "page": "Cancel page", "upi": "UPI ID"][field.rawValue] ?? field.rawValue.capitalized)
        if model.typing == field, b.currentEditor() == nil {
            DispatchQueue.main.async { [field, model] in if model.typing == field, b.currentEditor() == nil, b.window?.isKeyWindow == true { b.window?.makeFirstResponder(b) } }
        }
    }
}
