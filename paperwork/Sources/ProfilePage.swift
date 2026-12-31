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
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack { Text("Profile").font(.system(size: 22, weight: .bold)).foregroundStyle(Ink.strong); Spacer(); if !profile.working.isEmpty { ProgressView().controlSize(.small); Text(profile.working).font(.system(size: 12)).foregroundStyle(Ink.quiet) } }.frame(height: 34)
                        Outgoing(profile: profile)
                        ToFix(profile: profile)
                        Drafts(profile: profile)
                        Grid(profile: profile)
                        Fresh(profile: profile)
                    }.padding(.horizontal, 20).padding(.top, 28).padding(.bottom, 24)
                }.frame(minWidth: 480, maxWidth: .infinity)
                Rectangle().fill(Ink.line).frame(width: 1)
                Side(profile: profile).frame(width: 450).background(Ink.side)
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
        if !profile.publish.isEmpty || !profile.toPaste.isEmpty {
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
                            VStack(alignment: .leading, spacing: 2) { Text(w.name).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong); Text(w.kicker).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1) }
                            Spacer(); LinkText(text: "Discard", color: Ink.quiet) { profile.discard(w.id) }
                        }.padding(.horizontal, 14).frame(height: 50).contentShape(Rectangle()).onTapGesture { profile.pick = .draft(w.id) }.background(Color.white.opacity(profile.pick == .draft(w.id) ? 0.06 : 0))
                    }
                }
            }
        }
    }
}

/// Which project is where.
private struct Grid: View {
    @ObservedObject var profile: ProfileModel
    var body: some View {
        let l = profile.places
        var seen = Set<String>()
        let names = l.flatMap(\.projects).map(\.title).filter { seen.insert(bare($0)).inserted }
        VStack(spacing: 4) {
            Heading(text: "What is where")
            Card {
                HStack(spacing: 0) {
                    Text("Project").padding(.leading, 14); Spacer()
                    ForEach(l) { p in
                        VStack(spacing: 1) { Text(short(p)).lineLimit(1).minimumScaleFactor(0.8); if p.kind == .resume { Text("resume").font(.system(size: 9)).opacity(0.7) } }.frame(width: 66).help(p.name + (p.changed.map { ", changed \(Day($0).short())" } ?? "") + "\nClick to open the file").onTapGesture { NSWorkspace.shared.open(URL(fileURLWithPath: p.path)) }
                    }
                }.font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet).padding(.trailing, 8).frame(height: 36)
                ForEach(names, id: \.self) { n in
                    Line(inset: 0)
                    HStack(spacing: 0) {
                        Text(n).font(.system(size: 13)).foregroundStyle(Ink.normal).lineLimit(1).padding(.leading, 14); Spacer()
                        ForEach(l) { p in
                            let s = p.shows(n)
                            Image(systemName: s == true ? "checkmark.circle.fill" : s == false ? "eye.slash" : "circle").font(.system(size: s == nil ? 8 : 12, weight: .semibold))
                                .foregroundStyle(s == true ? Ink.good : Ink.quiet.opacity(s == nil ? 0.35 : 0.8)).frame(width: 66).help(s == true ? "On \(p.name)" : s == false ? "In the file of \(p.name), but hidden" : "Not on \(p.name)").accessibilityLabel(s == true ? "On \(p.name)" : s == false ? "Hidden on \(p.name)" : "Not on \(p.name)")
                        }
                    }.padding(.trailing, 8).frame(height: 32)
                }
            }
        }
    }
    private func short(_ p: Place) -> String { p.kind == .resume && p.name.count > 11 ? p.name.split(separator: " ").prefix(p.name.count > 16 ? 1 : 2).joined(separator: " ") : p.name }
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
                            if let since = profile.writing[r.path] {
                                ProgressView().controlSize(.small)
                                TimelineView(.periodic(from: since, by: 1)) { t in Text("Writing, \(max(0, Int(t.date.timeIntervalSince(since)))) s").font(.system(size: 12)).foregroundStyle(Ink.quiet).monospacedDigit() }
                                LinkText(text: "Stop") { profile.stop(r.path) }
                            } else {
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
                    Text("Add \(project) to \(p.name)").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong)
                    Text("In the words of your portfolio. You can change the file afterwards.").font(.system(size: 12.5)).foregroundStyle(Ink.quiet)
                    ScrollView { ChangeView(old: p.text, new: t, path: p.path) }
                    HStack { Spacer(); Pill(text: "Cancel", look: .quiet, large: true) { profile.pick = nil }; Pill(text: "Add it", look: .main, large: true) { profile.fix(m) }.disabled(!profile.working.isEmpty) }
                }.padding(20)
            } else { empty }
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
    private var place: Place? { profile.places.first { $0.id == profile.shownPlace } ?? profile.places.first }
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                TextField("Name", text: bind(\.name)).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong).box().padding(.leading, -8)
                Flow {
                    ForEach(profile.places) { p in PlaceTab(name: p.name + (p.kind == .resume ? " resume" : ""), on: w.places.contains(p.id), shown: p.id == place?.id) { profile.shownPlace = p.id } toggle: { profile.edit(w.id) { if $0.places.remove(p.id) == nil { $0.places.insert(p.id) } }; profile.shownPlace = p.id } }
                }
                if !w.unproven.isEmpty {
                    HStack(spacing: 8) { Image(systemName: "exclamationmark.triangle.fill"); Text("Check \(w.unproven.joined(separator: ", ")). It isn't in the project's own files"); Spacer(); LinkText(text: "It's right") { profile.edit(w.id) { $0.unproven = [] } } }.font(.system(size: 12)).foregroundStyle(Ink.needs)
                }
            }.padding(20).padding(.bottom, -6)
            if let p = place {
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        fields(p)
                        if !w.link.isEmpty, p.kind != .linkedin || true {
                            HStack(spacing: 6) { Toggle("", isOn: Binding(get: { w.showsLink }, set: { v in profile.edit(w.id) { $0.showsLink = v } })).toggleStyle(.switch).controlSize(.mini).labelsHidden(); Text("Show the link").foregroundStyle(Ink.normal); Text(w.link.replacingOccurrences(of: "https://", with: "")).foregroundStyle(Ink.quiet).lineLimit(1).truncationMode(.middle) }.font(.system(size: 12)).help("Only if the repository is public")
                        }
                        if w.places.contains(p.id) {
                            Heading(text: "What changes in \((p.path as NSString).lastPathComponent)").padding(.horizontal, -4).padding(.top, 4)
                            if let n = Insert.new(w, p) { ChangeView(old: p.text, new: n, path: p.path) } else { Text("Couldn't find the list of projects in this file").font(.system(size: 12)).foregroundStyle(Ink.needs) }
                        } else { LinkText(text: "Add it here too") { profile.edit(w.id) { $0.places.insert(p.id) } } }
                    }.padding(.horizontal, 20).padding(.vertical, 10)
                }
            }
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack {
                Text(w.places.isEmpty ? "Choose where it goes" : "Goes to \(count(w.places.count, "place")) on this Mac").font(.system(size: 12)).foregroundStyle(Ink.quiet)
                Spacer()
                Pill(text: "Approve", icon: "checkmark", look: .main, large: true) { profile.approve(w.id) }.disabled(w.places.isEmpty || !profile.working.isEmpty)
            }.padding(.horizontal, 20).frame(height: 62)
        }
    }
    @ViewBuilder private func fields(_ p: Place) -> some View {
        switch p.kind {
        case .portfolio:
            text("Short name", \.kicker); text("Description", \.about, lines: 2, most: 190); list("Points", \.points, most: 200); words("Built with", \.stack); text("Date", \.dates)
        case .resume:
            text("Short name", \.resumeKicker); list("Points", \.resumePoints, most: 280); text("Date", \.dates)
            HStack(spacing: 8) {
                Text("In place of").foregroundStyle(Ink.quiet)
                Menu(w.instead[p.id] ?? "Nothing, add it at the end") {
                    Button("Nothing, add it at the end") { profile.edit(w.id) { $0.instead[p.id] = nil } }
                    ForEach(p.projects.filter { !$0.hidden }.map(\.title), id: \.self) { t in Button(t) { profile.edit(w.id) { $0.instead[p.id] = t } } }
                }.menuStyle(.borderlessButton).fixedSize()
            }.font(.system(size: 12.5))
        case .linkedin: text("Short name", \.kicker); text("Description", \.post, lines: 8, most: 2000); words("Skills", \.skills); text("Date", \.dates)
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

/// A place in a draft: the circle says whether it goes there, the name shows its words.
private struct PlaceTab: View {
    let name: String, on: Bool, shown: Bool
    let show: () -> Void, toggle: () -> Void
    var body: some View {
        HStack(spacing: 5) {
            Button(action: toggle) { Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 12)).foregroundStyle(on ? Ink.good : Ink.quiet) }.buttonStyle(.plain).accessibilityLabel("\(name), \(on ? "goes there" : "doesn't go there")")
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
    var body: some View {
        section("Where your profile is") {
            place("Portfolio", \.portfolio, "A site with src/data/projects.json"); place("Resumes", \.resumes, "A folder with .tex files"); place("LinkedIn texts", \.linkedin, "A folder with 05-projects.md"); place("GitHub profile", \.github, "The repository with your profile README")
            ForEach(profile.saved.paths.projects, id: \.self) { f in row(f == profile.saved.paths.projects.first ? "Project folders" : "") { Text(f).foregroundStyle(Ink.normal); LinkText(text: "Remove", color: Ink.quiet) { profile.saved.paths.projects.removeAll { $0 == f }; profile.look() }; Spacer() } }
            row(profile.saved.paths.projects.isEmpty ? "Project folders" : "") { LinkText(text: "Add a folder") { folder { let t = tilde($0); if !profile.saved.paths.projects.contains(t) { profile.saved.paths.projects.append(t) }; profile.look() } }; Spacer() }
            if !profile.saved.leftOut.isEmpty { row("Left out") { Flow { ForEach(profile.saved.leftOut, id: \.self) { r in ChipButton(text: (r as NSString).lastPathComponent, icon: "arrow.uturn.backward") { profile.saved.leftOut.removeAll { $0 == r } } } } } }
            if !profile.saved.fine.isEmpty { row("Marked as fine") { Text("\(profile.saved.fine.count)").foregroundStyle(Ink.normal); LinkText(text: "Show them again") { profile.saved.fine = [] }; Spacer() } }
        }
    }
    private func place(_ name: String, _ k: WritableKeyPath<ProfilePaths, String>, _ what: String) -> some View {
        let v = profile.saved.paths[keyPath: k]
        return row(name) {
            Text(v.isEmpty ? what : v).foregroundStyle(v.isEmpty ? Ink.quiet : Ink.normal).lineLimit(1).truncationMode(.middle)
            LinkText(text: v.isEmpty ? "Choose" : "Change") { folder { profile.saved.paths[keyPath: k] = tilde($0); profile.look() } }
            if !v.isEmpty { LinkText(text: "Remove", color: Ink.quiet) { profile.saved.paths[keyPath: k] = ""; profile.look() } }
            Spacer()
        }
    }
}
