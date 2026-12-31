import SwiftUI
import UniformTypeIdentifiers

struct SettingsPage: View {
    @ObservedObject var model: Model
    var body: some View {
        GeometryReader { g in ScrollView {
            let wide = g.size.width > 1290          // room for three columns
            VStack(spacing: 18) {
                HStack(spacing: 6) {
                    Text("Settings").font(.system(size: 22, weight: .bold)).foregroundStyle(Ink.strong).padding(.trailing, 14)
                    ForEach([Tab.jobs, .invoices, .profile], id: \.self) { t in
                        let on = model.settings == t
                        Button { model.settings = t } label: { Text(t.rawValue).font(.system(size: 12.5, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ink.strong : Ink.normal).padding(.horizontal, 12).frame(height: 27).background(Capsule().fill(Color.white.opacity(on ? 0.16 : 0.05))).contentShape(Capsule()) }.buttonStyle(.plain)
                    }
                    Spacer()
                    Text("Open at login").font(.system(size: 12.5)).foregroundStyle(model.opensAtLogin ? Ink.quiet : Ink.needs)
                    Info(text: "Reminders, the search for jobs and the work log only work while Paperwork is open.").padding(.leading, -4)
                    onOff("Open at login", model.opensAtLogin) { _ in model.toggleLogin() }
                }.frame(height: 34)
                switch model.settings { case .profile: ProfileFolders(profile: model.profile, wide: wide); case .invoices: InvoiceSettings(model: model, wide: wide); default: JobSettings(jobs: model.jobs, wide: wide) }
            }.padding(.horizontal, 24).padding(.top, 28).padding(.bottom, 30)
        } }
    }
}

private struct InvoiceSettings: View {
    @ObservedObject var model: Model
    let wide: Bool
    @State private var open = UserDefaults.standard.string(forKey: "open")      // "-open Bank" for a picture of it
    var body: some View {
        if wide { columns { details } _: { billing; files } _: { reminders } } else { columns { details; files } _: { billing; reminders } }
        work
    }
    private var d: Details { model.details }
    private var details: some View {
        section("On every invoice") {
            Fold(icon: "person", name: "You", says: d.name, isMissing: blank(d.name), open: $open) { Field("Name", text(\.name)); Field("Phone", text(\.phone)); Field("Email", text(\.email)); Field("PAN", text(\.pan)); Field("Address", text(\.address), lines: 2) }
            Fold(icon: "building.2", name: "Bill to", says: first(d.billTo), isMissing: blank(d.billTo), open: $open) { Field(only: "Bill to", text(\.billTo), lines: 5) }
            Fold(icon: "building.columns", name: "Bank", says: bank(d.bank), isMissing: blank(d.bank), open: $open) { Field(only: "Bank details", text(\.bank), lines: 5) }
            Fold(icon: "text.quote", name: "Declaration", says: first(d.declaration), open: $open) { Field(only: "Declaration", text(\.declaration), lines: 3) }
            Setting(icon: "signature", name: "Signature") {
                if let s = model.signature {
                    Image(decorative: s, scale: 1).resizable().interpolation(.high).scaledToFit().frame(maxWidth: 110, maxHeight: 22).padding(.horizontal, 8).padding(.vertical, 3).background(RoundedRectangle(cornerRadius: 6).fill(.white))
                    HStack(spacing: 0) { IconButton(icon: "photo", name: "Choose another picture") { pick() }; IconButton(icon: "xmark", name: "Remove") { model.setSignature(nil) } }.padding(.trailing, -6)
                } else { LinkText(text: "Choose a picture") { pick() } }
            }
        }
    }
    private var files: some View {
        section("PDFs") {
            FolderSetting(icon: "square.and.arrow.down", name: "Save in", path: d.folder) { model.details.folder = $0 }
            Setting(icon: "doc", name: "File name", info: "{number} becomes the number of the invoice.") { TextField("", text: text(\.file)).foregroundStyle(Ink.strong).box(always: true).frame(width: 210).accessibilityLabel("File name") }
        }
    }
    private var billing: some View {
        section("Billing") {
            Setting(icon: "indianrupeesign", name: "Rate") { NumberBox(value: d.rate, name: "Rate", unit: "an hour") { if let n = $0 { model.details.rate = n } } }
            Setting(icon: "hourglass", name: "Usual hours", info: "Only a guide. An invoice shows how much of it you have, and when you are over it.") { NumberBox(value: d.usualHours.map { Int($0) }, name: "Usual hours", unit: "a month", none: "None") { model.details.usualHours = $0.map(Double.init) } }
        }
    }
    private var reminders: some View {
        section("Reminders") {
            Setting(icon: "calendar", name: "Next invoice", info: "On this day of the month it is time to make the next invoice.") { NumberBox(value: d.dueDay, name: "Next invoice", before: "day", width: 78) { if let n = $0 { model.details.dueDay = min(31, n) } } }
            Setting(icon: "bell", name: "Last one not paid", info: "Every month on this day, if the last invoice you sent isn't paid by then. Leave the day empty for no reminder.") {
                NumberBox(value: d.remindDay, name: "Last one not paid", before: "day", none: "None", width: 78) { model.remind(on: $0, at: d.remindAt) }
                TimePick(minutes: d.remindAt, name: "Remind me at") { model.remind(on: d.remindDay, at: $0) }.disabled(d.remindDay == nil).opacity(d.remindDay == nil ? 0.4 : 1)
            }
            Setting(icon: "exclamationmark.circle", name: "Late after", info: "When an invoice isn't paid this long after you sent it, it is late and you are reminded.") { NumberBox(value: d.payIn, name: "Late after", unit: "days", width: 78) { if let n = $0 { model.details.payIn = min(365, n) } } }
            Setting(icon: "sparkles", name: "New work", info: "Every evening it looks for hours that aren't on an invoice yet, and Topside tells you.") { TimePick(minutes: d.lookAt, name: "Look for work at") { model.details.lookAt = $0 } }
        }
    }
    private var work: some View {
        section("Where your work is") {
            Tags(icon: "folder", name: "Work folders", wide: true) {
                ForEach(d.workFolders, id: \.self) { f in Tag(text: f) { model.details.workFolders.removeAll { $0 == f } } }
                ChipButton(text: "Add a folder") { folder { let t = tilde($0); if !model.details.workFolders.contains(t) { model.details.workFolders.append(t) }; model.readAgain() } }
            }
            Tags(icon: "calendar", name: "Calendars", info: "Meetings in the ones with a tick can go on an invoice.", wide: true) {
                if model.calendarOn {
                    let l = Calendars.names()
                    ForEach(l, id: \.id) { c in let on = model.calendars.contains(c.id); ChipButton(text: l.filter { $0.name == c.name }.count > 1 ? "\(c.name) (\(c.account))" : c.name, icon: on ? "checkmark" : "plus") { if on { model.calendars.remove(c.id) } else { model.calendars.insert(c.id) } } }
                } else { ChipButton(text: model.calendarRefused ? "Allow it in System Settings" : "Connect the Mac's calendar") { model.connectCalendar() } }
            }
            if !model.hidden.isEmpty { Tags(icon: "eye.slash", name: "Never suggested", info: "Click the cross to have it suggested again.", wide: true) { ForEach(model.hidden.sorted(), id: \.self) { h in Tag(text: h.hasPrefix("meeting|") ? String(h.dropFirst(8)) : (h as NSString).lastPathComponent) { model.hidden.remove(h) } } } }
        }
    }
    private func text(_ k: WritableKeyPath<Details, String>) -> Binding<String> { Binding(get: { model.details[keyPath: k] }, set: { model.details[keyPath: k] = $0 }) }
    private func blank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }
    private func first(_ s: String) -> String { s.split(whereSeparator: \.isNewline).first.map(String.init) ?? "" }
    /// Its name, and never the number of the account.
    private func bank(_ s: String) -> String {
        let l = s.split(whereSeparator: \.isNewline).first { $0.lowercased().contains("bank name") }
        return l.flatMap { $0.split(separator: ":", maxSplits: 1).dropFirst().first }.map { $0.trimmingCharacters(in: .whitespaces) } ?? "Filled in"
    }
    private func pick() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.image, .pdf]; p.message = "A picture of your signature on white paper, or an old invoice"
        guard p.runModal() == .OK, let u = p.url else { return }
        let s = u.pathExtension.lowercased() == "pdf" ? OldInvoice.signature(u.path) : (try? Data(contentsOf: u)).flatMap { NSImage(data: $0)?.cgImage(forProposedRect: nil, context: nil, hints: nil) }.flatMap { OldInvoice.signature(picture: $0) }
        if let s { model.setSignature(s) } else { model.tell("There is no signature in that file", problem: true) }
    }
}
