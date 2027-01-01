import Foundation

/// The entry of one project in a file: finding it, reading it, and giving it new words. Whatever isn't about the words stays as it is.
enum Entry {
    /// As it is in the file. One that is shown comes before one that is hidden.
    static func text(_ name: String, _ p: Place) -> String? { text(name, p.text, p.kind) }
    static func text(_ name: String, _ t: String, _ kind: PlaceKind) -> String? {
        if kind == .portfolio { return item(name, t).map { String(t[$0]) } }
        let l = t.components(separatedBy: "\n")
        return lines(name, l, kind).map { l[$0].joined(separator: "\n") }
    }
    /// Only its words, to see whether they changed. Links, pictures and the order of things don't count.
    static func words(_ name: String, _ t: String, _ kind: PlaceKind) -> String? {
        guard let e = text(name, t, kind) else { return nil }
        guard kind == .portfolio else { return bare(e.replacing(#/(?m)^## \d+\. /#) { _ in "" }) }
        let j = (try? JSONSerialization.jsonObject(with: Data(e.utf8))) as? [String: Any] ?? [:]
        return bare(["title", "kicker", "description"].compactMap { j[$0] as? String }.joined(separator: " ") + (j["points"] as? [String] ?? []).joined(separator: " "))
    }

    private static func item(_ name: String, _ t: String) -> Range<String.Index>? { Remove.items(t)?.first { r in same(json(t[r])["title"] as? String ?? "", name) } }
    private static func json(_ s: Substring) -> [String: Any] { ((try? JSONSerialization.jsonObject(with: Data(s.utf8))) as? [String: Any]) ?? [:] }

    private static func lines(_ name: String, _ l: [String], _ kind: PlaceKind) -> Range<Int>? {
        switch kind {
        case .portfolio: return nil
        case .resume:
            guard let s = l.firstIndex(where: { $0.contains("\\section{Projects") }), let end = l[s...].firstIndex(where: { $0.contains("\\resumeSubHeadingListEnd") }) else { return nil }
            let heads = l[s..<end].indices.filter { l[$0].contains("\\resumeProjectHeading") }, found = heads.enumerated().compactMap { n, h -> (Range<Int>, Bool)? in
                let limit = n + 1 < heads.count ? heads[n + 1] : end
                guard let p = Places.projects((["\\section{Projects}"] + l[h..<limit]).joined(separator: "\n"), .resume).first, same(p.title, name), let to = l[h..<limit].firstIndex(where: { $0.contains("\\resumeItemListEnd") }) else { return nil }
                return (h..<to + 1, p.hidden)
            }
            return (found.first { !$0.1 } ?? found.first)?.0
        case .linkedin:
            var fence = false, start: Int?
            for (i, x) in l.enumerated() {
                if x.hasPrefix("```") { fence.toggle(); continue }
                if fence { continue }
                if let start, x.hasPrefix("## ") || x.contains("-->") || x.trimmingCharacters(in: .whitespaces) == "---" { return start..<i }
                if start == nil, x.hasPrefix("## "), Places.projects(x, .linkedin).first.map({ same($0.title, name) }) == true { start = i }
            }
            return start.map { $0..<l.count }
        case .github:
            var inside = false
            for (i, x) in l.enumerated() {
                if x.hasPrefix("#") { inside = x.lowercased().contains("project") }
                guard inside, let p = Places.projects("# Projects\n" + x, .github).first, same(p.title, name) else { continue }
                var to = i + 1; while to < l.count, l[to].first?.isWhitespace == true, !l[to].allSatisfy(\.isWhitespace) { to += 1 }
                return i..<to
            }
            return nil
        }
    }

    // MARK: Reading

    /// Its short name, points and date on a resume, or its date in the LinkedIn text, as people read them.
    static func read(_ name: String, _ p: Place) -> WriteUp.Words? {
        guard let e = text(name, p) else { return nil }
        let l = e.components(separatedBy: "\n"); var w = WriteUp.Words()
        switch p.kind {
        case .resume:
            guard let h = l.first(where: { $0.contains("{\\textbf{") }), let t = heading(h) else { return nil }
            w.kicker = plain(String(h[t].dropFirst(nameEnd(h[t])))); w.dates = date(h).map { plain(String(h[$0])) } ?? ""
            w.points = l.filter { $0.contains("\\resumeItem{") }.compactMap { x in x.range(of: "\\resumeItem{").flatMap { group(x, $0.upperBound) }.map { plain(String(x[$0])) } }
        case .linkedin: w.dates = l.first { $0.contains("**Dates:**") }.flatMap { $0.firstMatch(of: #/`([^`]*)`/#) }.map { String($0.1) } ?? ""
        case .portfolio, .github: break
        }
        return w
    }
    /// LaTeX as people read it, with ** around what is bold.
    static func plain(_ s: String) -> String { Tailor.words(s.replacing(#/\\textbf\{([^{}]*)\}/#) { "**\($0.1)**" }.replacing(#/\\texttt\{([^{}]*)\}/#) { "`\($0.1)`" }) }
    static func tex(_ s: String) -> String {
        guard let m = s.firstMatch(of: #/\*\*(.+?)\*\*|`([^`]+)`/#) else { return Insert.tex(s) }
        return Insert.tex(String(s[..<m.range.lowerBound])) + (m.1.map { "\\textbf{\(tex(String($0)))}" } ?? "\\texttt{\(Insert.tex(String(m.2 ?? "")))}") + tex(String(s[m.range.upperBound...]))
    }

    /// From after a brace to the one that closes it.
    private static func group(_ s: String, _ from: String.Index) -> Range<String.Index>? {
        var depth = 1, i = from
        while i < s.endIndex {
            if s[i] == "\\" { i = s.index(i, offsetBy: 2, limitedBy: s.endIndex) ?? s.endIndex; continue }
            if s[i] == "{" { depth += 1 } else if s[i] == "}" { depth -= 1; if depth == 0 { return from..<i } }
            i = s.index(after: i)
        }
        return nil
    }
    private static func heading(_ line: String) -> Range<String.Index>? { line.range(of: "{\\textbf{").flatMap { group(line, $0.upperBound) } }
    /// The last group of the line with the name.
    private static func date(_ line: String) -> Range<String.Index>? {
        guard let h = line.range(of: "{\\textbf{"), let first = group(line, line.index(after: h.lowerBound)), let b = line[first.upperBound...].dropFirst().firstIndex(of: "{") else { return nil }
        return group(line, line.index(after: b))
    }
    /// How long the name is, with what comes between it and the short name.
    private static func nameEnd(_ t: Substring) -> Int { [" -- ", " – ", ": "].compactMap { s in t.range(of: s).map { t.distance(from: t.startIndex, to: $0.upperBound) } }.min() ?? t.count }
    /// "Fernway: Trail Maps" with another short name.
    private static func titled(_ old: String, _ kicker: String, _ mark: String) -> String {
        let n = nameEnd(old[...])
        return kicker.isEmpty ? old : n < old.count ? old.prefix(n) + kicker : old + mark + kicker
    }

    // MARK: New words

    /// The file with the new words in the place of the old ones. One that is hidden stays hidden. Nil when it can't be done.
    static func revised(_ w: WriteUp, _ p: Place) -> String? {
        let out: String?
        switch p.kind {
        case .portfolio: out = portfolio(w, p.text)
        case .resume: out = resume(w, p)
        case .linkedin: out = linkedin(w, p)
        case .github: out = github(w, p.text)
        }
        return out.flatMap { Places.projects($0, p.kind) == p.projects ? $0 : nil }
    }

    private static func portfolio(_ w: WriteUp, _ t: String) -> String? {
        guard let r = item(w.name, t) else { return nil }
        var s = String(t[r]); let old = json(t[r])
        for (k, v) in [("kicker", w.kicker), ("description", w.about)] where !v.isEmpty && old[k] as? String != v { if let a = values(s)[k] { s.replaceSubrange(a, with: Insert.quoted(v)) } }
        for (k, v) in [("points", w.points.filter { !$0.isEmpty }), ("stack", w.stack.filter { !$0.isEmpty })] where !v.isEmpty && old[k] as? [String] != v {
            guard let a = values(s)[k] else { continue }
            let was = s[a], rows = was.components(separatedBy: "\n")
            let pad = rows.count > 2 ? String(rows[1].prefix { $0.isWhitespace }) : "", last = String((rows.last ?? "").prefix { $0.isWhitespace })
            s.replaceSubrange(a, with: rows.count > 2 ? "[\n" + v.map { pad + Insert.quoted($0) }.joined(separator: ",\n") + "\n\(last)]" : "[\(v.map(Insert.quoted).joined(separator: ", "))]")
        }
        let new = json(s[...]), mine = Set(["kicker", "description", "points", "stack"])
        guard !new.isEmpty, NSDictionary(dictionary: new.filter { !mine.contains($0.key) }) == NSDictionary(dictionary: old.filter { !mine.contains($0.key) }) else { return nil }
        return t.replacingCharacters(in: r, with: s)
    }
    /// Where the values of an object in JSON are.
    private static func values(_ s: String) -> [String: Range<String.Index>] {
        var out: [String: Range<String.Index>] = [:], depth = 0, i = s.startIndex, key: String?, from: String.Index?, word: String.Index?
        func end(_ at: String.Index) { if let k = key, let f = from { let v = s[f..<at], n = v.reversed().prefix { $0.isWhitespace }.count; out[k] = f..<s.index(at, offsetBy: -n) }; key = nil; from = nil }
        while i < s.endIndex {
            let c = s[i]
            if c == "\"" {
                var j = s.index(after: i); while j < s.endIndex, s[j] != "\"" { j = s.index(j, offsetBy: s[j] == "\\" ? 2 : 1, limitedBy: s.endIndex) ?? s.endIndex }
                guard j < s.endIndex else { return out }
                if depth == 1, from == nil { if key == nil { word = s.index(after: i); key = String(s[word!..<j]) } else { from = i } }
                i = s.index(after: j); continue
            }
            if depth == 1, key != nil, from == nil, c != ":", !c.isWhitespace { from = i }
            if c == "{" || c == "[" { depth += 1 } else if c == "}" || c == "]" { depth -= 1; if depth == 0 { end(i) } } else if c == ",", depth == 1 { end(i) }
            i = s.index(after: i)
        }
        return out
    }

    private static func resume(_ w: WriteUp, _ p: Place) -> String? {
        var l = p.text.components(separatedBy: "\n")
        guard let was = read(w.name, p), let r = lines(w.name, l, .resume), let h = l[r].firstIndex(where: { $0.contains("{\\textbf{") }), let a = l[r].firstIndex(where: { $0.contains("\\resumeItemListStart") }) else { return nil }
        let points = w[points: p.id].filter { !$0.isEmpty }, kicker = w[kicker: p.id], dates = w[dates: p.id]
        guard !points.isEmpty else { return nil }
        if points != was.points {
            let pad = l[a + 1..<r.upperBound].first { $0.contains("\\resumeItem{") }.map { $0.components(separatedBy: "\\resumeItem{")[0] } ?? String(l[a].prefix { $0 == "%" || $0.isWhitespace }) + "  "
            l.replaceSubrange(a + 1..<r.upperBound - 1, with: points.map { "\(pad)\\resumeItem{\(tex($0))}" })
        }
        // The date first, because it comes after the name on that line.
        if !dates.isEmpty, dates != was.dates, let d = date(l[h]) { l[h].replaceSubrange(d, with: Insert.tex(dates)) }
        if !kicker.isEmpty, kicker != was.kicker, let t = heading(l[h]) { let old = String(l[h][t]); l[h].replaceSubrange(t, with: titled(old, Insert.tex(kicker), " -- ")) }
        return l.joined(separator: "\n")
    }

    private static func linkedin(_ w: WriteUp, _ p: Place) -> String? {
        var l = p.text.components(separatedBy: "\n")
        guard let r = lines(w.name, l, .linkedin), let m = l[r.lowerBound].firstMatch(of: #/^## (?:\d+\.\s*)?/#), let a = l[r].firstIndex(where: { $0.hasPrefix("```") }), let b = l[(a + 1)..<r.upperBound].firstIndex(where: { $0.hasPrefix("```") }) else { return nil }
        let old = String(l[r.lowerBound][m.range.upperBound...]), new = titled(old, w.kicker, ": "), post = w.post.replacingOccurrences(of: "```", with: ""), skills = w.skills.filter { !$0.isEmpty }
        l[r.lowerBound] = l[r.lowerBound][m.range] + new
        for i in r where i < a || i > b {
            if l[i].contains("**Project name:**") { l[i] = l[i].replacingOccurrences(of: "`\(old)`", with: "`\(new)`") }
            if l[i].contains("**Dates:**"), !w[dates: p.id].isEmpty { l[i] = l[i].replacing(#/`[^`]*`/#, maxReplacements: 1) { _ in "`\(w[dates: p.id])`" } }
            if l[i].contains("**Description") { l[i] = l[i].replacing(#/\(~[\d,]+ \//#) { _ in "(~\(Int((Double(post.count) / 10).rounded()) * 10) /" } }
            if l[i].contains("Skills:**"), !skills.isEmpty, let c = l[i].range(of: "Skills:** ") { l[i] = l[i][..<c.upperBound] + skills.map { "`\($0)`" }.joined(separator: ", ") }
        }
        l.replaceSubrange(a + 1..<b, with: post.components(separatedBy: "\n"))
        return l.joined(separator: "\n")
    }

    private static func github(_ w: WriteUp, _ t: String) -> String? {
        var l = t.components(separatedBy: "\n")
        guard !w.line.isEmpty, let r = lines(w.name, l, .github), let m = l[r.lowerBound].firstMatch(of: #/^[-*] \*\*.+?\*\*[\s:–—-]*/#) else { return nil }
        let head = String(l[r.lowerBound][m.range])
        l.replaceSubrange(r, with: [(head.last?.isWhitespace == true ? head : head + " ") + w.line])
        return l.joined(separator: "\n")
    }

    // MARK: Dates

    /// "Oct – Nov 2026" up to the month of another day, when that is later. One that still goes on stays.
    static func longer(_ s: String, to day: Day) -> String {
        guard let m = s.firstMatch(of: #/^(?:([A-Z][a-z]{2,8})(?: (\d{4}))?(\s*(?:--|–|-|to)\s*))?([A-Z][a-z]{2,8}) (\d{4})$/#), let b = month(m.4), let y = Int(m.5) else { return s }
        let p = day.text.split(separator: "-").map { Int($0)! }
        guard p[0] * 12 + p[1] > y * 12 + b else { return s }
        let end = (m.4.count > 3 ? names[p[1] - 1] : String(names[p[1] - 1].prefix(3))) + " \(p[0])"
        guard let a = m.1 else { return "\(m.4)\(p[0] == y ? "" : " \(y)") – \(end)" }
        return "\(a)\(m.2.map { " \($0)" } ?? (p[0] == y ? "" : " \(y)"))\(m.3 ?? " – ")\(end)"
    }
    private static let names = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    private static func month(_ s: Substring) -> Int? { names.firstIndex { $0.hasPrefix(s.prefix(3)) }.map { $0 + 1 } }
}
