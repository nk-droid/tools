import SwiftUI
import PDFKit

struct InvoicePage: View {
    @ObservedObject var model: Model
    var body: some View { page.onAppear { model.looked() } }
    @ViewBuilder private var page: some View {
        if let v = model.open {
            GeometryReader { g in            // in a narrow window the preview gets smaller first
                HStack(spacing: 0) {
                    VStack(spacing: 0) {
                        InvoiceHead(model: model, v: v).padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 10)
                        ScrollView {
                            VStack(spacing: 14) {
                                Unpaid(model: model, v: v)
                                Facts(model: model, v: v)
                                RowsCard(model: model, v: v)
                                if v.takesWork { FindsCard(model: model, v: v) }
                            }.padding(.horizontal, 20).padding(.bottom, 20)
                        }
                        Bottom(model: model, v: v)
                    }.frame(maxWidth: .infinity)
                    Rectangle().fill(Ink.line).frame(width: 1)
                    Preview(data: model.pdf(v)).frame(width: min(430, max(320, g.size.width - 626)))
                }
            }
        } else { Welcome(model: model) }
    }
}

private struct Welcome: View {
    @ObservedObject var model: Model
    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: "doc.text").font(.system(size: 34)).foregroundStyle(Ink.quiet)
            Text("No invoices yet").font(.system(size: 18, weight: .semibold)).foregroundStyle(Ink.strong)
            Text("Add invoices you made before to take over your details,\nyour signature and the numbers. Or start with a new one.").font(.system(size: 13)).foregroundStyle(Ink.quiet).multilineTextAlignment(.center)
            HStack { Pill(text: "Add old invoices", icon: "plus", look: .main, large: true) { pickInvoices(model) }; Pill(text: "New invoice", large: true) { model.create() } }.padding(.top, 6)
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

@MainActor func pickInvoices(_ model: Model) {
    let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.allowedContentTypes = [.pdf]; p.message = "Choose PDFs of invoices you made before"
    if p.runModal() == .OK { model.tell(model.importOld(p.urls.map(\.path))) }
}

private struct InvoiceHead: View {
    @ObservedObject var model: Model
    let v: Invoice
    var body: some View {
        HStack(spacing: 10) {
            Text("Invoice \(padded(v.number))").font(.system(size: 22, weight: .bold)).foregroundStyle(Ink.strong).fixedSize()
            state
            Spacer()
            Menu {
                ForEach(model.sorted) { i in Button("Invoice \(padded(i.number)), \(i.date.short()), \(i.isDraft ? "draft" : money(i.total))\(i.paid != nil ? ", paid" : i.isWaiting ? ", not paid yet" : "")") { model.show(i.id) } }
                Divider()
                if v.paid != nil { Button("Invoice \(padded(v.number)) wasn't paid") { model.markUnpaid() } }
                else if v.sent != nil { Button("Invoice \(padded(v.number)) wasn't sent") { model.markUnsent() } }
                Button("Add old invoices…") { pickInvoices(model) }
                Button("Remove invoice \(padded(v.number))…") { model.askDelete = v.id }
            } label: { Text("All invoices").font(.system(size: 12, weight: .semibold)) }.menuStyle(.borderlessButton).fixedSize().tint(Ink.strong)
            if model.draft == nil { Pill(text: "New invoice", icon: "plus", look: v.imported ? .main : .plain) { model.create() } }
            else if model.draft?.id != v.id { Pill(text: "Back to \(padded(model.draft!.number))") { model.show(model.draft!.id) } }
        }.frame(height: 34)
        .confirmationDialog("Remove invoice \(padded(v.number)) from Paperwork?", isPresented: Binding(get: { model.askDelete == v.id }, set: { if !$0 { model.askDelete = nil } })) {
            Button("Remove", role: .destructive) { model.delete(v.id) }
        } message: { Text(v.saved == nil ? "Its rows will be gone." : "Its rows will be gone. The PDF stays where it is.") }
    }
    @ViewBuilder private var state: some View {
        if v.imported, v.paid == nil { Chip(text: "Made before", icon: "lock.fill") }
        else if v.isChanged { Chip(text: v.sent == nil ? "Changed since the PDF" : "Changed since you sent it", icon: "exclamationmark", color: Ink.needs) }
        else if let d = v.paid { Chip(text: "Paid \(d.short())", icon: "checkmark", color: Ink.good) }
        else if v.isLate(after: model.details.payIn) { Chip(text: "Not paid after \(count(v.sent!.days(to: .today), "day"))", icon: "exclamationmark", color: Ink.needs).help("Sent \(v.sent!.short())") }
        else if let d = v.sent { Chip(text: "Sent \(d.short())", icon: "paperplane.fill", color: Ink.good).help("If you change it, save it and send it again.") }
        else if let s = v.saved { Chip(text: "Saved \(Day(s.at).short())", icon: "checkmark", color: Ink.good).help("You can still change it. Then save it again.") }
        else { Chip(text: "Draft", color: Ink.link) }
    }
}

/// Invoices that were sent and aren't paid yet. Nothing when there are none.
private struct Unpaid: View {
    @ObservedObject var model: Model
    let v: Invoice
    @State private var paidAt = Date.distantPast
    var body: some View {
        // The open one has its button at the bottom, so it is only here to ask for the money.
        let l = model.unpaid.filter { $0.id != v.id || v.imported || $0.isLate(after: model.details.payIn) || $0.isToAsk(after: model.details.payIn) }
        if !l.isEmpty {
            Card { ForEach(Array(l.enumerated()), id: \.element.id) { i, u in if i > 0 { Line(inset: 44) }; one(u) } }
        }
    }
    private func one(_ u: Invoice) -> some View {
        let late = u.isLate(after: model.details.payIn), ask = u.isToAsk(after: model.details.payIn), days = u.went!.days(to: .today), told = u.remind.flatMap { $0 > Date() ? "Reminder on \(Day($0).short()) at \(Clock.text(Clock.minutes($0)))" : nil }
        return HStack(spacing: 10) {
            Button { model.show(u.id) } label: { HStack(spacing: 10) {
                Image(systemName: ask ? "exclamationmark.circle.fill" : told != nil ? "bell" : "clock").font(.system(size: 13)).foregroundStyle(ask ? Ink.needs : Ink.quiet).frame(width: 20)
                Text(u.id == v.id ? "Not paid yet" : "Invoice \(padded(u.number)) isn't paid yet").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong).fixedSize()
                Text(u.asked.map { "asked \($0 == .today ? "today" : $0.short())" } ?? (u.imported ? "dated \(u.went!.short())" : days == 0 ? "sent today" : "sent \(count(days, "day")) ago")).font(.system(size: 12)).foregroundStyle(ask ? Ink.needs : Ink.quiet).lineLimit(1)
                Spacer(minLength: 0)
            }.frame(height: 44).contentShape(Rectangle()) }.buttonStyle(.plain).disabled(u.id == v.id).help((u.imported ? "Dated " : "Sent ") + u.went!.short() + (told.map { ". \($0)" } ?? ""))
            if late || ask { LinkText(text: "Copy a reminder") { model.copyReminder(u.id) }.help("A few polite words to paste into a mail. After that you are told again in a week.") }
            // The next one moves up to where this one was.
            if u.id != v.id || v.imported { Pill(text: "It's paid", icon: "checkmark") { if Date().timeIntervalSince(paidAt) > 1 { model.markPaid(u.id); paidAt = Date() } } }
        }.padding(.horizontal, 14).frame(height: 44)
    }
}

/// Number, date and the time the work is from.
private struct Facts: View {
    @ObservedObject var model: Model
    let v: Invoice
    var body: some View {
        HStack(spacing: 10) {
            Tile(name: "Number") { NumberField(v: v, model: model).disabled(v.imported) }.frame(width: 96)
            Tile(name: "Date on the invoice") { DayField(day: v.date, name: "Date on the invoice") { d in model.edit { $0.date = d; $0.picked = d != .today; if d < $0.start { $0.start = d } }; model.readMeetings() }.disabled(v.imported) }.frame(maxWidth: 190)
            Tile(name: "Work from") {
                HStack(spacing: 6) {
                    DayField(day: v.start, name: "Work from") { d in model.edit { $0.start = d; if $0.until < d { $0.end = d } }; model.readMeetings() }
                    Text("to").font(.system(size: 12)).foregroundStyle(Ink.quiet)
                    DayField(day: v.until, name: "Work until") { d in model.edit { $0.end = d == $0.date ? nil : max(d, $0.start) }; model.readMeetings() }
                }.disabled(v.imported)
            }
        }
    }
}

private struct NumberField: View {
    let v: Invoice
    @ObservedObject var model: Model
    @State private var text = ""
    var body: some View {
        TextField("", text: $text).font(.system(size: 14, weight: .semibold)).foregroundStyle(Ink.strong).box(wrong: Int(text) == nil || model.invoices.contains { $0.id != v.id && $0.number == v.number }).padding(.leading, -8)
            .onChange(of: text) { _, t in if let n = Int(t), n > 0, n != v.number { model.edit { $0.number = n } } }
            .onChange(of: v.number, initial: true) { _, n in if Int(text) != n { text = padded(n) } }.onChange(of: v.id) { text = padded(v.number) }.accessibilityLabel("Invoice number")
    }
}

/// A day that opens a calendar when it is clicked.
struct DayField: View {
    let day: Day, name: String
    var from: Day?                          // nothing earlier can be chosen
    let set: (Day) -> Void
    @State private var shown = false
    @State private var on = false
    @Environment(\.isEnabled) private var enabled
    var body: some View {
        Button { shown.toggle() } label: {
            HStack(spacing: 6) {
                Text(day.short(Day("0001-01-01")!)).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Ink.strong)
                if enabled { Image(systemName: "calendar").font(.system(size: 11)).foregroundStyle(on ? Ink.strong : Ink.link) }
            }.fixedSize().padding(.horizontal, 6).frame(height: 26).background(RoundedRectangle(cornerRadius: 7).fill(Color.white.opacity(on && enabled ? 0.08 : 0))).contentShape(Rectangle())
        }.buttonStyle(.plain).padding(.leading, -6).onHover { on = $0 }.accessibilityLabel("\(name), \(day.short())")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            VStack(spacing: 8) {
                DatePicker(name, selection: Binding(get: { day.date }, set: { set(Day($0)); shown = false }), in: (from?.date ?? .distantPast)..., displayedComponents: .date).datePickerStyle(.graphical).labelsHidden()
                if day != .today { LinkText(text: "Today") { set(.today); shown = false } }
            }.padding(12)
        }
    }
}

private struct RowsCard: View {
    @ObservedObject var model: Model
    let v: Invoice
    @State private var dragged: UUID?
    @State private var moved: CGFloat = 0
    static let height: CGFloat = 38
    var body: some View {
        VStack(spacing: 4) {
            Heading(text: "Rows") {
                if !v.imported, let last = model.sorted.first(where: { !$0.isDraft && $0.id != v.id && !$0.rows.isEmpty }) {
                    Menu("Copy rows from") { ForEach(model.sorted.filter { $0.id != v.id && !$0.rows.isEmpty }) { i in Button("Invoice \(padded(i.number)), \(i.date.short())") { model.copyRows(i) } } } primaryAction: { model.copyRows(last) }
                        .menuStyle(.borderlessButton).fixedSize().font(.system(size: 12)).tint(Ink.link)
                }
                if v.takesWork, !model.roots.isEmpty || model.calendarOn {
                    let h = model.updates.map(\.hours).reduce(0, +)
                    Pill(text: model.syncing ? "Reading" : h > 0 ? "Sync, \(hoursText(h)) h new" : "Sync", icon: "arrow.triangle.2.circlepath") { model.sync() }.disabled(model.syncing)
                        .help("Reads your sessions, commits and calendar again, and adds new hours to the rows they belong to")
                }
            }
            Card {
                HStack(spacing: 0) {
                    Text("Work").padding(.leading, v.imported ? 14 : 36); Spacer()
                    Text("Hours").frame(width: 70); Text("Rate").frame(width: 64); Text("Amount").frame(width: 84, alignment: .trailing).padding(.trailing, v.imported ? 14 : 40)
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet).frame(height: 30)
                ForEach(v.rows) { r in
                    Line(inset: 0)
                    if v.imported { fixed(r) } else {
                        RowEditor(model: model, row: r, dragged: dragged == r.id).offset(y: dragged == r.id ? moved : 0).zIndex(dragged == r.id ? 1 : 0)
                            .overlay(alignment: .leading) {
                                Image(systemName: "line.3.horizontal").font(.system(size: 11)).foregroundStyle(Ink.quiet.opacity(0.6)).frame(width: 30, height: Self.height).contentShape(Rectangle())
                                    .overlay { DragHandle(moved: { drag(r.id, $0) }, ended: { withAnimation(.easeOut(duration: 0.12)) { dragged = nil; moved = 0 }; steps = 0 }).help("Drag to move this row") }
                                    .accessibilityHidden(true)
                            }
                    }
                }
                if v.rows.isEmpty { Line(inset: 0); Text("Nothing here yet. Add what was found below, or a row of your own.").font(.system(size: 12.5)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).frame(height: 44) }
            }
            if !v.imported {
                let names = Array(Finds.usedNames(model.invoices, without: v).prefix(12))
                HStack(alignment: .top, spacing: 8) {
                    Pill(text: "Add row", icon: "plus") { model.addRow() }
                    if !names.isEmpty { Flow(gap: 6, rows: 2) { ForEach(names, id: \.self) { n in ChipButton(text: n) { model.addRow(n) }.frame(maxWidth: 230) } } }
                }.padding(.top, 6)
            }
        }
    }
    @State private var steps = 0
    private func drag(_ id: UUID, _ y: CGFloat) {
        dragged = id
        let h = Self.height + 1, want = Int((y / h).rounded())
        while steps != want { let d = want > steps ? 1 : -1, i = model.open?.rows.firstIndex { $0.id == id } ?? 0
            guard model.open?.rows.indices.contains(i + d) == true else { break }
            model.move(id, by: d); steps += d }
        moved = y - CGFloat(steps) * h
    }
    private func fixed(_ r: Row) -> some View {
        HStack(spacing: 0) {
            Text(r.name).lineLimit(1).padding(.leading, 14); Spacer()
            Text(hoursText(r.hours ?? 0)).frame(width: 70); Text(String(r.rate)).foregroundStyle(Ink.quiet).frame(width: 64)
            Text(money(r.amount)).fontWeight(.semibold).frame(width: 84, alignment: .trailing).padding(.trailing, 14)
        }.font(.system(size: 13)).foregroundStyle(Ink.normal).frame(height: 34)
    }
}

private struct RowEditor: View {
    @ObservedObject var model: Model
    let row: Row, dragged: Bool
    @State private var hours = ""
    @State private var rate = ""
    @State private var on = false
    @FocusState private var naming: Bool
    var body: some View {
        HStack(spacing: 0) {
            TextField("What you did", text: Binding(get: { row.name }, set: { n in set { $0.name = n } })).font(.system(size: 13)).foregroundStyle(Ink.strong).box().focused($naming)
                .onChange(of: naming) { _, now in if !now { model.renamed(row.id) } }.padding(.leading, 28)
            if let u = model.updates.first(where: { $0.row == row.id }) {
                Button { model.take([u]) } label: { Chip(text: "+\(hoursText(u.hours)) h", color: Ink.link) }.buttonStyle(.plain).padding(.horizontal, 4).help("New since this row was filled in:\n\(u.about)\nClick to add it.").accessibilityLabel("Add \(hoursText(u.hours)) new hours")
            } else if row.guess { Chip(text: "estimate", color: Ink.needs).padding(.horizontal, 4).help("Worked out from your sessions and commits. Change the hours, or click to keep them as they are.").onTapGesture { set { $0.guess = false } } }
            TextField("0", text: $hours).multilineTextAlignment(.center).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong)
                .box(wrong: !hours.isEmpty && readHours(hours) == nil || hours.isEmpty && !row.name.isEmpty, always: hours.isEmpty).frame(width: 70).accessibilityLabel("Hours")
                .onChange(of: hours) { _, t in let h = readHours(t); if h != row.hours, h != nil || t.isEmpty { set { $0.hours = h; $0.guess = false } } }
                .onChange(of: row.hours, initial: true) { _, h in if readHours(hours) != h { hours = h.map(hoursText) ?? "" } }
            TextField("", text: $rate).multilineTextAlignment(.center).font(.system(size: 13)).foregroundStyle(Ink.normal).box(wrong: Int(rate) == nil).frame(width: 64).accessibilityLabel("Rate per hour")
                .onChange(of: rate) { _, t in if let n = Int(t), n != row.rate { set { $0.rate = n } } }
                .onChange(of: row.rate, initial: true) { _, n in if Int(rate) != n { rate = String(n) } }
            Text(money(row.amount)).font(.system(size: 13, weight: .semibold)).foregroundStyle(row.amount == 0 ? Ink.quiet : Ink.strong).frame(width: 84, alignment: .trailing)
            IconButton(icon: "xmark", name: "Remove this row") { model.removeRow(row.id) }.opacity(on ? 1 : 0.45).padding(.horizontal, 7)
        }.frame(height: RowsCard.height).background(dragged ? Color(white: 0.2) : on ? Color.white.opacity(0.03) : .clear).onHover { on = $0 }
        .contextMenu { Button("Move up") { model.move(row.id, by: -1) }; Button("Move down") { model.move(row.id, by: 1) }; Divider(); Button("Remove") { model.removeRow(row.id) } }
    }
    private func set(_ f: (inout Row) -> Void) { model.edit { v in if let i = v.rows.firstIndex(where: { $0.id == row.id }) { f(&v.rows[i]) } } }
}

/// Work from sessions, commits and the calendar that isn't on an invoice yet.
private struct FindsCard: View {
    @ObservedObject var model: Model
    let v: Invoice
    var body: some View {
        VStack(spacing: 4) {
            Heading(text: "Found since \(v.start.short())", note: model.reading ? "Looking…" : "") {
                if model.finds.count > 1 { LinkText(text: "Add all") { model.addAll() } }
            }
            Card {
                ForEach(Array(model.finds.enumerated()), id: \.element.id) { i, f in
                    if i > 0 { Line(inset: 44) }
                    FindRow(model: model, f: f)
                }
                if model.finds.isEmpty {
                    Text(model.roots.isEmpty ? "Choose your work folders in Settings, and your work shows up here." : model.reading ? "Reading your sessions and commits" : model.updates.isEmpty ? "Everything found is on the invoice." : "Nothing else. The new hours belong to the rows above.")
                        .font(.system(size: 12.5)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 14).frame(height: 42)
                }
                if !model.calendarOn {
                    Line(inset: 44)
                    HStack(spacing: 10) {
                        Image(systemName: "calendar").foregroundStyle(Ink.quiet).frame(width: 20)
                        Text(model.calendarRefused ? "Paperwork isn't allowed to read your calendar" : "Meetings from your calendar").font(.system(size: 12.5)).foregroundStyle(Ink.quiet)
                        Spacer()
                        LinkText(text: model.calendarRefused ? "Allow it" : "Connect") { model.connectCalendar() }
                    }.padding(.horizontal, 14).frame(height: 40)
                }
            }
        }
    }
}

private struct FindRow: View {
    @ObservedObject var model: Model
    let f: Find
    @State private var on = false
    private var opened: Bool { model.openedFind == f.id }
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: f.kind == .work ? "hammer.fill" : "calendar").font(.system(size: 12)).foregroundStyle(f.kind == .work ? Ink.link : Ink.good).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    Text(f.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong).lineLimit(1)
                    Text(f.about).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold)).foregroundStyle(Ink.quiet).rotationEffect(.degrees(opened ? 180 : 0)).opacity(on || opened ? 1 : 0.5)
                Spacer()
                Text((f.kind == .work ? "about " : "") + hoursText(f.hours) + " h").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.normal)
                Pill(text: "Add", icon: "plus") { model.add(f) }
            }.padding(.horizontal, 14).frame(height: 50).contentShape(Rectangle()).onTapGesture { model.openedFind = opened ? nil : f.id }.background(Color.white.opacity(on ? 0.03 : 0)).onHover { on = $0 }
            if opened {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(f.parts, id: \.key) { p in
                        HStack(alignment: .top, spacing: 10) {
                            Text(p.day.short()).frame(width: 50, alignment: .leading).foregroundStyle(Ink.normal)
                            Text(hoursText((p.hours * 10).rounded() / 10) + " h").frame(width: 44, alignment: .leading).foregroundStyle(Ink.normal)
                            VStack(alignment: .leading, spacing: 2) {
                                ForEach(p.notes.suffix(4).reversed(), id: \.self) { Text($0).lineLimit(1) }
                                if p.notes.count > 4 { Text("and \(p.notes.count - 4) more") }
                                if p.notes.isEmpty { Text(f.kind == .work ? "Sessions without commits" : "From your calendar") }
                            }.foregroundStyle(Ink.quiet)
                        }.font(.system(size: 11.5))
                    }
                    LinkText(text: "Never suggest this", color: Ink.quiet) { model.hidden.insert(f.id) }
                }.frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 44).padding(.trailing, 14).padding(.bottom, 12)
            }
        }
    }
}

private struct Bottom: View {
    @ObservedObject var model: Model
    let v: Invoice
    @State private var sentAt = Date.distantPast
    var body: some View {
        VStack(spacing: 0) {
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 5) {
                        Text(hoursText(v.hours) + " h").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong).fixedSize()
                        if let u = model.details.usualHours, !v.imported { Text(v.hours > u ? "\(hoursText(v.hours - u)) h over your usual \(hoursText(u))" : "of your usual \(hoursText(u))").font(.system(size: 12)).foregroundStyle(v.hours > u ? Ink.needs : Ink.quiet).lineLimit(1).fixedSize() }
                    }
                    if let u = model.details.usualHours, u > 0, !v.imported { Progress(part: v.hours / u, color: v.hours > u ? Ink.needs : Ink.good).frame(minWidth: 120, maxWidth: 190) }
                }
                Spacer(minLength: 0)
                Text(money(v.total)).font(.system(size: 20, weight: .bold)).foregroundStyle(Ink.strong).fixedSize()
                if v.isChanged { LinkText(text: "Undo changes", color: Ink.quiet) { model.backToSaved() } }
                if v.imported { EmptyView() }
                else if v.saved != nil, !v.isChanged {
                    Pill(text: "Show in Finder", icon: "folder", large: true) { model.reveal(v) }
                    // It is where "Save PDF" was, so a double click on that one does nothing here.
                    if v.sent == nil { Pill(text: "I sent it", icon: "paperplane.fill", look: .main, large: true) { if Date().timeIntervalSince(v.saved?.at ?? .distantPast) > 1 { model.markSent(); sentAt = Date() } }.padding(.leading, -6) }
                    // And this one is where "I sent it" was.
                    else if v.paid == nil { Pill(text: "It's paid", icon: "checkmark", look: .main, large: true) { if Date().timeIntervalSince(sentAt) > 1 { model.markPaid(v.id) } }.padding(.leading, -6) }
                    else if let d = v.paid { HStack(spacing: 8) { Text("Paid on").font(.system(size: 12)).foregroundStyle(Ink.quiet).fixedSize(); DayField(day: d, name: "Paid on") { x in model.edit { $0.paid = min(x, .today) } } } }
                }
                else { Pill(text: v.saved == nil ? "Save PDF" : "Save again", icon: "arrow.down.doc", look: .main, large: true) { model.savePDF() } }
            }.padding(.horizontal, 20).frame(height: 62)
        }.background(Ink.side)
    }
}

// MARK: The page as it will look

private struct Preview: View {
    let data: Data
    var body: some View {
        GeometryReader { g in
            ScrollView {
                VStack(spacing: 14) {
                    let d = CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init)
                    let w = g.size.width - 36
                    ForEach(1..<(max(1, d?.numberOfPages ?? 0) + 1), id: \.self) { n in
                        PaperView(page: d?.page(at: n)).frame(width: w, height: w * Page.size.height / Page.size.width).shadow(color: .black.opacity(0.4), radius: 8, y: 3)
                    }
                }.padding(18)
            }
        }.background(Color(white: 0.16)).accessibilityLabel("Preview of the PDF")
    }
}
private struct PaperView: NSViewRepresentable {
    let page: CGPDFPage?
    final class Paper: NSView {
        var page: CGPDFPage? { didSet { needsDisplay = true } }
        override func draw(_ r: NSRect) {
            guard let c = NSGraphicsContext.current?.cgContext else { return }
            NSColor.white.setFill(); bounds.fill()
            guard let page else { return }
            let b = page.getBoxRect(.mediaBox); c.interpolationQuality = .high
            c.scaleBy(x: bounds.width / b.width, y: bounds.height / b.height); c.drawPDFPage(page)
        }
    }
    func makeNSView(context: Context) -> Paper { let v = Paper(); v.page = page; return v }
    func updateNSView(_ v: Paper, context: Context) { v.page = page }
}
