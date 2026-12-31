import AppKit
import CoreText

/// Makes a resume for one job from the ones there are. Lines are moved and projects swapped, only the headline and the summary are new words.
enum Tailor {
    struct Parts: Equatable { var headline: [String] = [], summary = "", skills: [String] = [], lead: [String] = [], projects: [String] = [] }
    struct Block: Equatable { var name: String, lines: [String] }

    private static func live(_ l: String) -> Bool { !l.trimmingCharacters(in: .whitespaces).hasPrefix("%") }
    private static func section(_ l: [String], _ name: String) -> Range<Int>? {
        guard let a = l.firstIndex(where: { live($0) && $0.contains("\\section{") && $0.contains(name) }) else { return nil }
        return a + 1..<(l[(a + 1)...].firstIndex { $0.contains("\\section{") || $0.contains("\\end{document}") || $0.hasPrefix("%-----") } ?? l.count)
    }
    /// Lines like \item{\textbf{Name:} ...}
    private static func named(_ l: [String], _ r: Range<Int>, _ command: String) -> [(at: Int, name: String)] {
        r.compactMap { i in
            let t = l[i].trimmingCharacters(in: .whitespaces)
            guard t.hasPrefix("\\\(command){\\textbf{"), let e = t.range(of: ":}") else { return nil }
            return (i, words(String(t[t.index(t.startIndex, offsetBy: command.count + 10)..<e.lowerBound])))
        }
    }
    private static func headline(_ l: [String]) -> Int? { l.firstIndex { $0.contains("\\begin{center}") }.flatMap { c in l[c...].firstIndex { $0.trimmingCharacters(in: .whitespaces).hasPrefix("{\\small ") } } }
    private static func lead(_ l: [String]) -> [(at: Int, name: String)] {
        guard let s = section(l, "Experience"), let a = l[s].firstIndex(where: { live($0) && $0.contains("\\resumeItemListStart") }), let b = l[a..<s.upperBound].firstIndex(where: { $0.contains("\\resumeItemListEnd") }) else { return [] }
        return named(l, a..<b, "resumeItem")
    }
    private static func blocks(_ l: [String]) -> [(at: ClosedRange<Int>, block: Block)] {
        guard let s = section(l, "Projects") else { return [] }
        var out: [(ClosedRange<Int>, Block)] = [], i = s.lowerBound
        while i < s.upperBound {
            guard live(l[i]), l[i].contains("\\resumeProjectHeading"), let e = l[i..<s.upperBound].firstIndex(where: { live($0) && $0.contains("\\resumeItemListEnd") }) else { i += 1; continue }
            let title = l[i...e].lazy.compactMap { $0.firstMatch(of: #/\\textbf\{((?:[^{}]|\{[^{}]*\})+)\}/#).map { words(String($0.1)) } }.first ?? ""
            out.append((i...e, Block(name: title.components(separatedBy: " – ")[0].components(separatedBy: ": ")[0].trimmingCharacters(in: .whitespaces), lines: Array(l[i...e])))); i = e + 1
        }
        return out
    }
    static func projects(_ tex: String) -> [Block] { blocks(tex.components(separatedBy: "\n")).map(\.block) }

    static func parts(_ tex: String) -> Parts {
        let l = tex.components(separatedBy: "\n"); var p = Parts()
        if let h = headline(l), let m = l[h].firstMatch(of: #/\{\\small (.*)\}/#) { p.headline = String(m.1).components(separatedBy: "$|$").map { words($0) } }
        if let s = section(l, "Summary") { p.summary = words(l[s].filter(live).joined(separator: " ")) }
        if let s = section(l, "Skills") { p.skills = named(l, s, "item").map(\.name) }
        p.lead = lead(l).map(\.name); p.projects = blocks(l).map(\.block.name)
        return p
    }

    /// `pool` is the resumes other projects may come from. Nil when the resume isn't laid out as expected.
    static func make(_ tex: String, _ a: Application, pool: [String]) -> String? {
        var l = tex.components(separatedBy: "\n")
        // From the bottom up, so the places of the lines above stay right.
        let now = blocks(l)
        if !a.projects.isEmpty {
            guard let first = now.first, let last = now.last else { return nil }
            let all = now.map(\.block) + pool.flatMap(projects), new = a.projects.compactMap { n in all.first { same($0.name, n) } }
            guard new.count == a.projects.count else { return nil }
            l.replaceSubrange(first.at.lowerBound...last.at.upperBound, with: Array(new.map(\.lines).joined(separator: [""])))
        }
        func reorder(_ items: [(at: Int, name: String)], _ names: [String]) {
            let old = items.map { l[$0.at] }, front = names.compactMap { n in items.firstIndex { same($0.name, n) } }
            var seen = Set<Int>(); let order = (front + Array(items.indices)).filter { seen.insert($0).inserted }
            for (i, x) in items.enumerated() { l[x.at] = old[order[i]] }
        }
        reorder(lead(l), a.lead)
        if let s = section(l, "Skills") { reorder(named(l, s, "item"), a.skills) }
        if !a.summary.isEmpty { guard let s = section(l, "Summary") else { return nil }; l.replaceSubrange(s, with: [Insert.tex(a.summary), ""]) }
        if !a.headline.isEmpty {
            guard let h = headline(l), let e = l[h].range(of: "}", options: .backwards) else { return nil }
            let pad = l[h].prefix { $0 == " " }; l[h] = "\(pad){\\small \(a.headline.map(Insert.tex).joined(separator: " $|$ "))\(l[h][e.lowerBound...])"
        }
        return l.joined(separator: "\n")
    }

    /// LaTeX as people read it.
    static func words(_ s: String) -> String {
        var t = s.replacing(#/\\href\{[^}]*\}\{([^}]*)\}/#) { String($0.1) }
        t = t.replacingOccurrences(of: "$\\sim$", with: "~").replacingOccurrences(of: "$\\times$", with: "x").replacingOccurrences(of: "$\\rightarrow$", with: "→").replacingOccurrences(of: "$|$", with: "|").replacingOccurrences(of: "---", with: "—").replacingOccurrences(of: "--", with: "–")
        t = t.replacing(#/\\([&%$#_{}])/#) { "\u{1}\($0.1.unicodeScalars.first!.value)\u{2}" }
        t = t.replacing(#/\\\\(\[[^\]]*\])?/#) { _ in " " }.replacing(#/\\[a-zA-Z]+\*?(\[[^\]]*\])?/#) { _ in "" }.replacing(#/[{}]/#) { _ in "" }
        t = t.replacing(#/\x{1}(\d+)\x{2}/#) { String(UnicodeScalar(UInt32($0.1)!)!) }
        return t.replacing(#/[ \t]+/#) { _ in " " }.trimmingCharacters(in: .whitespaces)
    }
    /// All a resume says, without the name and the ways to reach someone.
    static func facts(_ tex: String) -> String {
        guard let r = tex.range(of: "\\end{center}") ?? tex.range(of: "\\begin{document}") else { return words(tex) }
        return tex[r.upperBound...].components(separatedBy: "\n").filter { live($0) && !$0.contains("\\begin{") && !$0.contains("\\vspace") }.map { x -> String in
            let t = x.trimmingCharacters(in: .whitespaces)
            if let m = t.firstMatch(of: #/^\\section\{(.+)\}/#) { return "\n" + words(String(m.1)).uppercased() }
            if let m = t.firstMatch(of: #/^\\(?:resumeItem|item)\{(.+)\}$/#) { return "- " + words(String(m.1)) }
            return words(t.replacingOccurrences(of: "}{", with: "}, {"))
        }.filter { !$0.isEmpty }.joined(separator: "\n")
    }
    static func same(_ a: String, _ b: String) -> Bool { plain(a) == plain(b) }
}

/// The letter as a page, for forms that want a file.
enum LetterPage {
    static func pdf(_ text: String, _ a: About) -> Data {
        let out = NSMutableData(), size = CGSize(width: 612, height: 792); var box = CGRect(origin: .zero, size: size)
        guard let c = CGContext(consumer: CGDataConsumer(data: out)!, mediaBox: &box, [kCGPDFContextTitle: "Cover letter"] as CFDictionary) else { return Data() }
        let ink = CGColor(gray: 0.12, alpha: 1), quiet = CGColor(gray: 0.38, alpha: 1), all = NSMutableAttributedString()
        func add(_ s: String, _ f: Page.Face, _ n: Double, _ k: CGColor, after: Double) {
            var line = n * 0.42, end = after
            let p = withUnsafePointer(to: &line) { x in withUnsafePointer(to: &end) { y in CTParagraphStyleCreate([CTParagraphStyleSetting(spec: .lineSpacingAdjustment, valueSize: 8, value: x), CTParagraphStyleSetting(spec: .paragraphSpacing, valueSize: 8, value: y)], 2) } }
            all.append(NSAttributedString(string: s + "\n", attributes: [.init(kCTFontAttributeName as String): Page.font(f, n), .init(kCTForegroundColorAttributeName as String): k, .init(kCTParagraphStyleAttributeName as String): p]))
        }
        add("\(a.first) \(a.last)".trimmingCharacters(in: .whitespaces), .bold, 17, ink, after: 2)
        add([a.city.isEmpty ? "" : "\(a.city), \(a.country)", a.phone, a.email, a.website.replacing(#/^https?:\/\//#) { _ in "" }].filter { !$0.isEmpty }.joined(separator: "  |  "), .regular, 9, quiet, after: 24)
        for p in text.components(separatedBy: "\n").filter({ !$0.trimmingCharacters(in: .whitespaces).isEmpty }) { add(p, .regular, 10.5, ink, after: 9) }
        let set = CTFramesetterCreateWithAttributedString(all); var at = 0
        repeat {
            c.beginPDFPage(nil)
            let f = CTFramesetterCreateFrame(set, CFRange(location: at, length: 0), CGPath(rect: box.insetBy(dx: 72, dy: 68), transform: nil), nil)
            CTFrameDraw(f, c); let n = CTFrameGetVisibleStringRange(f).length; at += n; c.endPDFPage()
            if n == 0 { break }
        } while at < all.length
        c.closePDF(); return out as Data
    }
}
