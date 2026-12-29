import SwiftUI

/// Everything about one task.
struct JobPage: View {
    let job: Job, activity: String
    @ObservedObject var model: PanelModel

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(job.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.strong).lineLimit(3).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 12)
            HStack(spacing: 6) {
                chip(job.project, icon: "folder.fill").help(shortPath(job.folder))
                chip(job.provider.name); chip(job.permission.name)
                if job.state == .running { TimelineView(.periodic(from: .now, by: 1)) { _ in chip(shortTime(job.time), icon: "clock") } } else if job.worked >= 1 { chip(shortTime(job.worked), icon: "clock") }
                if !changesText(job).isEmpty { chip(changesText(job)) }
            }
            .padding(.horizontal, 12).padding(.top, 9)
            state.padding(.horizontal, 12).padding(.top, 14)
            if job.problem == .folder { Text(shortPath(job.folder)).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Ink.strong).textSelection(.enabled).padding(.leading, Metrics.text).padding(.trailing, 12).padding(.top, 5) }

            if !job.refused.isEmpty {
                if job.problem == .refused { Color.clear.frame(height: 10) } else { Header(text: "What it wasn't allowed to do") }
                card(Ink.alert) { ForEach(Array(job.refused.enumerated()), id: \.offset) { i, a in RefusedRow(action: a).overlay(alignment: .top) { if i > 0 { divider.padding(.leading, 12 - Metrics.text) } } } }
            }
            if !job.result.isEmpty { Header(text: job.state == .done && !job.skipped ? "Result" : "What it said last"); block(job.result) }
            Header(text: "The task"); block(job.text)
            if !job.files.isEmpty {
                Header(text: "Changed files")
                block(job.files.prefix(12).joined(separator: "\n") + ((job.fileCount ?? 0) > 12 ? "\nand \(job.fileCount! - 12) more" : ""), mono: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading).padding(.bottom, 2)
    }

    @ViewBuilder private var state: some View {
        switch job.state {
        case .needsYou: words(job.problem == .folder ? "It came from the command line and wants to work in a folder you haven't allowed yet."
            : job.problem == .refused ? job.refused.count == 1 ? "It wasn't allowed to do this, so it stopped here." : "It wasn't allowed to do these \(job.refused.count) things, so it stopped here." : sentence(job.note), "exclamationmark.bubble.fill", Ink.needs)
        case .running: words(job.stopping != nil ? "Stopping" : activity.isEmpty ? "Working" : activity, nil, Ink.link)
        case .waiting: words(sentence(job.note.isEmpty ? "Waits for its turn" : job.note), "clock", Ink.quiet)
        case .done: words(job.skipped ? "Skipped. \(sentence(job.note))" : "Done \(job.finished.map { at($0) } ?? "")", job.skipped ? "arrow.turn.up.right" : "checkmark", job.skipped ? Ink.quiet : Ink.good)
        }
    }
    private func words(_ t: String, _ icon: String?, _ c: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Metrics.iconGap) {
            if let icon { Image(systemName: icon).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(c).frame(width: 16) } else { Ring().frame(width: 16).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 1 } }
            Text(verbatim: t).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.normal).lineLimit(4).fixedSize(horizontal: false, vertical: true)
        }
    }
    private func chip(_ t: String, icon: String? = nil) -> some View {
        HStack(spacing: 5) {
            if let icon { Image(systemName: icon).font(.system(size: 9.5)).foregroundStyle(Ink.quiet) }
            Text(t).font(.system(size: 11.5)).foregroundStyle(Ink.normal).lineLimit(1)
        }
        .padding(.horizontal, 9).frame(height: 22).background(Capsule().fill(Color.white.opacity(0.08)))
    }
    /// Whatever a program wrote is shown as plain text, never as Markdown or links.
    private func block(_ t: String, mono: Bool = false) -> some View {
        Text(verbatim: t.count > 20_000 ? t.prefix(20_000) + "\n…" : t).font(mono ? .system(size: 11.5, design: .monospaced) : .system(size: 12.5)).foregroundStyle(Ink.normal).lineSpacing(2)
            .textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 12).padding(.vertical, 10).background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Ink.card))
    }
}

struct RefusedRow: View {
    let action: Action
    var body: some View {
        let shown = action.shown
        VStack(alignment: .leading, spacing: 5) {
            HStack { Text(action.what); Spacer(); if let also = shown.also { Text(verbatim: also) } }.font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
            Text(verbatim: shown.text.count > 3000 ? shown.text.prefix(3000) + "\n…" : shown.text).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Ink.strong).textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 10).padding(.vertical, 7).background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.black.opacity(0.35)))
            if let no = action.cannotAllow { Text(no).font(.system(size: 11.5)).foregroundStyle(Ink.needs).fixedSize(horizontal: false, vertical: true) }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
    }
}

/// What can be done about it, always in sight.
struct JobBar: View {
    let job: Job
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel
    var body: some View {
        let d = deeds(job, engine, model)
        if !d.isEmpty {
            HStack(spacing: 8) {
                ForEach(d) { d in Pill(text: d.name, look: d.main ? .main : .plain, focused: model.rings(d.id), action: d.go).help(d.help) }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 2).padding(.top, 12)
        }
    }
}

struct SettingsPage: View {
    @ObservedObject var engine: Engine
    @ObservedObject var model: PanelModel

    /// A number with a minus and a plus.
    struct Step { let id: String, name: String, value: String, change: (Int) -> Void }
    static func steps(_ e: Engine) -> [Step] {
        func percent(_ k: WritableKeyPath<Settings, Int>) -> (Int) -> Void { { d in e.set { $0[keyPath: k] = min(90, max(0, $0[keyPath: k] + d * 5)) } } }
        let times = [15, 30, 60, 120, 180, 240, 360, 480, 720, 1440], now = e.settings.maxMinutes
        return [Step(id: "five", name: "5-hour limit", value: "\(e.settings.keepFiveHour)%", change: percent(\.keepFiveHour)),
                Step(id: "week", name: "Weekly limit", value: "\(e.settings.keepWeekly)%", change: percent(\.keepWeekly)),
                Step(id: "time", name: "Longest time for one task", value: shortTime(Double(now) * 60)) { d in
                    if let t = d > 0 ? times.first(where: { $0 > now }) : times.last(where: { $0 < now }) { e.set { $0.maxMinutes = t } }
                }]
    }

    var body: some View {
        let s = Self.steps(engine)
        VStack(spacing: 0) {
            Header(text: "Kept for your own work").padding(.top, -8)
            card { step(s[0]); step(s[1]).overlay(alignment: .top) { line } }
            Text("Lineup starts no task when less than this is left, for Claude and Codex alike.").font(.system(size: 11)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 7)
            Header(text: "Tasks")
            card { step(s[2]) }
            Header(text: "Folders it may work in") { LinkText(text: "Add", focused: model.rings("addFolder")) { model.chooseFolder { engine.allowFolder($0) } } }
            card {
                if engine.settings.allowed.isEmpty { Text("None yet. Choosing a folder for a task adds it here.").font(.system(size: 12)).foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).frame(height: Metrics.oneLine) }
                ForEach(Array(engine.settings.allowed.enumerated()), id: \.element) { i, f in
                    HStack(spacing: 8) {
                        Text((f as NSString).lastPathComponent).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Ink.strong).layoutPriority(1)
                        Text(shortPath((f as NSString).deletingLastPathComponent)).font(.system(size: 11.5)).foregroundStyle(Ink.quiet).truncationMode(.middle)
                        Spacer(minLength: 8)
                        IconButton(icon: "xmark", name: "Stop working in this folder", focused: model.rings(f)) { engine.removeFolder(f) }
                    }
                    .lineLimit(1).padding(.leading, 12).padding(.trailing, 6).frame(height: Metrics.oneLine).overlay(alignment: .top) { if i > 0 { line } }.id(f)
                }
            }
            Header(text: "Lineup")
            card {
                HStack {
                    Text("Open at login").font(.system(size: 12.5)).foregroundStyle(Ink.normal)
                    Spacer()
                    Choice(items: [(true, "On"), (false, "Off")], chosen: model.opensAtLogin, focused: model.rings("login")) { if $0 != model.opensAtLogin { model.toggleLogin() } }
                }
                .padding(.horizontal, 12).frame(height: 38)
                HStack {
                    Text("Open from any app").font(.system(size: 12.5)).foregroundStyle(Ink.normal)
                    Spacer()
                    Text(model.hasShortcut ? "Control + Option + L" : "Control + Option + L is taken by another app").font(.system(size: 12)).foregroundStyle(model.hasShortcut ? Ink.quiet : Ink.needs)
                }
                .padding(.horizontal, 12).frame(height: 38).overlay(alignment: .top) { line }
            }
            HStack(spacing: 10) {
                Pill(text: "Quit Lineup", focused: model.rings("quit")) { model.quit() }
                Text(engine.running == nil ? "Nothing runs while it is closed." : "The running task carries on.").font(.system(size: 11.5)).foregroundStyle(Ink.quiet)
                Spacer()
            }
            .padding(.top, 14).padding(.horizontal, 2).padding(.bottom, 2)
        }
    }

    private var line: some View { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1).padding(.leading, 12) }
    private func step(_ s: Step) -> some View {
        HStack(spacing: 4) {
            Text(s.name).font(.system(size: 12.5)).foregroundStyle(Ink.normal)
            Spacer()
            HStack(spacing: 2) {
                IconButton(icon: "minus", name: "Less") { s.change(-1) }
                Text(s.value).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Ink.strong).monospacedDigit().frame(minWidth: 40)
                IconButton(icon: "plus", name: "More") { s.change(1) }
            }
            .focusRing(model.rings(s.id), radius: 8)
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 38).id(s.id)
    }
}
