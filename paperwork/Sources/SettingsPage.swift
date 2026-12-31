import SwiftUI
import UniformTypeIdentifiers

struct SettingsPage: View {
    @ObservedObject var model: Model
    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                HStack { Text("Settings").font(.system(size: 22, weight: .bold)).foregroundStyle(Ink.strong); Spacer() }.frame(height: 34)
                HStack(spacing: 6) { ForEach([Tab.jobs, .invoices, .profile], id: \.self) { t in
                    let on = model.settings == t
                    Button { model.settings = t } label: { Text(t.rawValue).font(.system(size: 12.5, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ink.strong : Ink.normal).padding(.horizontal, 12).frame(height: 27).background(Capsule().fill(Color.white.opacity(on ? 0.16 : 0.05))).contentShape(Capsule()) }.buttonStyle(.plain)
                }; Spacer() }
                switch model.settings { case .profile: ProfileFolders(profile: model.profile); case .invoices: invoices; default: JobSettings(jobs: model.jobs) }
                section("App") { row("Open at login") { LinkText(text: model.opensAtLogin ? "On" : "Off", color: model.opensAtLogin ? Ink.good : Ink.link) { model.toggleLogin() }; Text("Needed for reminders, the search for jobs, and your work log").foregroundStyle(Ink.quiet); Spacer() } }
            }.frame(maxWidth: 760).padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 30).frame(maxWidth: .infinity)
        }
    }
    @ViewBuilder private var invoices: some View {
        section("On every invoice") {
            field("Name", \.name); field("Address", \.address, lines: 2); field("Phone", \.phone); field("Email", \.email); field("PAN", \.pan)
            field("Bill to", \.billTo, lines: 7); field("Bank details", \.bank, lines: 5); field("Declaration", \.declaration, lines: 3)
            row("Signature") {
                if let s = model.signature {
                    Image(decorative: s, scale: 1).resizable().interpolation(.high).scaledToFit().frame(height: 34).padding(.horizontal, 10).padding(.vertical, 4).background(RoundedRectangle(cornerRadius: 7).fill(.white))
                    LinkText(text: "Change") { pick() }; LinkText(text: "Remove", color: Ink.quiet) { model.setSignature(nil) }
                } else { LinkText(text: "Choose a picture") { pick() } }
                Spacer()
            }
        }
        section("How you bill") {
            row("Rate per hour") { number(model.details.rate) { model.details.rate = $0 }; Spacer() }
            row("Usual hours") { number(model.details.usualHours.map { Int($0) }) { model.details.usualHours = Double($0) } none: { model.details.usualHours = nil }; Text("a month, as a guide only").foregroundStyle(Ink.quiet); Spacer() }
            row("Invoice day") { number(model.details.dueDay) { model.details.dueDay = min(31, max(1, $0)) }; Text("of the month. You get a reminder then").foregroundStyle(Ink.quiet); Spacer() }
            row("Late after") { number(model.details.payIn) { model.details.payIn = min(365, $0) }; Text("days without the money. You get a reminder then").foregroundStyle(Ink.quiet); Spacer() }
            let l = model.reminders
            if l.isEmpty { row("Remind me") { Text("No invoice is waiting for its money").foregroundStyle(Ink.quiet); Spacer() } }
            ForEach(l) { v in row(v.id == l[0].id ? "Remind me" : "") { reminder(v) } }
            row("Look for work") { Text("every evening at").foregroundStyle(Ink.quiet); TimePick(minutes: model.details.lookAt, name: "Look for work at") { model.details.lookAt = $0 }; Text("Then Topside tells you what is new").foregroundStyle(Ink.quiet); Spacer() }
            row("Save PDFs in") { Text(model.details.folder).foregroundStyle(Ink.normal).lineLimit(1).truncationMode(.middle); LinkText(text: "Change") { folder { model.details.folder = tilde($0) } }; Spacer() }
            field("File name", \.file)
        }
        section("Where your work is") {
            ForEach(model.details.workFolders, id: \.self) { f in row(f == model.details.workFolders.first ? "Work folders" : "") {
                Text(f).foregroundStyle(Ink.normal); LinkText(text: "Remove", color: Ink.quiet) { model.details.workFolders.removeAll { $0 == f } }; Spacer()
            } }
            row(model.details.workFolders.isEmpty ? "Work folders" : "") { LinkText(text: "Add a folder") { folder { let t = tilde($0); if !model.details.workFolders.contains(t) { model.details.workFolders.append(t) }; model.readAgain() } }; Spacer() }
            if !model.hidden.isEmpty { row("Never suggested") { Flow { ForEach(model.hidden.sorted(), id: \.self) { h in ChipButton(text: h.hasPrefix("meeting|") ? String(h.dropFirst(8)) : (h as NSString).lastPathComponent, icon: "arrow.uturn.backward") { model.hidden.remove(h) } } } } }
            row("Calendars") {
                if model.calendarOn {
                    Flow { ForEach(Calendars.names(), id: \.id) { c in let on = model.calendars.contains(c.id); ChipButton(text: "\(c.name) (\(c.account))", icon: on ? "checkmark" : "plus") { if on { model.calendars.remove(c.id) } else { model.calendars.insert(c.id) } } } }
                } else { LinkText(text: model.calendarRefused ? "Allow it in System Settings" : "Connect the Mac's calendar") { model.connectCalendar() }; Spacer() }
            }
        }
    }
    /// A day and time for one invoice that isn't paid.
    @ViewBuilder private func reminder(_ v: Invoice) -> some View {
        let n = padded(v.number)
        if let r = v.remind {
            DayField(day: Day(r), name: "Remind me on", from: .today) { model.remind(v.id, on: $0) }
            Text("at").foregroundStyle(Ink.quiet)
            TimePick(minutes: Clock.minutes(r), name: "Remind me at") { model.remind(v.id, Clock.at(Day(r), $0)) }
            Text(r <= Date() ? "You were reminded about invoice \(n)" : "if invoice \(n) isn't paid by then").foregroundStyle(Ink.quiet).lineLimit(1)
            LinkText(text: "Remove", color: Ink.quiet) { model.remind(v.id, nil) }.accessibilityLabel("Remove the reminder for invoice \(n)")
        } else {
            LinkText(text: "Choose a day and time") { model.remind(v.id, Clock.at(Day.today.adding(1), 10 * 60)) }
            Text("if invoice \(n) isn't paid by then").foregroundStyle(Ink.quiet)
        }
        Spacer()
    }
    private func field(_ name: String, _ k: WritableKeyPath<Details, String>, lines: Int = 1) -> some View {
        row(name, lines: lines) { TextField("", text: Binding(get: { model.details[keyPath: k] }, set: { model.details[keyPath: k] = $0 }), axis: lines > 1 ? .vertical : .horizontal).lineLimit(lines...max(lines, 8)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel(name) }
    }
    private func number(_ v: Int?, _ set: @escaping (Int) -> Void, none: @escaping () -> Void = {}) -> some View {
        TextField("None", text: Binding(get: { v.map(String.init) ?? "" }, set: { t in if let n = Int(t), n > 0 { set(n) } else if t.isEmpty { none() } })).foregroundStyle(Ink.strong).box(always: true).frame(width: 80)
    }
    private func pick() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image, .pdf]; p.message = "A picture of your signature on white paper, or an old invoice"
        guard p.runModal() == .OK, let u = p.url else { return }
        let s = u.pathExtension.lowercased() == "pdf" ? OldInvoice.signature(u.path) : (try? Data(contentsOf: u)).flatMap { NSImage(data: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }.flatMap { OldInvoice.signature(picture: $0) }
        if let s { model.setSignature(s) } else { model.tell("There is no signature in that file", problem: true) }
    }
}

@MainActor func folder(_ then: (String) -> Void) {
    let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.canCreateDirectories = true
    if p.runModal() == .OK, let u = p.url { then(u.path) }
}

struct TallBox: ViewModifier {
    @FocusState private var typing: Bool
    func body(content: Content) -> some View {
        content.focused($typing).textFieldStyle(.plain).padding(.horizontal, 8).padding(.vertical, 6).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(typing ? 0.1 : 0.05)))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(typing ? Ink.link.opacity(0.8) : .clear, lineWidth: 1))
    }
}
func section<C: View>(_ name: String, @ViewBuilder _ content: @escaping () -> C) -> some View {
    VStack(spacing: 4) { Heading(text: name); Card { VStack(spacing: 8) { content() }.padding(14) } }
}
func row<C: View>(_ name: String, lines: Int = 1, @ViewBuilder _ content: () -> C) -> some View {
    HStack(alignment: lines > 1 ? .top : .center, spacing: 10) { Text(name).foregroundStyle(Ink.quiet).frame(width: 120, alignment: .leading).padding(.top, lines > 1 ? 6 : 0); content() }.font(.system(size: 13)).frame(maxWidth: .infinity, minHeight: 28, alignment: .leading)
}
