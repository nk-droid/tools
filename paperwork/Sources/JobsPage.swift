import SwiftUI
import PDFKit

struct JobsPage: View {
    @ObservedObject var jobs: JobsModel
    let settings: (Tab) -> Void
    var body: some View {
        if !jobs.rules.on, jobs.shelves.isEmpty {
            VStack(spacing: 14) {
                Image(systemName: "briefcase").font(.system(size: 34)).foregroundStyle(Ink.quiet)
                Text("Find jobs that fit you").font(.system(size: 18, weight: .semibold)).foregroundStyle(Ink.strong)
                Text("Every evening about 200 job boards are searched, and Claude prepares the best ones.\nYou check everything, and press Submit yourself.").font(.system(size: 13)).foregroundStyle(Ink.quiet).multilineTextAlignment(.center)
                HStack { Pill(text: "Set your rules", large: true) { settings(.jobs) }; Pill(text: "Start", look: .main, large: true) { if jobs.resumeFolder().isEmpty { settings(.profile); jobs.tell("Choose the folder with your resumes first", problem: true) } else { jobs.rules.on = true; jobs.search(alone: true) } } }.padding(.top, 6)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HStack(spacing: 0) {
                List(jobs: jobs).frame(width: 430)
                Rectangle().fill(Ink.line).frame(width: 1)
                Group { if let j = jobs.picked { Detail(jobs: jobs, job: j, t: jobs.track(j.id)) { settings(.jobs) }.id(j.id) } else { nothing } }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.side)
            }
            .onAppear { jobs.looked(); if jobs.pick == nil { jobs.show(jobs.shelf) } }
            .sheet(isPresented: $jobs.adds) { AddJob(jobs: jobs) }
        }
    }
    private var nothing: some View { VStack(spacing: 8) { Image(systemName: "briefcase").font(.system(size: 28)); Text("Pick a job to see it here").font(.system(size: 13)) }.foregroundStyle(Ink.quiet) }
}

// MARK: The list

private struct List: View {
    @ObservedObject var jobs: JobsModel
    @State private var open: Set<String> = []
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Jobs").font(.system(size: 22, weight: .bold)).foregroundStyle(Ink.strong); Spacer()
                if let w = jobs.work {
                    ProgressView().controlSize(.small)
                    TimelineView(.periodic(from: jobs.since, by: 1)) { t in Text("\(w == .search ? "Searching" : w == .add ? "Looking it up" : "Claude is reading"), \(max(0, Int(t.date.timeIntervalSince(jobs.since)))) s").font(.system(size: 12)).foregroundStyle(Ink.quiet).monospacedDigit() }
                    if case .read = w { LinkText(text: "Stop") { jobs.stop() } }
                } else {
                    IconButton(icon: "plus", name: "Add a job you found yourself") { jobs.adds = true }
                    Pill(text: "Search now", icon: "magnifyingglass") { jobs.search() }
                }
            }.frame(height: 34)
            HStack(spacing: 6) { ForEach(Shelf.allCases, id: \.self) { tile($0) } }
            if !jobs.trouble.isEmpty { HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "exclamationmark.triangle.fill"); Text(jobs.trouble).lineLimit(3); Spacer(); LinkText(text: "Close", color: Ink.quiet) { jobs.trouble = "" } }.font(.system(size: 12)).foregroundStyle(Ink.needs).padding(.horizontal, 4) }
            let groups = jobs.groups
            if groups.map(\.jobs.count).reduce(0, +) > 1 || jobs.isNarrowed { sort.padding(.top, -2).padding(.bottom, -6) }
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(groups) { group($0) }
                    if groups.isEmpty { Text(empty).font(.system(size: 13)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity).padding(.top, 60) }
                    if case let h = jobs.hidden, h.all > 0 { HStack(spacing: 8) { Text("\(h.all.formatted()) hidden" + (h.undated > 0 ? ", \(h.undated) of them without a date" : "")).foregroundStyle(Ink.quiet); LinkText(text: "Show all") { jobs.showAll() } }.font(.system(size: 11.5)).padding(.horizontal, 4) }
                    if jobs.shelf == .new, let d = jobs.last.searched { Text("Searched \(Day(d) == .today ? "today" : Day(d).short()) at \(d.formatted(date: .omitted, time: .shortened)): \(jobs.last.read.formatted()) jobs, \(jobs.last.new) new" + (jobs.last.problems.isEmpty ? "" : ". \(count(jobs.last.problems.count, "board")) didn't answer")).font(.system(size: 11.5)).foregroundStyle(Ink.quiet.opacity(0.8)).padding(.horizontal, 4) }
                }.padding(.bottom, 20)
            }.id("\(jobs.shelf.rawValue) \(jobs.order.rawValue) \(jobs.only ?? 0) \(jobs.within ?? 0)")       // from the top again
        }.padding(.horizontal, 18).padding(.top, 28)
    }
    private var sort: some View {
        HStack(spacing: 5) {
            Image(systemName: "arrow.up.arrow.down").font(.system(size: 10, weight: .semibold))
            choice("Sort by", Order.all(jobs.shelf), \.rawValue, Binding(get: { jobs.order }, set: { jobs.order = $0 }))
            Spacer()
            if jobs.canChoose {
                choice("Posted", Posted.all, Posted.name, Binding(get: { jobs.within }, set: { jobs.within = $0 }))
                choice("Companies", [nil, 2, 1], only, Binding(get: { jobs.only }, set: { jobs.only = $0 }))
            }
        }.foregroundStyle(Ink.quiet).padding(.horizontal, 4).frame(height: 20)
    }
    private func choice<T: Hashable>(_ what: String, _ all: [T], _ name: @escaping (T) -> String, _ now: Binding<T>) -> some View {
        Menu(name(now.wrappedValue)) { Picker(what, selection: now) { ForEach(all, id: \.self) { Text(name($0)).tag($0) } }.pickerStyle(.inline) }
            .menuStyle(.borderlessButton).fixedSize().font(.system(size: 12, weight: .medium)).accessibilityLabel("\(what), now \(name(now.wrappedValue))")
    }
    private func only(_ n: Int?) -> String { n == nil ? "All companies" : n == 1 ? "Tier 1 only" : "Tier 1 and 2" }
    private var empty: String { if jobs.isNarrowed, jobs.number(jobs.shelf) > 0 { return "None" + (jobs.only == nil ? " posted" : " at these companies") + (jobs.within.map { " in the \(Posted.name($0).lowercased())" } ?? " now") }; switch jobs.shelf { case .new: return "Nothing new. The next search is at \(Clock.text(Clock.next(jobs.rules.searches)))"; case .ready: return "Prepare a job, and it waits here"; case .applied: return "Nothing sent yet"; case .talks: return "No interviews yet"; case .past: return "Nothing here" } }
    private func tile(_ s: Shelf) -> some View {
        let n = jobs.number(s), on = jobs.shelf == s
        return Button { jobs.show(s) } label: {
            VStack(spacing: 1) {
                Text("\(n)").font(.system(size: 17, weight: .semibold)).foregroundStyle(n == 0 ? Ink.quiet : Ink.strong).monospacedDigit()
                Text(s.rawValue).font(.system(size: 11, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ink.strong : Ink.quiet)
            }.frame(maxWidth: .infinity).frame(height: 48).background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? Color.white.opacity(0.16) : Ink.card)).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel("\(s.rawValue), \(count(n, "job"))")
    }
    @ViewBuilder private func group(_ g: JobsModel.Group) -> some View {
        let all = open.contains(g.name), few = g.folded ? 0 : g.name.isEmpty ? 200 : g.canRead ? 8 : 20, l = all ? g.jobs : Array(g.jobs.prefix(few))
        VStack(spacing: 4) {
            if !g.name.isEmpty {
                Heading(text: g.name, note: "\(g.jobs.count)", color: g.name == "Good fit" ? Ink.good : Ink.quiet) {
                    if g.canRead, jobs.work == nil, case let n = jobs.toRead.count, n > 0 { LinkText(text: "Let Claude read \(n)") { jobs.read() } }
                    if g.jobs.count > few { LinkText(text: all ? "Show fewer" : g.folded ? "Show" : "Show all", color: Ink.quiet) { if all { open.remove(g.name) } else { open.insert(g.name) } } }
                }
            }
            if !l.isEmpty { Card { ForEach(Array(l.enumerated()), id: \.element.id) { i, j in if i > 0 { Line(inset: 52) }; JobRow(jobs: jobs, job: j, t: jobs.track(j.id)) } } }
        }
    }
}

private struct Letter: View {
    let name: String
    var size: CGFloat = 28
    var body: some View { Text(name.first { $0.isLetter || $0.isNumber }.map { String($0).uppercased() } ?? "?").font(.system(size: size * 0.46, weight: .semibold)).foregroundStyle(Ink.normal).frame(width: size, height: size).background(RoundedRectangle(cornerRadius: size * 0.27, style: .continuous).fill(Color.white.opacity(0.1))) }
}
func ago(_ d: Day?, _ now: Day = .today) -> String { guard let d else { return "" }; let n = d.days(to: now); return n <= 0 ? "today" : n == 1 ? "yesterday" : n < 14 ? "\(n) days ago" : n < 60 ? "\(n / 7) weeks ago" : "\(n / 30) months ago" }

private struct TierTag: View {
    let tier: Int
    var body: some View { Text("Tier \(tier)").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(tier == 1 ? Ink.link : Ink.normal).padding(.horizontal, 6).frame(height: 15).background(Capsule().fill(tier == 1 ? Ink.link.opacity(0.16) : Color.white.opacity(0.1))).fixedSize() }
}
/// To put a company where you think it belongs.
private struct TierPick: View {
    @ObservedObject var jobs: JobsModel
    let company: String
    var body: some View { Picker(company, selection: Binding(get: { jobs.rules.tier(company) ?? 0 }, set: { jobs.rules.set($0 == 0 ? nil : $0, for: company) })) { Text("Tier 1").tag(1); Text("Tier 2").tag(2); Text("No tier").tag(0) }.pickerStyle(.inline) }
}

private struct JobRow: View {
    @ObservedObject var jobs: JobsModel
    let job: Job, t: Track
    var body: some View {
        HStack(spacing: 10) {
            Letter(name: job.company)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) { if t.star == true, [.new, .ready].contains(JobsModel.shelf(t)) { Image(systemName: "star.fill").font(.system(size: 9.5)).foregroundStyle(Ink.quiet) }; Text(job.title).font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.strong).lineLimit(1) }
                Text(under).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1)
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 4) { if let n = jobs.rules.tier(job.company) { TierTag(tier: n) }; end }
        }.padding(.horizontal, 12).frame(height: 52).background(Color.white.opacity(jobs.pick == job.id ? 0.09 : 0)).contentShape(Rectangle()).onTapGesture { jobs.show(job.id) }
            .contextMenu { TierPick(jobs: jobs, company: job.company) }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
    }
    private var under: String { let s = JobsModel.shelf(t), f = jobs.fact(job); return ([job.company, f.isEmpty ? job.place.replacingOccurrences(of: "India, outside Bengaluru", with: "India") : f] + (s == .new || s == .ready ? [ago(job.posted)] : [])).filter { !$0.isEmpty }.joined(separator: ", ") }
    @ViewBuilder private var end: some View {
        if jobs.queue.first == job.id { ProgressView().controlSize(.small) } else if jobs.queue.contains(job.id) { Text("Next").font(.system(size: 11.5)).foregroundStyle(Ink.quiet) }
        else {
            switch JobsModel.shelf(t) {
            case .new: let p = Pay.short(job.pay.isEmpty ? t.verdict?.pay ?? "" : job.pay); if let why = jobs.rules.outside(job, t.verdict) { Text(why).font(.system(size: 11.5)).foregroundStyle(Ink.quiet) } else if !p.isEmpty { Text(p).font(.system(size: 11.5)).foregroundStyle(Ink.normal).lineLimit(1) }
            case .ready: let n = jobs.missing(job.id); if t.closed { Chip(text: "Closed", color: Ink.low) } else if n > 0 { Chip(text: "\(n) to answer", color: Ink.needs) } else { Chip(text: "Ready", icon: "checkmark", color: Ink.good) }
            case .applied: if t.closed { Chip(text: "Closed", color: Ink.low) } else if let f = t.followUp, f <= .today { Chip(text: t.asked == 0 ? "Follow up" : "No reply yet", color: Ink.needs) } else if let d = t.applied { Text("Sent \(d.short())").font(.system(size: 11.5)).foregroundStyle(Ink.quiet) }
            case .talks: if t.stage == .offer { Chip(text: "Offer", icon: "checkmark", color: Ink.good) } else if let d = t.interview { Chip(text: d.short(), icon: "calendar", color: d < .today ? Ink.quiet : Ink.link) } else { Chip(text: "Interview", color: Ink.link) }
            case .past: Text(t.stage.name).font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
            }
        }
    }
}

// MARK: One job

private struct Detail: View {
    @ObservedObject var jobs: JobsModel
    let job: Job, t: Track
    let settings: () -> Void
    private var isSent: Bool { ![.new, .ready].contains(JobsModel.shelf(t)) }
    var body: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .top, spacing: 12) {
                    Letter(name: job.company, size: 40)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(job.title).font(.system(size: 18, weight: .bold)).foregroundStyle(Ink.strong).lineLimit(2)
                        Text([job.company, job.place, job.posted.map { "posted \(ago($0))" } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")).font(.system(size: 12.5)).foregroundStyle(Ink.quiet).lineLimit(1)
                    }
                    Spacer()
                    if [.new, .ready].contains(JobsModel.shelf(t)) { IconButton(icon: t.star == true ? "star.fill" : "star", name: t.star == true ? "Take the star away" : "Keep it at the top") { jobs.star(job.id) }.padding(.top, -3) }
                    if let u = URL(string: job.url), !job.url.isEmpty { LinkText(text: "Open the post") { if !jobs.isSample { NSWorkspace.shared.open(u) } }.padding(.top, 4) }
                }
                let l = chips, n = jobs.rules.tier(job.company)
                if !l.isEmpty || n != nil {
                    Flow {
                        if let n { Menu { TierPick(jobs: jobs, company: job.company) } label: { Chip(text: "Tier \(n)", color: n == 1 ? Ink.link : Ink.normal) }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).fixedSize().help("Change the tier of \(job.company)") }
                        ForEach(l, id: \.0) { Chip(text: $0.0, color: $0.1) }
                    }
                }
                if !why.isEmpty { VStack(alignment: .leading, spacing: 7) { ForEach(why, id: \.1) { i, s, k in HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: i).font(.system(size: 11, weight: .semibold)).foregroundStyle(k).frame(width: 14); Text(s).font(.system(size: 13)).foregroundStyle(Ink.normal).lineLimit(3) } } }.textSelection(.enabled) }
                if t.application != nil { HStack(spacing: 6) { tab("answers", "Answers", left.count); tab("resume", "Resume"); tab("letter", "Letter"); tab("post", "Post"); Spacer() } }
            }.padding(.horizontal, 22).padding(.top, 28).padding(.bottom, 12).layoutPriority(1)       // no fixed heights here: they would make the window grow
            Rectangle().fill(Ink.line).frame(height: 1)
            ScrollView {
                Group {
                    if let a = t.application, jobs.part == "answers" { AnswersView(jobs: jobs, job: job, a: a, isSent: isSent, settings: settings) }
                    else if let a = t.application, jobs.part == "resume" { ResumeView(jobs: jobs, job: job, a: a, isSent: isSent) }
                    else if let a = t.application, jobs.part == "letter" { LetterView(jobs: jobs, job: job, a: a, isSent: isSent) }
                    else { PostView(job: job) }
                }.padding(.horizontal, 22).padding(.vertical, 16).frame(maxWidth: 760, alignment: .leading).frame(maxWidth: .infinity)
            }.frame(maxHeight: .infinity)
            Rectangle().fill(Ink.line).frame(height: 1)
            HStack(spacing: 10) { bar }.padding(.horizontal, 22).frame(height: 62)
        }
    }
    private var left: [JobsModel.Asked] { JobsModel.shelf(t) != .ready ? [] : jobs.asked(job.id).filter(JobsModel.isLeft).filter(\.question.required) }
    private var chips: [(String, Color)] {
        var l: [(String, Color)] = []
        if t.closed { l.append(("The posting is closed", Ink.low)) }
        if let v = t.verdict, JobsModel.shelf(t) != .past { l.append(v.fit == .good ? ("Good fit", Ink.good) : v.fit == .maybe ? ("Maybe", Ink.quiet) : ("Doesn't fit", Ink.quiet)) }
        let p = Pay.short(job.pay.isEmpty ? t.verdict?.pay ?? "" : job.pay); if !p.isEmpty { l.append((p, Ink.normal)) }
        if let y = job.years { l.append(("\(y)+ years", (jobs.rules.maxYears.map { y > $0 } ?? false) ? Ink.needs : Ink.normal)) }
        return l
    }
    private var why: [(String, String, Color)] {
        var l: [(String, String, Color)] = []
        if !t.reason.isEmpty { l.append(("minus.circle", t.reason, Ink.quiet)) }
        if let v = t.verdict { if !v.why.isEmpty { l.append((v.fit == .no ? "minus.circle" : "checkmark", v.why, v.fit == .no ? Ink.quiet : Ink.good)) }; if !v.watch.isEmpty { l.append(("exclamationmark.triangle", v.watch, Ink.needs)) } }
        return l
    }
    private func tab(_ k: String, _ name: String, _ n: Int = 0) -> some View {
        let on = jobs.part == k
        return Button { jobs.part = k } label: { HStack(spacing: 6) { Text(name).font(.system(size: 12.5, weight: on ? .semibold : .regular)).foregroundStyle(on ? Ink.strong : Ink.normal); if n > 0 { Text("\(n)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.needs) } }.padding(.horizontal, 12).frame(height: 27).background(Capsule().fill(Color.white.opacity(on ? 0.16 : 0.05))).contentShape(Capsule()) }.buttonStyle(.plain)
    }

    @ViewBuilder private var bar: some View {
        if jobs.queue.contains(job.id) {
            if jobs.queue.first == job.id { ProgressView().controlSize(.small); TimelineView(.periodic(from: jobs.startedAt, by: 1)) { t in Text("Claude is preparing it, \(max(0, Int(t.date.timeIntervalSince(jobs.startedAt)))) s").foregroundStyle(Ink.quiet).monospacedDigit() } } else { Text("Next in line").foregroundStyle(Ink.quiet) }
            Spacer(); Pill(text: "Stop", large: true) { jobs.unqueue(job.id) }
        } else {
            switch JobsModel.shelf(t) {
            case .new:
                Text("Makes a resume, a letter and answers").foregroundStyle(Ink.quiet); Spacer()
                Pill(text: "Skip", look: .quiet, large: true) { jobs.move(job.id, .skipped) }; Pill(text: "Prepare", icon: "sparkles", look: .main, large: true) { jobs.prepare([job.id]) }
            case .ready:
                Text(jobs.building.contains(job.id) ? "Building the resume" : left.isEmpty ? "You press Submit yourself" : "\(count(left.count, "answer")) missing").foregroundStyle(left.isEmpty ? Ink.quiet : Ink.needs); Spacer()
                Pill(text: "Skip", look: .quiet, large: true) { jobs.move(job.id, .skipped) }; Pill(text: "I applied", large: true) { jobs.move(job.id, .applied) }
                Pill(text: "Open the form", icon: "arrow.up.right", look: .main, large: true) { jobs.open(job.id) }.disabled(jobs.building.contains(job.id))
            case .applied:
                if let f = t.followUp, f <= .today { Pill(text: "Copy a follow-up", icon: "doc.on.doc", look: .main, large: true) { jobs.copy(JobWriter.followUp(job, t, jobs.about), "follow-up") }; Pill(text: "Sent it", large: true) { jobs.followedUp(job.id) } } else { Text("Sent \(t.applied?.short() ?? "")" + (t.followUp.map { ", follow up on \($0.short())" } ?? "")).foregroundStyle(Ink.quiet) }
                Spacer(); result
            case .talks:
                if t.stage == .interview { DayPick(day: t.interview) { d in jobs.edit(job.id) { $0.interview = d } } } else { Text("You got an offer").foregroundStyle(Ink.good) }
                Spacer(); result
            case .past: Text(t.stage.name + (t.changed.map { " on \($0.short())" } ?? "")).foregroundStyle(Ink.quiet); Spacer(); Pill(text: "Put back", icon: "arrow.uturn.backward", large: true) { jobs.move(job.id, .open) }
            }
        }
    }
    private var result: some View {
        Menu("What happened?") {
            if t.stage != .interview { Button("Interview") { jobs.move(job.id, .interview) } }
            if t.stage != .offer { Button("Offer") { jobs.move(job.id, .offer) } }
            Button("Rejected") { jobs.move(job.id, .rejected) }
            if t.stage == .applied { Button("No reply") { jobs.move(job.id, .silent) } }
            Divider(); Button("Not sent after all") { jobs.move(job.id, .open) }
        }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 13, weight: .semibold))
    }
}

private struct DayPick: View {
    let day: Day?
    let set: (Day?) -> Void
    @State private var on = false
    var body: some View {
        Pill(text: day.map { "Interview on \($0.short())" } ?? "When is the interview?", icon: "calendar", large: true) { on = true }.popover(isPresented: $on) {
            VStack { DatePicker("", selection: Binding(get: { day?.date ?? Date() }, set: { set(Day($0)); on = false }), displayedComponents: .date).datePickerStyle(.graphical).labelsHidden(); if day != nil { LinkText(text: "No date") { set(nil); on = false } } }.padding(12)
        }
    }
}

private struct PostView: View {
    let job: Job
    @State private var more = false
    var body: some View {
        let all = Post.parts(job.text), first = all.filter { !["about", "small"].contains($0.kind) }, l = more || first.isEmpty ? all : first
        VStack(alignment: .leading, spacing: 18) {
            if all.isEmpty { Text("The search only found the title. Open the post to read it.").font(.system(size: 13)).foregroundStyle(Ink.quiet) }
            ForEach(l) { p in
                VStack(alignment: .leading, spacing: 7) {
                    Text(Post.names[p.kind] ?? "").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.strong)
                    ForEach(Array(p.lines.enumerated()), id: \.offset) { _, s in
                        if s.hasPrefix("# ") { Text(s.dropFirst(2)).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.normal).padding(.top, 4) }
                        else { HStack(alignment: .firstTextBaseline, spacing: 8) { if s.hasPrefix("• ") { Circle().fill(Ink.quiet).frame(width: 3.5, height: 3.5).offset(y: -3) }; Text(s.hasPrefix("• ") ? String(s.dropFirst(2)) : s).font(.system(size: 13)).foregroundStyle(Ink.normal).lineSpacing(2).fixedSize(horizontal: false, vertical: true) } }
                    }
                }
            }
            if !more, first.count < all.count, !first.isEmpty { LinkText(text: "About the company, and the small print") { more = true } }
        }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
}

// MARK: Answers

private struct AnswersView: View {
    @ObservedObject var jobs: JobsModel
    let job: Job, a: Application, isSent: Bool
    let settings: () -> Void
    var body: some View { if isSent { sent } else { toFill } }
    /// What went in, to look up before a call.
    @ViewBuilder private var sent: some View {
        let l = jobs.asked(job.id).compactMap { x -> (String, String)? in if case .value(let v, _) = x.found { return (x.question.label, x.question.kind == .file ? (v == "letter" ? "Your letter as a PDF" : a.pdf) : v) }; return nil }
        VStack(alignment: .leading, spacing: 14) {
            if l.isEmpty { Text("The answers on this form weren't kept here.").font(.system(size: 13)).foregroundStyle(Ink.quiet) }
            ForEach(l, id: \.0) { q, v in VStack(alignment: .leading, spacing: 3) { Text(q).font(.system(size: 12)).foregroundStyle(Ink.quiet); Text(v).font(.system(size: 13)).foregroundStyle(Ink.strong).lineSpacing(2) }.fixedSize(horizontal: false, vertical: true) }
        }.textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
    }
    @ViewBuilder private var toFill: some View {
        let all = jobs.asked(job.id), mine = all.filter { if case .value = $0.found { return a.answers[$0.id] != nil && $0.question.kind != .file && a.hints[$0.id] != nil } else { return $0.question.required || $0.question.kind != .file } }, set = all.filter { x in !mine.contains { $0.id == x.id } }
        let need = mine.filter(\.question.required), can = mine.filter { !$0.question.required }
        VStack(alignment: .leading, spacing: 18) {
            if !a.unproven.isEmpty { HStack(alignment: .firstTextBaseline, spacing: 8) { Image(systemName: "exclamationmark.triangle.fill"); Text("Check \(a.unproven.joined(separator: ", ")). It isn't in your resumes").fixedSize(horizontal: false, vertical: true); Spacer(); LinkText(text: "It's right") { jobs.isFine(job.id) } }.font(.system(size: 12.5)).foregroundStyle(Ink.needs) }
            if !a.checks.isEmpty { part("Good to know") { ForEach(a.checks, id: \.self) { c in HStack(alignment: .firstTextBaseline, spacing: 8) { Circle().fill(Ink.quiet).frame(width: 3.5, height: 3.5).offset(y: -3); Text(c).font(.system(size: 13)).foregroundStyle(Ink.normal).fixedSize(horizontal: false, vertical: true) } } } }
            if !need.isEmpty { part("For you to answer", color: Ink.needs) { ForEach(need) { ask($0) } } }
            if !can.isEmpty { part("Not required") { ForEach(can) { ask($0) } } }
            if all.contains(where: { $0.found == .new && $0.question.kind != .file && a.hints[$0.id] == nil }) { if jobs.answering.contains(job.id) { HStack { ProgressView().controlSize(.small); Text("Claude is answering").font(.system(size: 12.5)).foregroundStyle(Ink.quiet) } } else { Pill(text: "Let Claude answer the rest", icon: "sparkles") { jobs.draftAnswers(job.id) } } }
            if all.isEmpty { Text(jobs.helperOn ? "The form's questions show up here when you open it and press Fill in." : "The form's questions aren't public. Connect the Chrome helper in Settings, and they show up here when you open the form.").font(.system(size: 13)).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true); if !jobs.helperOn { LinkText(text: "Open Settings", action: settings) } }
            if !set.isEmpty { part("Goes in") { ForEach(set) { given($0) } } }
            if all.isEmpty || Link.isByHand(job.url) { part("To copy") { ForEach(details, id: \.0) { n, v in line(n, v, "") } } }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
    private var details: [(String, String)] {
        let m = jobs.about
        return ([("Name", "\(m.first) \(m.last)"), ("Email", m.email), ("Phone", m.phone), ("City", [m.city, m.country].filter { !$0.isEmpty }.joined(separator: ", ")), ("LinkedIn", m.linkedin), ("GitHub", m.github), ("Website", m.website)] + m.answers.map { ($0.question, $0.answer) }).filter { !$0.1.trimmingCharacters(in: .whitespaces).isEmpty }
    }
    private func part<C: View>(_ name: String, color: Color = Ink.quiet, @ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 10) { Text(name).font(.system(size: 12, weight: .semibold)).foregroundStyle(color); c() } }
    private func ask(_ x: JobsModel.Asked) -> some View {
        let q = x.question, v = a.answers[q.id] ?? ""
        return VStack(alignment: .leading, spacing: 5) {
            Text(q.label).font(.system(size: 13)).foregroundStyle(Ink.strong).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                if q.kind == .file { Text("Add this file in the form").font(.system(size: 12.5)).foregroundStyle(Ink.quiet) }
                else if !q.options.isEmpty { Menu(v.isEmpty ? "Choose" : v) { ForEach(q.options, id: \.self) { o in Button(o) { jobs.answer(job.id, q, o) } } }.menuStyle(.borderlessButton).fixedSize().frame(maxWidth: 380, alignment: .leading).font(.system(size: 13)) }
                else { TextField("Your answer", text: Binding(get: { v }, set: { jobs.answer(job.id, q, $0) }), axis: .vertical).lineLimit(1...8).font(.system(size: 13)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel(q.label) }
                if !v.isEmpty, !jobs.about.answers.contains(where: { plain($0.question) == q.id }) { LinkText(text: "Use everywhere", color: Ink.quiet) { jobs.remember(q, v) } }
            }
            if let h = hint(x), !h.isEmpty { Text(h).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
        }
    }
    private func hint(_ x: JobsModel.Asked) -> String? { a.hints[x.id] ?? { if case .you(let s) = x.found { return s }; return nil }() }
    @ViewBuilder private func given(_ x: JobsModel.Asked) -> some View {
        if case .value(let v, let from) = x.found {
            if x.question.kind == .file { line(x.question.label, v == "letter" ? "Your letter as a PDF" : a.pdf, "", copies: false) }
            else if a.answers[x.id] != nil, x.question.options.isEmpty { ask(x) }
            else { line(x.question.label, v, from) { jobs.answer(job.id, x.question, v) } }
        }
    }
    private func line(_ name: String, _ v: String, _ from: String, copies: Bool = true, change: (() -> Void)? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(name).foregroundStyle(Ink.quiet).lineLimit(2).frame(width: 190, alignment: .leading)
            Text(v).foregroundStyle(Ink.strong).lineLimit(3).textSelection(.enabled).help(from.isEmpty ? v : "From \(from)"); Spacer(minLength: 4)
            if let change { IconButton(icon: "pencil", name: "Change it for this job", action: change) }
            if copies { IconButton(icon: "doc.on.doc", name: "Copy") { jobs.copy(v, name.count < 24 ? name.lowercased() : "answer") } }
        }.font(.system(size: 13))
    }
}

// MARK: Resume and letter

private struct ResumeView: View {
    @ObservedObject var jobs: JobsModel
    let job: Job, a: Application, isSent: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if !isSent { words }
            HStack(spacing: 10) {
                Text(isSent ? "As it was when you \(jobs.track(job.id).applied == nil ? "skipped it" : "applied")" : jobs.building.contains(job.id) ? "Building it" : "From your \(a.base) resume. The rest is word for word yours").font(.system(size: 12)).foregroundStyle(Ink.quiet)
                if jobs.building.contains(job.id) { ProgressView().controlSize(.small) }
                Spacer(); LinkText(text: "Show in Finder") { jobs.reveal(job.id) }
            }
            Pages(url: JobWriter.url(a, a.pdf), again: jobs.building.contains(job.id))
        }
    }
    @ViewBuilder private var words: some View {
        label("Headline") { TextField("", text: Binding(get: { a.headline.joined(separator: " | ") }, set: { v in jobs.change(job.id) { $0.headline = v.components(separatedBy: " | ") } })).font(.system(size: 13)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel("Headline") }
        label("Summary") { TextField("", text: Binding(get: { a.summary }, set: { v in jobs.change(job.id) { $0.summary = v } }), axis: .vertical).lineLimit(3...10).font(.system(size: 13)).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel("Summary") }
        if !a.projects.isEmpty { label("Projects, in this order") { Flow { ForEach(Array(a.projects.enumerated()), id: \.element) { i, p in
            Menu(p) {
                if i > 0 { Button("Move to the front") { jobs.change(job.id) { $0.projects.removeAll { $0 == p }; $0.projects.insert(p, at: 0) } } }
                Section("Show instead") { ForEach(others, id: \.self) { o in Button(o) { jobs.change(job.id) { if let n = $0.projects.firstIndex(of: p) { $0.projects[n] = o } } } } }
            }.menuStyle(.borderlessButton).fixedSize().font(.system(size: 12.5)).padding(.horizontal, 10).frame(height: 26).background(Capsule().fill(Color.white.opacity(0.07)))
        } } } }
    }
    private var others: [String] { let l = jobs.isSample ? Sample.places.filter { $0.kind == .resume }.map(\.text) : JobWriter.resumes(jobs.resumeFolder()).map(\.tex); var seen = Set(a.projects.map(plain)); return l.flatMap { Tailor.projects($0).map(\.name) }.filter { seen.insert(plain($0)).inserted } }
    private func label<C: View>(_ s: String, @ViewBuilder _ c: () -> C) -> some View { VStack(alignment: .leading, spacing: 5) { Text(s).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.quiet); c() } }
}
/// The pages of a PDF as pictures.
private struct Pages: View {
    let url: URL, again: Bool
    @State private var l: [NSImage] = []
    var body: some View {
        VStack(spacing: 10) { ForEach(Array(l.enumerated()), id: \.offset) { _, i in Image(nsImage: i).resizable().interpolation(.high).scaledToFit().clipShape(RoundedRectangle(cornerRadius: 4)) } }.opacity(again ? 0.4 : 1).onAppear(perform: read).onChange(of: again) { _, on in if !on { read() } }.onChange(of: url) { read() }
    }
    private func read() { l = PDFDocument(url: url).map { d in (0..<min(4, d.pageCount)).compactMap { d.page(at: $0) }.map { p in let b = p.bounds(for: .mediaBox); return p.thumbnail(of: CGSize(width: b.width * 2.4, height: b.height * 2.4), for: .mediaBox) } } ?? [] }
}
private struct LetterView: View {
    @ObservedObject var jobs: JobsModel
    let job: Job, a: Application, isSent: Bool
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Hi \(job.company) team,").foregroundStyle(Ink.quiet)
            if isSent { Text(a.letter).lineSpacing(3).foregroundStyle(Ink.strong).textSelection(.enabled) }
            else { TextField("", text: Binding(get: { a.letter }, set: { jobs.setLetter(job.id, $0) }), axis: .vertical).lineLimit(8...40).lineSpacing(3).foregroundStyle(Ink.strong).modifier(TallBox()).accessibilityLabel("Letter") }
            HStack { Text("\(jobs.about.first) \(jobs.about.last)").foregroundStyle(Ink.quiet); Spacer(); Text("\(a.letter.split { $0.isWhitespace }.count) words").font(.system(size: 12)).foregroundStyle(Ink.quiet); Pill(text: "Copy", icon: "doc.on.doc") { jobs.copy(JobWriter.letter(a, job, jobs.about), "letter") }; Pill(text: "Save as PDF", icon: "arrow.down.doc") { jobs.saveLetter(job.id) } }
        }.font(.system(size: 13))
    }
}

// MARK: Adding one

private struct AddJob: View {
    @ObservedObject var jobs: JobsModel
    @State private var link = ""
    @State private var company = ""
    @State private var title = ""
    @State private var text = ""
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add a job").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.strong)
            Text("A link is enough for Greenhouse, Lever, Ashby and Workable. For other sites, paste the post too.").font(.system(size: 12.5)).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
            TextField("Link", text: $link).modifier(TallBox())
            HStack { TextField("Company", text: $company).modifier(TallBox()); TextField("Job title", text: $title).modifier(TallBox()) }
            TextField("The text of the post", text: $text, axis: .vertical).lineLimit(7...12).modifier(TallBox())
            HStack { if jobs.work == .add { ProgressView().controlSize(.small) }; Spacer(); Pill(text: "Cancel", look: .quiet, large: true) { jobs.adds = false }; Pill(text: "Add", look: .main, large: true) { jobs.add(link.trimmingCharacters(in: .whitespaces), company: company.trimmingCharacters(in: .whitespaces), title: title.trimmingCharacters(in: .whitespaces), text: text) }.disabled(jobs.work != nil || link.isEmpty && (company.isEmpty || title.isEmpty || text.isEmpty)) }
        }.font(.system(size: 13)).foregroundStyle(Ink.strong).padding(22).frame(width: 480).background(Ink.card).preferredColorScheme(.dark)
    }
}

// MARK: Settings

struct JobSettings: View {
    @ObservedObject var jobs: JobsModel
    let wide: Bool
    @State private var company = ""
    @State private var never = ""
    @State private var open = UserDefaults.standard.string(forKey: "open")
    var body: some View {
        if wide { columns { search } _: { wishes } _: { about; helper } } else { columns { search; helper } _: { wishes; about } }
        answers
    }
    private var r: JobRules { jobs.rules }
    private var a: About { jobs.about }
    private var search: some View {
        section("Search") {
            Setting(icon: "magnifyingglass", name: "Every day", info: "Afterwards Topside tells you to apply, when there is something new.") { onOff("Search every day", r.on) { jobs.rules.on = $0 } }
            if r.on { Setting(icon: "clock", name: "At") { time(0); time(1) } }
            Setting(icon: "wand.and.stars", name: "Prepare", info: "Claude writes drafts for the best new jobs, while fewer than \(JobsModel.enough) wait for you. This uses your Claude limits.") { NumberBox(value: r.perDay, name: "Prepare", unit: "a day", none: "0", least: 0) { jobs.rules.perDay = min(5, $0 ?? 0) } }
            Setting(icon: "indianrupeesign", name: "Least pay", info: "Only counts when a post says what it pays.") { NumberBox(value: r.minimum, name: "Least pay", unit: "LPA", least: 0) { jobs.rules.minimum = $0 } }
            Setting(icon: "chart.bar", name: "Most experience") { NumberBox(value: r.maxYears, name: "Most experience", unit: "years", least: 0) { jobs.rules.maxYears = $0 } }
        }
    }
    private var helper: some View {
        section("Chrome helper") {
            Setting(icon: "puzzlepiece.extension", name: "Fill in forms", info: "It puts your details and answers in a form when you press its button. You press Submit.") { onOff("Fill in forms", jobs.helperOn) { if $0 { jobs.connect(); if jobs.helperOn { open = "Add it to Chrome" } } else { jobs.disconnect() } } }
            if jobs.helperOn {
                Fold(icon: "plus.app", name: "Add it to Chrome", says: "3 steps", open: $open) {
                    VStack(alignment: .leading, spacing: 8) { step(1, "Open chrome://extensions, in the profile you apply from"); step(2, "Switch on Developer mode"); step(3, "Drag the folder \"Chrome helper\" onto that page"); Pill(text: "Show the folder", icon: "folder") { jobs.showHelper() }.padding(.leading, 26) }.frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            Setting(icon: "globe", name: "Open forms in") { Menu(jobs.browsers.first { $0.folder == r.browser }?.name ?? "Your usual browser") { Button("Your usual browser") { jobs.rules.browser = "" }; ForEach(jobs.browsers, id: \.folder) { b in Button("Chrome, \(b.name)") { jobs.rules.browser = b.folder } } }.menuStyle(.borderlessButton).fixedSize() }
        }
    }
    private var wishes: some View {
        section("What you want") {
            LongText(hint: "Roles, places and what to leave out", name: "What you want", text: $jobs.rules.roles, lines: wide ? 6 : 3).padding(12)
            Tags(icon: "eye.slash", name: "Never show") {
                ForEach(r.avoid, id: \.self) { c in Tag(text: c) { jobs.rules.avoid.removeAll { $0 == c } } }
                AddBox(hint: "Add a company", name: "Never show", text: $never, add: avoid)
            }
            Setting(icon: "building.2", name: "Also search", info: "The job board of a company. It is added when it has a job you could do from India.") {
                if jobs.work == .add { ProgressView().controlSize(.small) } else if !company.isEmpty { LinkText(text: "Add", action: add) }
                AddBox(hint: "Add a company", name: "Also search", text: $company, add: add)
            }
            let l = Tiers.all.companies.filter { !$0.look.isEmpty && !r.avoids($0.name) }
            Fold(icon: "hand.point.up.left", name: "Look yourself", says: count(l.count, "company", "companies"), open: $open) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Their sites don't let the search in. Click one to see its jobs.").font(.system(size: 12.5)).foregroundStyle(Ink.quiet)
                    ForEach([1, 2], id: \.self) { n in Text("Tier \(n)").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.normal).padding(.top, 2); Flow { ForEach(l.filter { $0.tier == n }) { c in ChipButton(text: c.name, icon: "arrow.up.right") { if !jobs.isSample, let u = URL(string: c.look) { NSWorkspace.shared.open(u) } } } } }
                }
            }
        }
    }
    private var about: some View {
        section("On every application") {
            Fold(icon: "person", name: "You", says: [a.first, a.last].filter { !$0.isEmpty }.joined(separator: " "), isMissing: [a.first, a.last, a.email, a.phone].contains(""), open: $open) { field("First name", \.first); field("Last name", \.last); field("Email", \.email); field("Phone", \.phone) }
            Fold(icon: "mappin", name: "Place", says: [a.city, a.country].filter { !$0.isEmpty }.joined(separator: ", "), isMissing: a.city.isEmpty || a.country.isEmpty, open: $open) { field("City", \.city); field("Country", \.country) }
            Fold(icon: "link", name: "Links", says: [("LinkedIn", a.linkedin), ("GitHub", a.github), ("Website", a.website)].filter { !$0.1.isEmpty }.map(\.0).joined(separator: ", "), open: $open) { field("LinkedIn", \.linkedin); field("GitHub", \.github); field("Website", \.website) }
        }
    }
    /// In two halves when there is room, to be read down and then on the right.
    private var answers: some View {
        section("Your answers", note: "Only on this Mac, not sent to Claude") {
            if a.answers.isEmpty { Text("Nothing yet").font(.system(size: 13)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, minHeight: 44) }
            let half = wide && a.answers.count > 1 ? (a.answers.count + 1) / 2 : a.answers.count
            HStack(alignment: .top, spacing: 18) { list(a.answers.prefix(half)); if half < a.answers.count { list(a.answers.dropFirst(half)) } }
        } trailing: { LinkText(text: "Add") { jobs.about.answers.append(.init()) } }
    }
    private func list(_ l: ArraySlice<About.Standard>) -> some View {
        VStack(spacing: 0) { ForEach(Array(l.enumerated()), id: \.element.id) { i, s in if i > 0 { Line() }; AnswerRow(question: bind(s.id, \.question), answer: bind(s.id, \.answer)) { jobs.about.answers.removeAll { $0.id == s.id } } } }.frame(maxWidth: .infinity)
    }
    private func add() { jobs.addCompany(company); company = "" }
    private func avoid() { let n = never.trimmingCharacters(in: .whitespaces); if !n.isEmpty, !jobs.rules.avoid.contains(n) { jobs.rules.avoid.append(n) }; never = "" }
    private func step(_ n: Int, _ s: String) -> some View { HStack(spacing: 8) { Text("\(n)").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.link).frame(width: 18, height: 18).background(Circle().fill(Ink.link.opacity(0.15))); Text(s).font(.system(size: 12.5)).foregroundStyle(Ink.normal).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } }
    private func bind(_ id: UUID, _ k: WritableKeyPath<About.Standard, String>) -> Binding<String> { Binding(get: { jobs.about.answers.first { $0.id == id }?[keyPath: k] ?? "" }, set: { v in if let i = jobs.about.answers.firstIndex(where: { $0.id == id }) { jobs.about.answers[i][keyPath: k] = v } }) }
    private func field(_ name: String, _ k: WritableKeyPath<About, String>) -> some View { Field(name, Binding(get: { jobs.about[keyPath: k] }, set: { jobs.about[keyPath: k] = $0 })) }
    private func time(_ i: Int) -> some View { TimePick(minutes: jobs.rules.searches[i], name: i == 0 ? "First search" : "Second search") { var l = jobs.rules.searches; l[i] = $0; jobs.rules.searches = l } }
}

/// Reads like text. It becomes a box under the pointer.
private struct AnswerRow: View {
    @Binding var question: String
    @Binding var answer: String
    let remove: () -> Void
    @State private var on = false
    var body: some View {
        HStack(spacing: 10) {
            TextField("Question", text: $question).foregroundStyle(Ink.normal).box().frame(maxWidth: .infinity)
            TextField("", text: $answer, prompt: Text("Not answered yet").foregroundColor(Ink.needs)).foregroundStyle(Ink.strong).box().frame(maxWidth: .infinity).accessibilityLabel("Answer to \(question)")
            IconButton(icon: "xmark", name: "Remove", action: remove).opacity(on ? 1 : 0.35)
        }.font(.system(size: 13)).padding(.leading, 6).padding(.trailing, 8).frame(height: 40).onHover { on = $0 }
    }
}
