import PDFKit
import SwiftUI
import UniformTypeIdentifiers

/// Builds the PDF of a resume that isn't approved yet: one at a time, and only the newest words.
@MainActor final class PaperMaker: ObservableObject {
    @Published private(set) var data: Data?
    @Published private(set) var problem = ""
    @Published private(set) var isBusy = false
    private var made: [String: Result<Data, Resume.Problem>] = [:], wanted: String?, of = "", running = false, timer: Timer?

    /// A page that is there already.
    func show(_ d: Data?, of place: String) { wanted = nil; timer?.invalidate(); of = place; problem = ""; isBusy = false; if data != d { data = d } }
    /// The old page stays until the new one is done. While someone types, it waits for a pause.
    func make(_ text: String, of place: String, build: @escaping @Sendable (String) -> Result<Data, Resume.Problem>) {
        guard wanted != text || of != place else { return }
        let typing = of == place && data != nil && wanted != nil
        if of != place { data = nil }
        wanted = text; of = place; timer?.invalidate()
        if let r = made[text] { return take(r) }
        isBusy = true
        timer = .scheduledTimer(withTimeInterval: typing ? 0.6 : 0, repeats: false) { [weak self] _ in MainActor.assumeIsolated { self?.run(build) } }
    }
    private func take(_ r: Result<Data, Resume.Problem>) {
        isBusy = false
        switch r { case .success(let d): data = d; problem = ""; case .failure(let e): problem = e.text }
    }
    private func run(_ build: @escaping @Sendable (String) -> Result<Data, Resume.Problem>) {
        guard !running, let t = wanted, made[t] == nil else { return }
        running = true
        DispatchQueue.global(qos: .userInitiated).async {
            let r = build(t)
            DispatchQueue.main.async { [self] in
                running = false; if made.count > 20 { made = [:] }; made[t] = r
                if let w = wanted { if let r = made[w] { take(r) } else if timer?.isValid != true { run(build) } }
            }
        }
    }
}

extension Resume {
    /// The lines that aren't in the old PDF, for each page: from where to where, as a part of its height.
    static func newLines(_ new: Data, than old: Data?) -> [Int: [ClosedRange<Double>]] {
        func lines(_ p: PDFPage) -> [(String, CGRect)] { (p.selection(for: p.bounds(for: .mediaBox))?.selectionsByLine() ?? []).map { ((($0.string ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")), $0.bounds(for: p)) }.filter { !$0.0.isEmpty } }
        func pages(_ d: PDFDocument) -> [PDFPage] { (0..<d.pageCount).compactMap(d.page) }
        guard let old = old.flatMap(PDFDocument.init(data:)), let new = PDFDocument(data: new) else { return [:] }
        let known = Set(pages(old).flatMap(lines).map(\.0)); var out: [Int: [ClosedRange<Double>]] = [:]
        for (i, p) in pages(new).enumerated() {
            let h = Double(p.bounds(for: .mediaBox).height)
            for r in lines(p).filter({ !known.contains($0.0) }).map({ (1 - Double($0.1.maxY) / h)...(1 - Double($0.1.minY) / h) }).sorted(by: { $0.lowerBound < $1.lowerBound }) {
                if let l = out[i]?.last, r.lowerBound - l.upperBound < 0.012 { out[i]![out[i]!.count - 1] = l.lowerBound...max(l.upperBound, r.upperBound) } else { out[i, default: []].append(r) }
            }
        }
        return out
    }
}

extension Places {
    struct Leaf: Identifiable, Equatable {
        var path: String, text: String
        var id: String { path }
        /// 01-headline-and-intro.md is Headline and intro.
        var name: String { let n = ((path as NSString).lastPathComponent as NSString).deletingPathExtension.replacing(#/^\d+[-_. ]+/#, with: "").replacing(#/[-_]/#, with: " "); return n.prefix(1).uppercased() + n.dropFirst() }
    }
    /// The texts of a place: LinkedIn has one for each part of the profile, in one folder.
    static func leaves(_ p: Place) -> [Leaf] {
        guard p.kind == .linkedin else { return [Leaf(path: p.path, text: p.text)] }
        let dir = (p.path as NSString).deletingLastPathComponent
        let l = ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.lowercased().hasSuffix(".md") && !$0.hasPrefix(".") }.sorted().compactMap { n in (try? String(contentsOfFile: dir + "/" + n, encoding: .utf8)).map { Leaf(path: dir + "/" + n, text: dir + "/" + n == p.path ? p.text : $0) } }
        return l.isEmpty ? [Leaf(path: p.path, text: p.text)] : l
    }
}

/// A place of the profile as it looks to others, now and with the change that is open on the right.
struct PreviewView: View {
    @ObservedObject var profile: ProfileModel
    let place: Place
    @StateObject private var maker = PaperMaker()
    @State private var leaves: [Places.Leaf] = []
    @State private var leaf = ""                    // the text that is shown, when there are several
    @State private var blocks: [Markdown.Block] = []
    @State private var fresh: Set<Int> = []
    @State private var marks: [Int: [ClosedRange<Double>]] = [:]
    @State private var before: Data?                // the PDF that is there now

    private var others: [Place] { profile.places.filter(ProfileModel.canPreview) }
    private var change: String? { place.kind == .resume || leaf == place.path ? profile.proposed(place) : nil }
    /// What has to be shown. When it differs, it is drawn again.
    private struct Want: Equatable { var place: String, text: String, change: String?, leaf: String }
    private var want: Want { .init(place: place.id, text: place.text, change: profile.showsBefore ? nil : change, leaf: leaf) }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Button { profile.preview = nil } label: { Image(systemName: "chevron.left").font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.normal).frame(width: 28, height: 28).background(Circle().fill(Color.white.opacity(0.1))).contentShape(Circle()) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction).help("Back to Profile (Esc)").accessibilityLabel("Back to Profile")
                // With a change open, the places are on the right already.
                if profile.pick == nil { HStack(spacing: 6) { ForEach(others) { p in tab(p.name, icon: p.kind == .resume ? "doc.text" : p.kind == .linkedin ? "text.bubble" : "person.crop.square", on: p.id == place.id) { profile.preview = p.id } } } }
                else { Text(ProfileModel.title(place)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Ink.strong).lineLimit(1).padding(.leading, 4) }
                Spacer(minLength: 6)
                status
                if change != nil { Picker("", selection: $profile.showsBefore) { Text("Before").tag(true); Text("After").tag(false) }.pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel("Before or after the change") }
                IconButton(icon: "arrow.up.forward.square", name: "Open the file") { profile.openFile(place.kind == .resume ? ProfileModel.pdfPath(place) : leaf) }
            }.padding(.horizontal, 16).padding(.top, 28).padding(.bottom, 12)
            if leaves.count > 1, place.kind != .resume { Flow { ForEach(leaves) { l in tab(l.name, on: l.path == leaf) { leaf = l.path } } }.padding(.horizontal, 16).padding(.bottom, 12) }
            Rectangle().fill(Ink.line).frame(height: 1)
            if place.kind == .resume {
                if let d = maker.data { PaperPages(data: d, marks: marks, most: 880, key: place.id).opacity(maker.isBusy ? 0.6 : 1) } else if maker.problem.isEmpty { VStack(spacing: 10) { ProgressView(); Text("Making the PDF").font(.system(size: 13)).foregroundStyle(Ink.quiet) }.frame(maxWidth: .infinity, maxHeight: .infinity) } else { Color.clear }
            } else {
                MarkdownView(blocks: blocks, fresh: fresh, folder: (leaf as NSString).deletingLastPathComponent, key: "\(leaf) \(profile.showsBefore)", copy: { profile.copy($0, "text") }) { u in
                    if let l = leaves.first(where: { $0.path == u.path }), u.isFileURL { leaf = l.path } else { profile.openLink(u) }
                }
            }
        }
        .onAppear(perform: read).onChange(of: place) { old, new in if old.id != new.id { leaf = "" }; read() }.onChange(of: want) { draw() }
        .onChange(of: maker.data) { mark() }
    }
    private func tab(_ name: String, icon: String? = nil, on: Bool, show: @escaping () -> Void) -> some View {
        Button(action: show) {
            HStack(spacing: 5) { if let icon { Image(systemName: icon).font(.system(size: 10.5)) }; Text(name).font(.system(size: 12, weight: on ? .semibold : .regular)).lineLimit(1) }
                .foregroundStyle(on ? Ink.strong : Ink.normal).padding(.horizontal, 11).frame(height: 26).background(Capsule().fill(Color.white.opacity(on ? 0.16 : 0.06))).contentShape(Capsule())
        }.buttonStyle(.plain).fixedSize()
    }
    @ViewBuilder private var status: some View {
        if place.kind == .resume {
            if !maker.problem.isEmpty { Text("It couldn't be made: \(maker.problem)").font(.system(size: 12)).foregroundStyle(Ink.needs).lineLimit(1).help(maker.problem) }
            else if maker.isBusy { ProgressView().controlSize(.small) }
            else if let n = maker.data.flatMap(Resume.pages) {
                // A longer resume isn't taken, so it says so before.
                let was = before.flatMap(Resume.pages) ?? n
                Text(n > was ? "\(count(n, "page")), it was \(was)" : count(n, "page")).font(.system(size: 12)).foregroundStyle(n > was ? Ink.needs : Ink.quiet).fixedSize()
            }
        }
    }
    private func read() {
        if place.kind == .resume { before = profile.pdf(place) } else { leaves = profile.leaves(place); if !leaves.contains(where: { $0.path == leaf }) { leaf = leaves.contains { $0.path == place.path } ? place.path : leaves.first?.path ?? "" } }
        draw()
    }
    private func draw() {
        let w = want
        guard place.kind != .resume else {
            if w.change == nil, let before { maker.show(before, of: place.id) } else { maker.make(w.change ?? w.text, of: place.id, build: profile.builder(place)) }
            return mark()
        }
        let old = leaf == place.path ? place.text : leaves.first { $0.path == leaf }?.text ?? "", was = Markdown.blocks(old)
        if let c = w.change { let l = Markdown.blocks(c); fresh = Markdown.new(l, than: was); blocks = l } else { fresh = []; blocks = was }
    }
    private func mark() { marks = want.change == nil ? [:] : maker.data.map { Resume.newLines($0, than: before) } ?? [:] }
}

/// The pages of a PDF on a desk, next to each other when there is room for it.
struct PaperPages: View {
    let data: Data
    var marks: [Int: [ClosedRange<Double>]] = [:], most = Double.infinity, key = ""
    var body: some View {
        GeometryReader { g in
            let d = CGDataProvider(data: data as CFData).flatMap(CGPDFDocument.init), n = max(1, d?.numberOfPages ?? 0)
            let pair = n > 1 && g.size.width > 1254, w = min(most, pair ? (g.size.width - 54) / 2 : g.size.width - 36)
            ScrollViewReader { s in ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(w), spacing: 18), count: pair ? 2 : 1), spacing: 14) {
                    ForEach(0..<n, id: \.self) { i in
                        let p = d?.page(at: i + 1), b = p?.getBoxRect(.mediaBox) ?? CGRect(origin: .zero, size: Page.size), h = w * b.height / b.width
                        PaperView(page: p).frame(width: w, height: h).shadow(color: .black.opacity(0.4), radius: 8, y: 3).overlay(alignment: .topLeading) {
                            ForEach(Array((marks[i] ?? []).enumerated()), id: \.offset) { _, r in Capsule().fill(Color(red: 0.16, green: 0.65, blue: 0.36)).frame(width: 3, height: max(6, (r.upperBound - r.lowerBound) * h)).offset(x: w * 0.03, y: r.lowerBound * h).accessibilityHidden(true) }
                        }
                    }
                }.padding(18).frame(maxWidth: .infinity)
            }
            // To the first change, once. It stays where it is while someone types.
            .task(id: key + (marks.isEmpty ? "" : "!")) {
                guard let i = marks.keys.min(), let r = marks[i]?.first, let b = d?.page(at: i + 1)?.getBoxRect(.mediaBox), !Self.shows(r, page: i, height: w * b.height / b.width, in: g.size.height, pair: pair) else { return }
                try? await Task.sleep(for: .milliseconds(60)); s.scrollTo(i, anchor: UnitPoint(x: 0.5, y: r.lowerBound))
            } }
        }.background(Color(white: 0.16)).accessibilityLabel("Preview of the PDF")
    }
    /// A change near the top of the first row is in view already.
    static func shows(_ r: ClosedRange<Double>, page: Int, height: Double, in room: Double, pair: Bool) -> Bool { page < (pair ? 2 : 1) && 18 + r.upperBound * height < room }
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

// MARK: Texts

struct MarkdownView: View {
    let blocks: [Markdown.Block], fresh: Set<Int>, folder: String, key: String
    let copy: (String) -> Void, open: (URL) -> Void
    var body: some View {
        ScrollViewReader { s in
            ScrollView {
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { i, b in
                        part(b).frame(maxWidth: .infinity, alignment: b.centered ? .center : .leading).multilineTextAlignment(b.centered ? .center : .leading)
                            .overlay(alignment: .leading) { if fresh.contains(i) { Capsule().fill(Ink.good).frame(width: 3).offset(x: -14).accessibilityLabel("Changed") } }
                            .padding(.top, i == 0 ? 0 : space(b, after: blocks[i - 1])).id(i)
                    }
                }.frame(maxWidth: 960).padding(.horizontal, 30).padding(.vertical, 24).frame(maxWidth: .infinity)
            }
            .task(id: key + (fresh.isEmpty ? "" : "!")) { if let i = fresh.min() { try? await Task.sleep(for: .milliseconds(60)); s.scrollTo(max(0, i - 1), anchor: .top) } }
        }.environment(\.openURL, OpenURLAction { open($0); return .handled })
    }
    private func space(_ b: Markdown.Block, after a: Markdown.Block) -> Double {
        switch (a.kind, b.kind) { case (.item, .item): return 5; case (_, .heading(let n, _)): return n < 3 ? 26 : 20; case (.line, _), (_, .line): return 18; default: return 11 }
    }
    @ViewBuilder private func part(_ b: Markdown.Block) -> some View {
        switch b.kind {
        case .heading(let n, let s): words(s, size: [24, 19, 16, 14, 13, 12][min(5, n - 1)], weight: .semibold, color: Ink.strong)
        case .text(let s): words(s)
        case .item(let d, let m, let s): HStack(alignment: .firstTextBaseline, spacing: 8) { Text(m).font(.system(size: 13.5)).foregroundStyle(Ink.quiet).monospacedDigit().frame(minWidth: 14, alignment: .trailing); words(s) }.padding(.leading, Double(d) * 22)
        case .quote(let s): words(s, color: Ink.quiet).padding(.leading, 12).overlay(alignment: .leading) { Rectangle().fill(Color.white.opacity(0.2)).frame(width: 3) }
        case .code(let s):
            Text(s).font(.system(size: 12, design: .monospaced)).lineSpacing(4).foregroundStyle(Ink.normal).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 14).padding(.trailing, 44).padding(.vertical, 12).background(RoundedRectangle(cornerRadius: 8).fill(Ink.card))
                .overlay(alignment: .topTrailing) { IconButton(icon: "doc.on.doc", name: "Copy this") { copy(s) }.padding(.top, 6).padding(.trailing, 8) }
        case .table(let rows): table(rows)
        case .pictures(let l):
            if l.count == 1, Markdown.badge(l[0].source) == nil { Picture(p: l[0], folder: folder, height: 260, open: open) }
            else { Flow(gap: 8) { ForEach(Array(l.enumerated()), id: \.offset) { _, p in Picture(p: p, folder: folder, height: 120, open: open) } }.fixedSize(horizontal: b.centered, vertical: true) }
        case .line: Rectangle().fill(Color.white.opacity(0.12)).frame(height: 1)
        }
    }
    private func words(_ s: String, size: Double = 13.5, weight: Font.Weight = .regular, color: Color = Ink.normal) -> some View {
        Text(Self.styled(s, folder, size)).font(.system(size: size, weight: weight)).lineSpacing(3.5).foregroundStyle(color).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
    }
    private func table(_ rows: [[String]]) -> some View {
        let n = rows.map(\.count).max() ?? 0
        return Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 20, verticalSpacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                if i > 0 { Line(inset: 0).gridCellUnsizedAxes(.horizontal) }
                GridRow { ForEach(0..<n, id: \.self) { c in words(c < r.count ? r[c] : "", size: 12.5, weight: i == 0 ? .semibold : .regular, color: i == 0 ? Ink.strong : Ink.normal) } }.padding(.vertical, 7)
            }
        }.padding(.horizontal, 14).background(RoundedRectangle(cornerRadius: 8).fill(Ink.card))
    }
    /// Bold, links and the like. `Code` gets a gray ground.
    static func styled(_ s: String, _ folder: String, _ size: Double) -> AttributedString {
        guard var a = try? AttributedString(markdown: s, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace), baseURL: URL(fileURLWithPath: folder, isDirectory: true)) else { return AttributedString(s) }
        for r in a.runs { if r.inlinePresentationIntent?.contains(.code) == true { a[r.range].backgroundColor = Color.white.opacity(0.1); a[r.range].font = .system(size: size * 0.92, design: .monospaced) }; if r.link != nil { a[r.range].foregroundColor = Ink.link } }
        return a
    }
}

/// A sign, a picture from the folder, or the name of one that is somewhere on the web. Nothing is loaded from there.
private struct Picture: View {
    let p: Markdown.Picture, folder: String, height: Double
    let open: (URL) -> Void
    @State private var image: NSImage?
    @State private var looked = false
    private var file: URL? { p.source.contains("://") ? nil : URL(fileURLWithPath: p.source.removingPercentEncoding ?? p.source, relativeTo: URL(fileURLWithPath: folder, isDirectory: true)).absoluteURL }
    var body: some View {
        Button { if let u = p.link.flatMap({ URL(string: $0) }) ?? file ?? URL(string: p.source) { open(u) } } label: {
            if let b = Markdown.badge(p.source) {
                HStack(spacing: 0) { if !b.label.isEmpty { Text(b.label).padding(.horizontal, 7).frame(height: 20).background(Color(white: 0.33)) }; Text(b.text).padding(.horizontal, 7).frame(height: 20).background(Color(hex: b.color)) }
                    .font(.system(size: 11)).foregroundStyle(.white).fixedSize().clipShape(RoundedRectangle(cornerRadius: 4)).overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(Color.white.opacity(0.18)))
            } else if let image { Image(nsImage: image).resizable().interpolation(.high).scaledToFit().frame(height: min(height, max(20, image.size.height))).clipShape(RoundedRectangle(cornerRadius: 6)) }
            else {
                HStack(spacing: 6) { Image(systemName: file == nil || !looked ? "photo" : "exclamationmark.triangle.fill").foregroundStyle(file == nil || !looked ? Ink.quiet : Ink.needs); Text(p.name.isEmpty ? (p.source as NSString).lastPathComponent : p.name).lineLimit(1); if file != nil, looked { Text("isn't there").foregroundStyle(Ink.needs) } }
                    .font(.system(size: 12)).foregroundStyle(Ink.normal).padding(.horizontal, 12).frame(height: 32).background(RoundedRectangle(cornerRadius: 6).fill(Ink.card))
            }
        }.buttonStyle(.plain).help(p.name).accessibilityLabel(p.name)
        .task(id: file) { guard let file, Markdown.badge(p.source) == nil else { return }; image = await Task.detached { Self.small(file) }.value; looked = true }
    }
    /// Screenshots are large, and there can be twenty of them.
    nonisolated private static func small(_ u: URL) -> NSImage? {
        guard let s = CGImageSourceCreateWithURL(u as CFURL, nil), let i = CGImageSourceCreateThumbnailAtIndex(s, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 1400, kCGImageSourceCreateThumbnailWithTransform: true] as CFDictionary) else { return NSImage(contentsOf: u) }       // drawings in SVG
        return NSImage(cgImage: i, size: NSSize(width: i.width / 2, height: i.height / 2))
    }
}
private extension Color { init(hex: String) { let n = Int(hex, radix: 16) ?? 0; self.init(red: Double(n >> 16 & 255) / 255, green: Double(n >> 8 & 255) / 255, blue: Double(n & 255) / 255) } }

/// Opens the preview of a place, or of the first one that has one.
struct PreviewPill: View {
    @ObservedObject var profile: ProfileModel
    let place: Place?, all: [Place]
    var body: some View {
        let l = all.filter(ProfileModel.canPreview), on = profile.preview != nil
        if on || !l.isEmpty { Pill(text: on ? "Hide preview" : "Preview", icon: on ? "eye.slash" : "eye") { if on { profile.preview = nil } else if let p = l.first(where: { $0.id == place?.id }) ?? l.first { profile.showsBefore = false; profile.shownPlace = p.id; profile.preview = p.id } } }
    }
}

extension ProfileModel {
    /// The portfolio is a site, and looks different on every screen.
    static func canPreview(_ p: Place) -> Bool { p.kind != .portfolio }
    static func title(_ p: Place) -> String { p.name + (p.kind == .resume ? " resume" : "") }
    nonisolated static func pdfPath(_ p: Place) -> String { String(p.path.dropLast(4)) + ".pdf" }
    var previewed: Place? { preview.flatMap { id in places.first { $0.id == id && Self.canPreview($0) } } }

    /// The file with the change that is open on the right. Nil when that changes nothing here.
    func proposed(_ p: Place) -> String? {
        let t: String?
        switch pick {
        case .draft(let id): t = saved.drafts.first { $0.id == id && $0.places.contains(p.id) }.flatMap { Insert.new($0, p) }
        case .mismatch(let id): if case .addTo(let to, let project)? = mismatches.first(where: { $0.id == id })?.fix, to == p.id { t = fromPortfolio(project, to: p)?.1 } else { t = nil }
        case .remove(let n): t = removeFrom.contains(p.id) && p.shows(n) != nil && !Remove.isOnly(n, p) ? Remove.new(n, p) : nil
        case .removed, nil: t = nil
        }
        return t == p.text ? nil : t
    }
    func pdf(_ p: Place) -> Data? { Sample.has(p) ? Sample.pdf(p.text) : FileManager.default.contents(atPath: Self.pdfPath(p)) }
    func builder(_ p: Place) -> @Sendable (String) -> Result<Data, Resume.Problem> { let n = (p.path as NSString).lastPathComponent, s = Sample.has(p); return { Resume.build(s ? Sample.paper($0) : $0, name: n) } }
    func leaves(_ p: Place) -> [Places.Leaf] { Sample.has(p) ? Sample.leaves(p) : Places.leaves(p) }

    func openFile(_ path: String) { openLink(URL(fileURLWithPath: path)) }
    /// Pictures, films and papers open. Any other file is only shown in the Finder, because opening can start it.
    func openLink(_ u: URL) {
        guard !isSample else { return }
        guard u.isFileURL else { if ["https", "http", "mailto"].contains(u.scheme?.lowercased()) { NSWorkspace.shared.open(u) }; return }
        guard FileManager.default.fileExists(atPath: u.path) else { return tell("\(u.lastPathComponent) isn't there", problem: true) }
        if Self.opens(u) { NSWorkspace.shared.open(u) } else { NSWorkspace.shared.activateFileViewerSelecting([u]) }
    }
    nonisolated static func opens(_ u: URL) -> Bool {
        let e = u.pathExtension.lowercased(); if ["md", "tex", "txt", "pdf"].contains(e) { return true }
        return UTType(filenameExtension: e).map { t in t.conforms(to: .image) || t.conforms(to: .movie) } ?? false
    }
}
