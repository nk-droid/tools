import SwiftUI

struct ProfilePage: View {
    @ObservedObject var profile: ProfileModel
    let settings: () -> Void
    var body: some View {
        if profile.saved.paths.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "person.text.rectangle").font(.system(size: 34)).foregroundStyle(Ink.quiet)
                Text("Where is your profile?").font(.system(size: 18, weight: .semibold)).foregroundStyle(Ink.strong)
                Text("Choose the folders of your portfolio, resumes, LinkedIn texts and GitHub profile.").font(.system(size: 13)).foregroundStyle(Ink.quiet)
                Pill(text: "Choose folders", look: .main, large: true, action: settings).padding(.top, 6)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 0) {
                if let p = profile.previewed { PreviewView(profile: profile, place: p).frame(minWidth: 480, maxWidth: .infinity) } else { ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack { Text("Profile").font(.system(size: 22, weight: .bold)).foregroundStyle(Ink.strong); Spacer(); if !profile.working.isEmpty { ProgressView().controlSize(.small); Text(profile.working).font(.system(size: 12)).foregroundStyle(Ink.quiet) } }.frame(height: 34)
                        Outgoing(profile: profile)
                        ToFix(profile: profile)
                        Drafts(profile: profile)
                        Stale(profile: profile)
                        Grid(profile: profile)
                        Fresh(profile: profile)
                    }.padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 24)
                }.frame(minWidth: 480, maxWidth: .infinity).onAppear { profile.looked() } }
                // A preview without a change has all the room.
                if profile.previewed == nil || profile.pick != nil {
                    Rectangle().fill(Ink.line).frame(width: 1)
                    Side(profile: profile).frame(width: 450).background(Ink.side)
                }
            }
            .confirmationDialog(profile.asksPublish.map { "Publish \($0.name)?" } ?? "", isPresented: Binding(get: { profile.asksPublish != nil }, set: { if !$0 { profile.asksPublish = nil } }), presenting: profile.asksPublish) { p in
                Button("Publish") { profile.publish(p) }
            } message: { p in Text("This pushes to GitHub, where everyone can see it.\n" + (p.files.isEmpty ? "" : "\nCommit: \(p.message)\n" + p.files.joined(separator: "\n")) + (p.ahead > 0 ? "\n\(count(p.ahead, "commit")) made earlier go out too." : "") + (p.others > 0 ? "\n\(count(p.others, "other changed file")) that Paperwork didn't change left out." : "")) }
        }
    }
}

/// Changes that are made here but nobody can see yet.
private struct Outgoing: View {
    @ObservedObject var profile: ProfileModel
    var body: some View {
        if !profile.publish.isEmpty || !profile.toPaste.isEmpty || !profile.gone.isEmpty {
            VStack(spacing: 4) {
                Heading(text: "Not public yet", color: Ink.needs)
                Card {
                    ForEach(Array(profile.publish.enumerated()), id: \.element.id) { i, p in
                        if i > 0 { Line(inset: 44) }
                        item("arrow.up.circle.fill", p.name, p.behind ? "GitHub has newer changes. Pull them first" : p.files.isEmpty ? "\(count(p.ahead, "commit")) to push" : "\(count(p.files.count, "changed file")): \(p.message)") {
                            Pill(text: "Publish", icon: "arrow.up", look: .main) { profile.asksPublish = p }.disabled(p.behind || !profile.working.isEmpty)
                        }
                    }
                    ForEach(Array(profile.toPaste.enumerated()), id: \.element.id) { i, w in
                        if i > 0 || !profile.publish.isEmpty { Line(inset: 44) }
                        item("doc.on.clipboard.fill", "\(w.name) on LinkedIn", "Copy each part, and paste it there") {
                            Menu("Copy") {
                                Button("Name") { profile.copy(w.kicker.isEmpty ? w.name : "\(w.name): \(w.kicker)", "name") }
                                Button("Description") { profile.copy(w.post, "description") }
                                Button("Skills") { profile.copy(w.skills.joined(separator: ", "), "skills") }
                                if w.showsLink, !w.link.isEmpty { Button("Link") { profile.copy(w.link, "link") } }
                            } primaryAction: { profile.copy(w.post, "description") }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 12, weight: .semibold))
                            Pill(text: "Done", icon: "checkmark") { profile.pasted(w.id) }
                        }
                    }
                    ForEach(Array(profile.gone.enumerated()), id: \.element) { i, n in
                        if i > 0 || !profile.publish.isEmpty || !profile.toPaste.isEmpty { Line(inset: 44) }
                        item("minus.circle.fill", "Remove \(n) on LinkedIn", "LinkedIn doesn't let programs do it") {
                            LinkText(text: "Open LinkedIn") { NSWorkspace.shared.open(profile.linkedInPage) }
                            Pill(text: "Done", icon: "checkmark") { profile.removedThere(n) }
                        }
                    }
                }
            }
        }
    }
    private func item<C: View>(_ icon: String, _ title: String, _ text: String, @ViewBuilder _ end: () -> C) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).font(.system(size: 14)).foregroundStyle(Ink.needs).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) { Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong); Text(text).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1) }
            Spacer(); end()
        }.padding(.horizontal, 14).frame(height: 52)
    }
}

private struct ToFix: View {
    @ObservedObject var profile: ProfileModel
    var body: some View {
        let l = profile.mismatches
        if !l.isEmpty {
            VStack(spacing: 4) {
                Heading(text: "Doesn't agree", note: "\(l.count)", color: Ink.needs)
                Card {
                    ForEach(Array(l.enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Line(inset: 44) }
                        HStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Ink.needs).frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) { Text(m.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong).lineLimit(1); Text(m.detail).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1) }
                            Spacer()
                            LinkText(text: "That's fine", color: Ink.quiet) { profile.isFine(m) }
                            switch m.fix {
                            case .addTo: Pill(text: "Add it…") { profile.pick = .mismatch(m.id) }
                            case .writeUp(let n): if profile.writing.keys.contains(where: { same(($0 as NSString).lastPathComponent, n) }) { ProgressView().controlSize(.small) } else { Pill(text: "Write it up", icon: "sparkles") { profile.fix(m) } }
                            case .rebuild: Pill(text: "Make the PDF") { profile.fix(m) }.disabled(!profile.working.isEmpty)
                            case .none: EmptyView()
                            }
                        }.padding(.horizontal, 14).frame(height: 52).background(Color.white.opacity(profile.pick == .mismatch(m.id) ? 0.06 : 0))
                    }
                }
            }
        }
    }
}

private struct Drafts: View {
    @ObservedObject var profile: ProfileModel
    var body: some View {
        if !profile.drafts.isEmpty {
            VStack(spacing: 4) {
                Heading(text: "Waiting for your OK", color: Ink.link)
                Card {
                    ForEach(Array(profile.drafts.enumerated()), id: \.element.id) { i, w in
                        if i > 0 { Line(inset: 44) }
                        HStack(spacing: 10) {
                            Image(systemName: "sparkles").font(.system(size: 13)).foregroundStyle(Ink.link).frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) { Text(w.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong); Text(w.update.map { "New words, after \(count($0.commits, "commit")) since \($0.since.short())" } ?? w.kicker).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1) }
                            Spacer(); LinkText(text: "Discard", color: Ink.quiet) { profile.discard(w.id) }
                        }.padding(.horizontal, 14).frame(height: 50).contentShape(Rectangle()).onTapGesture { profile.pick = .draft(w.id) }.background(Color.white.opacity(profile.pick == .draft(w.id) ? 0.06 : 0))
                    }
                }
            }
        }
    }
}

/// Projects that can do more now than their words say.
private struct Stale: View {
    @ObservedObject var profile: ProfileModel
    var body: some View {
        let l = profile.outdated
        if !l.isEmpty {
            VStack(spacing: 4) {
                Heading(text: "Changed since you wrote about \(l.count == 1 ? "it" : "them")", note: l.count > 1 ? "\(l.count)" : "", color: Ink.needs)
                Card {
                    ForEach(Array(l.enumerated()), id: \.element.id) { i, o in
                        if i > 0 { Line(inset: 44) }
                        HStack(spacing: 10) {
                            Image(systemName: "clock.arrow.circlepath").font(.system(size: 13)).foregroundStyle(Ink.needs).frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) { Text(o.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong).lineLimit(1); Text(o.about).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1) }.help("\(o.added.count) of them add something. The last ones:\n" + o.added.prefix(8).joined(separator: "\n"))
                            Spacer()
                            if let since = profile.writing[o.id] { Writing(since: since) { profile.stop(o.id) } } else {
                                LinkText(text: "That's fine", color: Ink.quiet) { profile.isRight(o.name) }.help("Until it has changed a lot again")
                                Pill(text: "Write an update", icon: "sparkles") { profile.update(o) }
                            }
                        }.padding(.horizontal, 14).frame(height: 52)
                    }
                }
            }
        }
    }
}

/// While Claude Code writes.
private struct Writing: View {
    let since: Date, stop: () -> Void
    var body: some View {
        ProgressView().controlSize(.small)
        TimelineView(.periodic(from: since, by: 1)) { t in Text("Writing, \(max(0, Int(t.date.timeIntervalSince(since)))) s").font(.system(size: 12)).foregroundStyle(Ink.quiet).monospacedDigit() }
        LinkText(text: "Stop", action: stop)
    }
}

/// Which project is where.
private struct Grid: View {
    @ObservedObject var profile: ProfileModel
    @State private var width = 0.0
    var body: some View {
        let l = profile.places, column = width == 0 ? 66 : min(66, max(40, (width - 32 - 124) / Double(max(1, l.count))))       // the names need some room
        var seen = Set<String>()
        let names = l.flatMap(\.projects).map(\.title).filter { seen.insert(bare($0)).inserted }
        VStack(spacing: 4) {
            Heading(text: "What is where") { if let p = l.first(where: { $0.kind == .resume }) ?? l.first(where: ProfileModel.canPreview) { LinkText(text: "Preview") { profile.preview = p.id } } }
            Card {
                HStack(spacing: 0) {
                    Text("Project").padding(.leading, 14); Spacer()
                    ForEach(l) { p in
                        Head(place: p, name: short(p), width: column) { if ProfileModel.canPreview(p) { profile.preview = p.id } else { profile.openFile(p.path) } }
                    }
                    Color.clear.frame(width: 26)
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet).padding(.trailing, 6).frame(height: 36)
                ForEach(names, id: \.self) { n in
                    Line(inset: 0)
                    HStack(spacing: 0) {
                        Text(n).font(.system(size: 13)).foregroundStyle(Ink.normal).lineLimit(1).padding(.leading, 14); Spacer()
                        ForEach(l) { p in
                            if let s = p.shows(n) { Mark(shown: s, place: p.name, width: column) { profile.askRemove(n, from: p.id) } }
                            else { Image(systemName: "circle").font(.system(size: 8, weight: .semibold)).foregroundStyle(Ink.quiet.opacity(0.35)).frame(width: column).help("Not on \(p.name)").accessibilityLabel("Not on \(p.name)") }
                        }
                        IconButton(icon: "xmark", name: "Remove \(n)") { profile.askRemove(n) }.frame(width: 26)
                    }.padding(.trailing, 6).frame(height: 32).background(Color.white.opacity(profile.pick == .remove(n) ? 0.06 : 0))
                }
            }.onGeometryChange(for: Double.self) { $0.size.width } action: { width = $0 }
        }
    }
    private func short(_ p: Place) -> String { p.kind == .resume && p.name.count > 11 ? p.name.split(separator: " ").prefix(p.name.count > 16 ? 1 : 2).joined(separator: " ") : p.name }
}

/// The name of a place, which opens it.
private struct Head: View {
    let place: Place, name: String, width: Double, open: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: open) {
            VStack(spacing: 1) { Text(name).lineLimit(1).minimumScaleFactor(0.7); if place.kind == .resume { Text("resume").font(.system(size: 9)).opacity(0.7) } }.foregroundStyle(over ? Ink.link : Ink.quiet).padding(.horizontal, 2).frame(width: width, height: 34).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help(place.name + (place.changed.map { ", changed \(Day($0).short())" } ?? "") + (ProfileModel.canPreview(place) ? "\nClick to see it" : "\nClick to open the file")).accessibilityLabel(ProfileModel.canPreview(place) ? "Preview \(ProfileModel.title(place))" : "Open the file of \(place.name)")
    }
}

/// A project in one place. Under the pointer it offers to remove it.
private struct Mark: View {
    let shown: Bool, place: String, width: Double, remove: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: remove) {
            Image(systemName: over ? "minus.circle.fill" : shown ? "checkmark.circle.fill" : "eye.slash").font(.system(size: over ? 13 : 12, weight: .semibold))
                .foregroundStyle(over ? Ink.low : shown ? Ink.good : Ink.quiet.opacity(0.8)).frame(width: width, height: 30).contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help((shown ? "On \(place)" : "In the file of \(place), but hidden") + "\nClick to remove it there").accessibilityLabel(shown ? "On \(place), remove" : "Hidden on \(place), remove")
    }
}

private struct Fresh: View {
    @ObservedObject var profile: ProfileModel
    @State private var all = false
    var body: some View {
        let l = profile.fresh
        if !l.isEmpty {
            VStack(spacing: 4) {
                Heading(text: "Not on your profile", note: "\(l.count)") { if l.count > 5 { LinkText(text: all ? "Show fewer" : "Show all") { all.toggle() } } }
                Card {
                    ForEach(Array(l.prefix(all ? 100 : 5).enumerated()), id: \.element.id) { i, r in
                        if i > 0 { Line(inset: 44) }
                        HStack(spacing: 10) {
                            Image(systemName: "folder.fill").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(r.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong).lineLimit(1)
                                Text("\(count(r.commits, "commit")), last \(r.last.short())" + (r.about.isEmpty ? "" : ". " + r.about)).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1)
                            }
                            Spacer()
                            if let since = profile.writing[r.path] { Writing(since: since) { profile.stop(r.path) } } else {
                                LinkText(text: "Leave out", color: Ink.quiet) { profile.leaveOut(r.path) }
                                Pill(text: "Write it up", icon: "sparkles") { profile.write(r) }
                            }
                        }.padding(.horizontal, 14).frame(height: 52)
                    }
                }
            }
        }
    }
}

// MARK: The right side

private struct Side: View {
    @ObservedObject var profile: ProfileModel
    var body: some View {
        switch profile.pick {
        case .draft(let id): if let w = profile.saved.drafts.first(where: { $0.id == id }) { DraftView(profile: profile, w: w) } else { empty }
        case .mismatch(let id):
            if let m = profile.mismatches.first(where: { $0.id == id }), case .addTo(let place, let project) = m.fix, let p = profile.places.first(where: { $0.id == place }), let (_, t) = profile.fromPortfolio(project, to: p) {
                VStack(alignment: .leading, spacing: 14) {
                    HStack { Text("Add \(project) to \(p.name)").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong).lineLimit(1); Spacer(); PreviewPill(profile: profile, place: p, all: [p]) }
                    Text("In the words of your portfolio. You can change the file afterwards.").font(.system(size: 12.5)).foregroundStyle(Ink.quiet)
                    ScrollView { ChangeView(old: p.text, new: t, path: p.path) }
                    HStack { Spacer(); Pill(text: "Cancel", look: .quiet, large: true) { profile.pick = nil }; Pill(text: "Add it", look: .main, large: true) { profile.fix(m) }.disabled(!profile.working.isEmpty) }
                }.padding(20)
            } else { empty }
        case .remove(let n): RemoveView(profile: profile, name: n)
        case .removed(let n): LeftView(profile: profile, name: n)
        case nil: empty
        }
    }
    private var empty: some View {
        VStack(spacing: 8) {
            Image(systemName: "text.badge.checkmark").font(.system(size: 28)).foregroundStyle(Ink.quiet)
            Text("Pick something to see its changes here").font(.system(size: 13)).foregroundStyle(Ink.quiet)
            Text("No file changes until you approve it.").font(.system(size: 12)).foregroundStyle(Ink.quiet.opacity(0.8))
        }.frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct DraftView: View {
    @ObservedObject var profile: ProfileModel
    let w: WriteUp
    private var places: [Place] { profile.places.filter(w.canGo) }
    private var place: Place? { places.first { $0.id == profile.shownPlace } ?? places.first }
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if let u = w.update {
                    HStack { Text("Update \(w.name)").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong).lineLimit(1); Spacer(); PreviewPill(profile: profile, place: place, all: places.filter { w.places.contains($0.id) }) }
                    if !u.news.isEmpty { Text("\(Text("New since \(u.since.short()):").foregroundStyle(Ink.normal)) \(u.news.joined(separator: ", "))").font(.system(size: 12)).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }
                } else { HStack { TextField("Name", text: bind(\.name)).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong).box().padding(.leading, -8); PreviewPill(profile: profile, place: place, all: places.filter { w.places.contains($0.id) }) } }
                Flow {
                    ForEach(places) { p in PlaceTab(name: p.name + (p.kind == .resume ? " resume" : ""), on: w.places.contains(p.id), shown: p.id == place?.id) { profile.shownPlace = p.id } toggle: { profile.edit(w.id) { if $0.places.remove(p.id) == nil { $0.places.insert(p.id) } }; profile.shownPlace = p.id } }
                }
                if !w.unproven.isEmpty {
                    HStack(spacing: 8) { Image(systemName: "exclamationmark.triangle.fill"); Text("Check \(w.unproven.joined(separator: ", ")). It isn't in the project's own files"); Spacer(); LinkText(text: "It's right") { profile.edit(w.id) { $0.unproven = [] } } }.font(.system(size: 12)).foregroundStyle(Ink.needs)
                }
            }.padding(20).padding(.bottom, -6).frame(maxWidth: .infinity, alignment: .leading)
            if let p = place {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        fields(p)
                        if !w.link.isEmpty, w.update == nil {
                            HStack(spacing: 6) { Toggle("", isOn: Binding(get: { w.showsLink }, set: { v in profile.edit(w.id) { $0.showsLink = v } })).toggleStyle(.switch).controlSize(.mini).labelsHidden(); Text("Show the link").foregroundStyle(Ink.normal); Text(w.link.replacingOccurrences(of: "https://", with: "")).foregroundStyle(Ink.quiet).lineLimit(1).truncationMode(.middle) }.font(.system(size: 12)).help("Only if the repository is public")
                        }
                        if w.places.contains(p.id) {
                            Heading(text: "What changes in \((p.path as NSString).lastPathComponent)").padding(.horizontal, -4).padding(.top, 4)
                            if let n = Insert.new(w, p) { ChangeView(old: p.text, new: n, path: p.path) } else { Text(w.update == nil ? "Couldn't find the list of projects in this file" : "Couldn't find its words in this file. Change it by hand").font(.system(size: 12)).foregroundStyle(Ink.needs) }
                        } else { LinkText(text: w.update == nil ? "Add it here too" : "Change it here too") { profile.edit(w.id) { $0.places.insert(p.id) } } }
                    }.padding(.horizontal, 20).padding(.vertical, 10)
                }
            }
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack {
                Text(w.places.isEmpty ? "Choose where it goes" : "\(w.update == nil ? "Goes to" : "Changes") \(count(w.places.count, "place")) on this Mac").font(.system(size: 12)).foregroundStyle(Ink.quiet)
                Spacer()
                Pill(text: "Approve", icon: "checkmark", look: .main, large: true) { profile.approve(w.id) }.disabled(w.places.isEmpty || !profile.working.isEmpty)
            }.padding(.horizontal, 20).frame(height: 62)
        }
    }
    @ViewBuilder private func fields(_ p: Place) -> some View {
        switch p.kind {
        case .portfolio:
            text("Short name", \.kicker); text("Description", \.about, lines: 2, most: 190); list("Points", \.points, most: 200); words("Built with", \.stack); if w.update == nil { text("Date", \.dates) }
        case .resume:
            text("Short name", \.[kicker: p.id]); list("Points", \.[points: p.id], most: 280); text("Date", \.[dates: p.id])
            if w.update == nil { HStack(spacing: 8) {
                Text("In place of").foregroundStyle(Ink.quiet)
                Menu(w.instead[p.id] ?? "Nothing, add it at the end") {
                    Button("Nothing, add it at the end") { profile.edit(w.id) { $0.instead[p.id] = nil } }
                    ForEach(p.projects.filter { !$0.hidden }.map(\.title), id: \.self) { t in Button(t) { profile.edit(w.id) { $0.instead[p.id] = t } } }
                }.menuStyle(.borderlessButton).fixedSize()
            }.font(.system(size: 12.5)) }
        case .linkedin: text("Short name", \.kicker); text("Description", \.post, lines: 8, most: 2000); words("Skills", \.skills); text("Date", \.[dates: p.id])
        case .github: text("Line", \.line, lines: 2, most: 190)
        }
    }
    private func bind(_ k: WritableKeyPath<WriteUp, String>) -> Binding<String> { Binding(get: { w[keyPath: k] }, set: { v in profile.edit(w.id) { $0[keyPath: k] = v } }) }
    private func label(_ s: String, _ n: Int, _ most: Int?) -> some View { HStack { Text(s); Spacer(); if let most, n * 10 > most * 8 { Text("\(n) of \(most)").foregroundStyle(n > most ? Ink.needs : Ink.quiet.opacity(0.7)) } }.font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet) }
    private func text(_ name: String, _ k: WritableKeyPath<WriteUp, String>, lines: Int = 1, most: Int? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) { label(name, w[keyPath: k].count, most); TextField("", text: bind(k), axis: lines > 1 ? .vertical : .horizontal).lineLimit(lines...max(lines, 18)).font(.system(size: 12.5)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel(name) }
    }
    private func list(_ name: String, _ k: WritableKeyPath<WriteUp, [String]>, most: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(w[keyPath: k].enumerated()), id: \.offset) { i, s in
                if i == 0 || s.count * 10 > most * 8 { label(i == 0 ? name : "", s.count, most) }
                HStack(alignment: .top, spacing: 2) {
                    TextField("", text: Binding(get: { i < w[keyPath: k].count ? w[keyPath: k][i] : "" }, set: { v in profile.edit(w.id) { if i < $0[keyPath: k].count { $0[keyPath: k][i] = v } } }), axis: .vertical).lineLimit(2...8).font(.system(size: 12.5)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel("\(name) \(i + 1)")
                    IconButton(icon: "xmark", name: "Remove this point") { profile.edit(w.id) { if i < $0[keyPath: k].count { $0[keyPath: k].remove(at: i) } } }
                }
            }
            LinkText(text: "Add a point") { profile.edit(w.id) { $0[keyPath: k].append("") } }
        }
    }
    private func words(_ name: String, _ k: WritableKeyPath<WriteUp, [String]>) -> some View {
        VStack(alignment: .leading, spacing: 4) { label(name, 0, nil); TextField("", text: Binding(get: { w[keyPath: k].joined(separator: ", ") }, set: { v in profile.edit(w.id) { $0[keyPath: k] = v.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) } } }), axis: .vertical).font(.system(size: 12.5)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel(name) }
    }
}

/// What goes when a project is removed, place by place.
private struct RemoveView: View {
    @ObservedObject var profile: ProfileModel
    let name: String
    var body: some View {
        let l = profile.places.filter { $0.shows(name) != nil }, picked = l.filter { profile.removeFrom.contains($0.id) }
        let place = l.first { $0.id == profile.shownPlace } ?? picked.first ?? l.first, repos = (profile.reach?.repos.values.sorted(by: >) ?? [])
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack { Text("Remove \(name)").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong).lineLimit(1); Spacer(); PreviewPill(profile: profile, place: place, all: picked); IconButton(icon: "xmark", name: "Close") { profile.pick = nil } }
                Text("Choose where. Click a name to see what goes.").font(.system(size: 12.5)).foregroundStyle(Ink.quiet)
                Flow { ForEach(l) { p in PlaceTab(name: p.name + (p.kind == .resume ? " resume" : ""), on: profile.removeFrom.contains(p.id), shown: p.id == place?.id, mark: "minus.circle.fill", color: Ink.low, says: "removed there") { profile.shownPlace = p.id } toggle: { profile.toggleRemove(p.id) } } }
            }.padding(20).padding(.bottom, -6).frame(maxWidth: .infinity, alignment: .leading)
            ScrollView {
                VStack(alignment: .leading, spacing: 10) {
                    if let p = place {
                        Heading(text: "What changes in \((p.path as NSString).lastPathComponent)").padding(.horizontal, -4)
                        if Remove.isOnly(name, p) { Text("It's the only project there, so change this file by hand.").font(.system(size: 12)).foregroundStyle(Ink.needs) }
                        else if let t = Remove.new(name, p) { ChangeView(old: p.text, new: t, path: p.path) }
                        else { Text("Couldn't find where it ends in this file. Change it by hand.").font(.system(size: 12)).foregroundStyle(Ink.needs) }
                        if p.kind == .resume { hint("The PDF is made again, with its copies on your site.") }
                        if p.kind == .linkedin, p.shows(name) == true { hint("On LinkedIn itself you remove it by hand. You're reminded until it's done.") }
                    }
                    if let m = profile.reach?.mentions, !m.isEmpty { Mentions(title: "It will still be named in", files: m).padding(.top, 6) }
                }.padding(.horizontal, 20).padding(.vertical, 10)
            }
            Rectangle().fill(Ink.line).frame(height: 1)
            VStack(alignment: .leading, spacing: 10) {
                Text(picked.isEmpty ? "Choose where" : profile.reach == nil ? "Looking" : repos.isEmpty ? "Changes files on this Mac only" : "Publishing pushes \(repos.joined(separator: " and ")) to GitHub").font(.system(size: 12)).foregroundStyle(Ink.quiet).lineLimit(1)
                HStack(spacing: 8) {
                    Spacer()
                    Group {
                        if repos.isEmpty { Pill(text: "Remove", icon: "minus", look: .main, large: true) { profile.remove(publish: false) } }
                        else {
                            Pill(text: "Only on this Mac", large: true) { profile.remove(publish: false) }.help("You can publish it later")
                            Pill(text: "Remove and publish", icon: "arrow.up", look: .main, large: true) { profile.remove(publish: true) }.help("Also commits and pushes to GitHub, where everyone can see it")
                        }
                    }.disabled(picked.isEmpty || profile.reach == nil || !profile.working.isEmpty)
                }
            }.padding(.horizontal, 20).padding(.vertical, 14)
        }
    }
    private func hint(_ s: String) -> some View { Text(s).font(.system(size: 12)).foregroundStyle(Ink.quiet) }
}

/// Files that name a project outside of the lists.
private struct Mentions: View {
    let title: String, files: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Heading(text: title).padding(.horizontal, -4)
            Flow { ForEach(files, id: \.self) { f in ChipButton(text: (f as NSString).lastPathComponent, icon: "arrow.up.forward") { NSWorkspace.shared.open(URL(fileURLWithPath: f)) }.help(tilde(f)) } }
            Text("Paperwork doesn't change these. Click one to open it.").font(.system(size: 12)).foregroundStyle(Ink.quiet)
        }
    }
}

/// After it was removed, when there is something left to do by hand.
private struct LeftView: View {
    @ObservedObject var profile: ProfileModel
    let name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Removed \(name)").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong)
            Mentions(title: "Still named in", files: profile.reach?.mentions ?? [])
            Spacer()
            HStack { Spacer(); Pill(text: "Done", icon: "checkmark", large: true) { profile.pick = nil } }
        }.padding(20).frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// A place in a draft: the circle says whether it goes there, the name shows its words.
private struct PlaceTab: View {
    let name: String, on: Bool, shown: Bool
    var mark = "checkmark.circle.fill", color = Ink.good, says = "goes there"
    let show: () -> Void, toggle: () -> Void
    var body: some View {
        HStack(spacing: 5) {
            Button(action: toggle) { Image(systemName: on ? mark : "circle").font(.system(size: 12)).foregroundStyle(on ? color : Ink.quiet) }.buttonStyle(.plain).accessibilityLabel("\(name), \(on ? says : "not \(says)")")
            Button(action: show) { Text(name).font(.system(size: 12, weight: shown ? .semibold : .regular)).foregroundStyle(shown ? Ink.strong : Ink.normal) }.buttonStyle(.plain)
        }.padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(Color.white.opacity(shown ? 0.16 : 0.06)))
    }
}

private struct ChangeView: View {
    let old: String, new: String, path: String
    var body: some View {
        let l = Insert.changes(old, new)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(l) { c in
                HStack(alignment: .top, spacing: 8) { Text(c.added ? "+" : "−").frame(width: 8); Text(c.text.replacing(#/^\s+/#) { String(repeating: " ", count: min(8, $0.output.count)) }).fixedSize(horizontal: false, vertical: true); Spacer(minLength: 0) }
                    .font(.system(size: 11, design: .monospaced)).foregroundStyle(c.added ? Ink.good : Ink.low).padding(.horizontal, 10).padding(.vertical, 2.5).background((c.added ? Ink.good : Ink.low).opacity(0.08))
            }
            if l.isEmpty { Text("Nothing").font(.system(size: 12)).foregroundStyle(Ink.quiet).padding(10) }
        }.frame(maxWidth: .infinity, alignment: .leading).clipShape(RoundedRectangle(cornerRadius: 8)).textSelection(.enabled)
    }
}

/// In the settings.
struct ProfileFolders: View {
    @ObservedObject var profile: ProfileModel
    let wide: Bool
    var body: some View { if wide { columns { places } _: { projects } _: { hidden } } else { columns { places } _: { projects; hidden } } }
    private var places: some View {
        section("Where your profile is") {
            place("globe", "Portfolio", \.portfolio, "A site with src/data/projects.json"); place("doc.text", "Resumes", \.resumes, "A folder with .tex files"); place("text.bubble", "LinkedIn texts", \.linkedin, "A folder with 05-projects.md"); place("person.crop.square", "GitHub profile", \.github, "The repository with your profile README")
        }
    }
    private var projects: some View {
        section("Where your projects are") {
            let l = profile.saved.paths.projects
            if l.isEmpty { Text("No folder yet").font(.system(size: 13)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, minHeight: 44) }
            ForEach(l, id: \.self) { f in Setting(icon: "folder", name: f) { IconButton(icon: "xmark", name: "Remove \(f)") { profile.saved.paths.projects.removeAll { $0 == f }; profile.look() }.padding(.trailing, -6) } }
        } trailing: { LinkText(text: "Add a folder") { folder { let t = tilde($0); if !profile.saved.paths.projects.contains(t) { profile.saved.paths.projects.append(t) }; profile.look() } } }
    }
    private var hidden: some View {
        section("Not suggested any more") {
            let s = profile.saved
            Tags(icon: "eye.slash", name: "Projects", info: "Those you left out. Click the cross to have one suggested again.") {
                if s.leftOut.isEmpty { Text("None").foregroundStyle(Ink.quiet).frame(height: 24) }
                ForEach(s.leftOut, id: \.self) { r in Tag(text: (r as NSString).lastPathComponent) { profile.saved.leftOut.removeAll { $0 == r } } }
            }
            Setting(icon: "checkmark.circle", name: "Differences", info: "Those you marked as fine, between your portfolio, resumes and other places.") {
                Text(s.fine.isEmpty ? "None" : "\(s.fine.count)").foregroundStyle(Ink.quiet); if !s.fine.isEmpty { LinkText(text: "Show again") { profile.saved.fine = [] } }
            }
        }
    }
    private func place(_ icon: String, _ name: String, _ k: WritableKeyPath<ProfilePaths, String>, _ what: String) -> some View {
        FolderSetting(icon: icon, name: name, path: profile.saved.paths[keyPath: k], needs: what) { profile.saved.paths[keyPath: k] = $0; profile.look() }
    }
}
