import SwiftUI

/// The list, grouped only where there is something.
struct ListPage: View {
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel

    var body: some View {
        let l = Lists(engine.jobs, all: model.showAllDone), tagged = Set(engine.jobs.map(\.provider)).count > 1
        VStack(spacing: 0) {
            if engine.damaged > 0 { damaged }
            if engine.jobs.isEmpty { empty }
            if !l.needs.isEmpty {
                Header(text: "Needs you", color: Ink.needs)
                card(Ink.alert) { rows(l.needs) { j in NeedsRow(job: j, tagged: tagged, engine: engine, model: model) } }
            }
            if !l.running.isEmpty {
                Header(text: "Running")
                card { rows(l.running) { j in RunningRow(job: j, tagged: tagged, engine: engine, model: model) } }
            }
            if !l.waiting.isEmpty {
                Header(text: "Waiting")
                WaitingList(jobs: l.waiting, tagged: tagged, engine: engine, model: model)
            }
            if !l.done.isEmpty {
                Header(text: "Done") { LinkText(text: "Clear") { engine.clearDone() }.help("Takes the finished tasks off the list") }
                card {
                    rows(l.done) { j in DoneRow(job: j, tagged: tagged, model: model) }
                    if l.more > 0 {
                        Hover(picked: model.rings("more"), action: { model.showAllDone = true }) {
                            HStack { Text("\(l.more) more").font(.system(size: 12)).foregroundStyle(Ink.normal); Spacer() }.padding(.leading, Metrics.text).frame(height: Metrics.oneLine)
                        }
                        .overlay(alignment: .top) { divider }.id("more")
                    }
                }
            }
        }
    }

    private func rows<R: View>(_ jobs: [Job], @ViewBuilder _ row: @escaping (Job) -> R) -> some View {
        ForEach(Array(jobs.enumerated()), id: \.element.id) { i, j in row(j).overlay(alignment: .top) { if i > 0 { divider } }.id(j.id) }
    }

    private var empty: some View {
        VStack(spacing: 5) {
            Text("Nothing on the list yet").font(.system(size: 13, weight: .medium)).foregroundStyle(Ink.normal)
            Text(engine.settings.started ? "Write a task and press Return. It starts right away." : "Write a task and press Return, then press Start.").font(.system(size: 12)).foregroundStyle(Ink.quiet)
        }
        .frame(maxWidth: .infinity).frame(height: 96)
    }

    private var damaged: some View {
        HStack(spacing: Metrics.iconGap) {
            Image(systemName: "exclamationmark.triangle.fill").font(.system(size: 12)).foregroundStyle(Ink.needs).frame(width: 16)
            Text("\(plural(engine.damaged, "file")) couldn't be read. A copy is kept, and the rest is fine.").font(.system(size: 12)).foregroundStyle(Ink.normal)
            Spacer(minLength: 8)
            LinkText(text: "Show") { model.showData() }
            LinkText(text: "OK") { engine.forgetDamaged() }
        }
        .padding(.horizontal, 12).frame(height: Metrics.oneLine).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.alert)).padding(.top, 8)
    }
}

/// The first line of a row: which task, where and with what.
struct TitleLine<T: View>: View {
    let job: Job, tagged: Bool
    var strong = true
    @ViewBuilder let trailing: () -> T
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(job.title).font(.system(size: 13, weight: strong ? .semibold : .medium)).foregroundStyle(strong ? Ink.strong : Ink.normal).truncationMode(.tail)
            Text(tagged ? "\(job.project), \(job.provider.name)" : job.project).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).layoutPriority(1).frame(maxWidth: 170, alignment: .leading).fixedSize(horizontal: true, vertical: false)
            Spacer(minLength: 8)
            trailing()
        }
        .lineLimit(1)
    }
}

struct NeedsRow: View {
    let job: Job, tagged: Bool
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel
    var body: some View {
        Hover(picked: model.rings(job.id), action: { model.go(.job(job.id)) }) {
            HStack(spacing: Metrics.iconGap) {
                Image(systemName: "exclamationmark.bubble.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(Ink.needs).frame(width: 16)
                VStack(alignment: .leading, spacing: 2.5) {
                    TitleLine(job: job, tagged: tagged) { EmptyView() }
                    Text(job.note).font(.system(size: 12)).foregroundStyle(Ink.normal).lineLimit(1).truncationMode(.tail)
                }
                button
            }
            .padding(.horizontal, 12).frame(height: Metrics.row)
        }
        .help(job.note)
    }
    @ViewBuilder private var button: some View {
        switch job.problem {
        case .folder?: Pill(text: "Allow this folder") { engine.allowFolder(job.folder) }.help(shortPath(job.folder))
        case .refused?: Pill(text: "Review") { model.go(.job(job.id)) }
        case .failed?, .login?, .model?: Pill(text: "Try again") { engine.carryOn(job.id) }
        default: Pill(text: "Continue") { engine.carryOn(job.id) }
        }
    }
}

struct RunningRow: View {
    let job: Job, tagged: Bool
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel
    var body: some View {
        Hover(picked: model.rings(job.id), action: { model.go(.job(job.id)) }) {
            HStack(spacing: Metrics.iconGap) {
                Ring().frame(width: 16)
                VStack(alignment: .leading, spacing: 2.5) {
                    TitleLine(job: job, tagged: tagged) {
                        TimelineView(.periodic(from: .now, by: 1)) { _ in
                            Text(shortTime(job.time)).font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.strong).monospacedDigit().fixedSize()
                        }
                    }
                    Text(job.stopping != nil ? "Stopping" : engine.activity.isEmpty ? "Working" : engine.activity).font(.system(size: 12)).foregroundStyle(Ink.normal).lineLimit(1)
                }
                Pill(text: "Stop") { engine.stop() }.disabled(job.stopping != nil).opacity(job.stopping != nil ? 0.5 : 1)
            }
            .padding(.horizontal, 12).frame(height: Metrics.row)
        }
    }
}

struct DoneRow: View {
    let job: Job, tagged: Bool
    @ObservedObject var model: PanelModel
    var body: some View {
        Hover(picked: model.rings(job.id), action: { model.go(.job(job.id)) }) {
            HStack(spacing: Metrics.iconGap) {
                Image(systemName: job.skipped ? "arrow.turn.up.right" : "checkmark").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(job.skipped ? Ink.quiet : Ink.good).frame(width: 16)
                VStack(alignment: .leading, spacing: 2.5) {
                    TitleLine(job: job, tagged: tagged) { Text(shortTime(job.worked)).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).monospacedDigit().fixedSize() }
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(job.skipped ? "Skipped. \(job.note)" : firstLine(job.result)).font(.system(size: 12)).foregroundStyle(Ink.normal).frame(maxWidth: .infinity, alignment: .leading)
                        Text(changesText(job)).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).fixedSize()
                    }
                    .lineLimit(1)
                }
            }
            .padding(.horizontal, 12).frame(height: Metrics.row)
        }
    }
}
/// "3 files, 1 commit", or nothing if nothing changed.
func changesText(_ j: Job) -> String {
    [j.fileCount.flatMap { $0 > 0 ? plural($0, "file") : nil }, j.commits.flatMap { $0 > 0 ? plural($0, "commit") : nil }].compactMap { $0 }.joined(separator: ", ")
}

/// Waiting tasks in their order. Drag a row to move it.
struct WaitingList: View {
    let jobs: [Job], tagged: Bool
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel

    var body: some View {
        let now = Date(), top = engine.status.text
        let waits = jobs.map { j in j.waitsFor(engine.jobs, holds: engine.holds, now: now).flatMap { $0 == top ? nil : $0 } }      // the top line says it already
        let heights = waits.map { $0 == nil ? Metrics.oneLine : Metrics.row }.map(Double.init)
        let from = model.drag.flatMap { d in jobs.firstIndex { $0.id == d.id } }, to = from.map { dropIndex(heights: heights, from: $0, offset: Double(model.drag!.by)) }
        card {
            ForEach(Array(jobs.enumerated()), id: \.element.id) { i, j in
                WaitingRow(job: j, number: number(i, from, to), waits: waits[i], tagged: tagged, moving: i == from, engine: engine, model: model)
                    .frame(height: heights[i])
                    .overlay(alignment: .top) { if i > 0, from == nil { divider } }
                    .offset(y: i == from ? model.drag!.by : shift(i, from, to, heights))
                    .zIndex(i == from ? 1 : 0)
                    .animation(.easeOut(duration: 0.15), value: to)
                    .highPriorityGesture(DragGesture(minimumDistance: 5, coordinateSpace: .global)
                        .onChanged { model.drag = (j.id, $0.translation.height) }
                        .onEnded { g in
                            let to = dropIndex(heights: heights, from: i, offset: Double(g.translation.height))
                            model.drag = nil; engine.move(j.id, to: to)
                        })
                    .id(j.id)
            }
        }
    }
    private func shift(_ i: Int, _ from: Int?, _ to: Int?, _ h: [Double]) -> CGFloat {
        guard let from, let to else { return 0 }
        if i > from, i <= to { return -h[from] }
        return i < from && i >= to ? h[from] : 0
    }
    private func number(_ i: Int, _ from: Int?, _ to: Int?) -> Int {
        guard let from, let to else { return i + 1 }
        return i == from ? to + 1 : i > from && i <= to ? i : i < from && i >= to ? i + 2 : i + 1
    }
}

struct WaitingRow: View {
    let job: Job, number: Int, waits: String?, tagged: Bool, moving: Bool
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel
    @State private var hovered = false

    var body: some View {
        Hover(picked: model.rings(job.id), changed: { hovered = $0 }, action: { model.go(.job(job.id)) }) {
            HStack(spacing: Metrics.iconGap) {
                Group {
                    if hovered || moving { Image(systemName: "line.3.horizontal").font(.system(size: 11, weight: .semibold)) } else { Text("\(number)").font(.system(size: 11.5, weight: .medium)).monospacedDigit() }
                }
                .foregroundStyle(Ink.quiet).frame(width: 16)
                VStack(alignment: .leading, spacing: 2.5) {
                    TitleLine(job: job, tagged: tagged, strong: false) {
                        if hovered { IconButton(icon: "xmark", name: "Remove") { engine.remove(job.id) } }
                    }
                    if let waits {
                        HStack(spacing: 8) {
                            Text(waits).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).lineLimit(1)
                            if let b = blocker(of: job, in: engine.jobs), b.state == .needsYou { LinkText(text: "Skip that one") { engine.skip(b.id) }.help("Leaves it as it is and lets this one go on") }
                        }
                    }
                }
            }
            .padding(.leading, 12).padding(.trailing, hovered ? 6 : 12).frame(maxHeight: .infinity)
        }
        .background(moving ? Color(white: 0.2) : .clear).help("Drag to change the order")
    }
}
