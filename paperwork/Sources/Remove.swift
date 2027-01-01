import Foundation

/// Takes a project out of the files, shown or hidden, and leaves the rest as it is.
enum Remove {
    /// The file without it. Nil when it isn't there, or the file isn't what it should be.
    static func new(_ name: String, _ p: Place) -> String? {
        var t = p.text, found = false
        while let x = once(name, t, p.kind) { t = x; found = true }        // it can be there twice, once hidden
        return found && Places.projects(t, p.kind) == p.projects.filter { !same($0.title, name) } ? t : nil
    }
    /// A list without any project looks broken, and a resume can't be built from it.
    static func isOnly(_ name: String, _ p: Place) -> Bool { p.shows(name) == true && !p.projects.contains { !$0.hidden && !same($0.title, name) } }

    private static func once(_ name: String, _ t: String, _ kind: PlaceKind) -> String? {
        switch kind {
        case .portfolio: return portfolio(t, name)
        case .resume: return resume(t, name)
        case .linkedin: return linkedin(t, name)
        case .github: return github(t, name)
        }
    }
    private static func isBlank(_ s: String) -> Bool { s.allSatisfy(\.isWhitespace) }

    /// Where each project of a portfolio begins and ends. Nil when the list isn't what it should be.
    static func items(_ t: String) -> [Range<String.Index>]? {
        guard let a = t.firstRange(of: #/"items"\s*:\s*\[/#) else { return nil }
        var depth = 1, i = a.upperBound, text = false, escaped = false, start = i, l: [Range<String.Index>] = []
        while i < t.endIndex, depth > 0 {
            let c = t[i], next = t.index(after: i)
            if text { if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { text = false } }
            else if c == "\"" { text = true }
            else if c == "[" || c == "{" { if depth == 1 { start = i }; depth += 1 }
            else if c == "]" || c == "}" { depth -= 1; if depth == 1 { l.append(start..<next) } }
            i = next
        }
        return depth == 0 ? l : nil
    }
    private static func portfolio(_ t: String, _ name: String) -> String? {
        guard let l = items(t), let n = l.firstIndex(where: { r in ((try? JSONSerialization.jsonObject(with: Data(t[r].utf8))) as? [String: Any])?["title"].map { same($0 as? String ?? "", name) } == true }) else { return nil }
        // With the comma after it, or the one before it when it is the last.
        let gone = n + 1 < l.count ? l[n].lowerBound..<l[n + 1].lowerBound : (n > 0 ? l[n - 1].upperBound : l[n].lowerBound)..<l[n].upperBound
        let out = String(t[..<gone.lowerBound] + t[gone.upperBound...])
        return (try? JSONSerialization.jsonObject(with: Data(out.utf8))) == nil ? nil : out
    }

    private static func resume(_ t: String, _ name: String) -> String? {
        var l = t.components(separatedBy: "\n")
        guard let s = l.firstIndex(where: { $0.contains("\\section{Projects") }), let end = l[s...].firstIndex(where: { $0.contains("\\resumeSubHeadingListEnd") }) else { return nil }
        let heads = l[s..<end].indices.filter { l[$0].contains("\\resumeProjectHeading") }
        for (n, h) in heads.enumerated() {
            let limit = n + 1 < heads.count ? heads[n + 1] : end
            guard Places.projects((["\\section{Projects}"] + l[h..<limit]).joined(separator: "\n"), .resume).first.map({ same($0.title, name) }) == true else { continue }
            var from = h, to = (l[h..<limit].lastIndex { $0.contains("\\resumeItemListEnd") } ?? limit - 1) + 1
            while to < limit, isBlank(l[to]) { to += 1 }
            if from > s, l[from - 1].contains("hidden for now"), l[from - 1].trimmingCharacters(in: .whitespaces).hasPrefix("%") { from -= 1 }
            l.removeSubrange(from..<to)
            return l.joined(separator: "\n")
        }
        return nil
    }

    private static func linkedin(_ t: String, _ name: String) -> String? {
        var l = t.components(separatedBy: "\n"), fence = false, open: Int?, start: Int?, comment: Int?
        // Text between ``` can hold anything.
        var marks: [Int] = [], closes: [Int] = []
        for (i, x) in l.enumerated() {
            if x.hasPrefix("```") { fence.toggle(); continue }
            if fence { continue }
            if x.contains("<!--") { open = i; marks.append(i) }
            if x.hasPrefix("## ") {
                marks.append(i)
                if start == nil, Places.projects(x, .linkedin).first.map({ same($0.title, name) }) == true { start = i; comment = open }
            }
            if x.trimmingCharacters(in: .whitespaces) == "---" { marks.append(i) }
            if x.contains("-->") { open = nil; marks.append(i); closes.append(i) }
        }
        guard let start else { return nil }
        let number = l[start].firstMatch(of: #/^## (\d+)\./#).flatMap { Int($0.1) }
        var from = start, to = marks.first { $0 > start } ?? l.count
        if let a = comment, let b = closes.first(where: { $0 >= start }), !marks.contains(where: { $0 > a && $0 < b && $0 != start && l[$0].hasPrefix("## ") }) {
            from = a; to = b + 1; while to < l.count, isBlank(l[to]) { to += 1 }      // nothing else is hidden there
            if to == l.count { while from > 0, isBlank(l[from - 1]) { from -= 1 }; l.replaceSubrange(from..<to, with: [""]) } else { l.removeSubrange(from..<to) }
        } else if to < l.count, l[to].hasPrefix("## ") {
            l.removeSubrange(from..<to)
        } else if to < l.count, l[to].trimmingCharacters(in: .whitespaces) == "---" {
            to += 1; while to < l.count, isBlank(l[to]) { to += 1 }
            l.removeSubrange(from..<to)
        } else {        // the last one, so the line before it goes too
            func back() { while from > 0, isBlank(l[from - 1]) { from -= 1 } }
            back(); if from > 0, l[from - 1].trimmingCharacters(in: .whitespaces) == "---" { from -= 1; back() }
            l.replaceSubrange(from..<to, with: [""])
        }
        // The ones after it move up.
        if let number {
            fence = false
            for (i, x) in l.enumerated() {
                if x.hasPrefix("```") { fence.toggle() }
                if !fence, let m = x.firstMatch(of: #/^## (\d+)\./#), let n = Int(m.1), n > number { l[i] = "## \(n - 1)." + x[m.range.upperBound...] }
            }
        }
        return l.joined(separator: "\n")
    }

    private static func github(_ t: String, _ name: String) -> String? {
        var l = t.components(separatedBy: "\n"), inside = false
        for (i, x) in l.enumerated() {
            if x.hasPrefix("#") { inside = x.lowercased().contains("project") }
            guard inside, let p = Places.projects("# Projects\n" + x, .github).first, same(p.title, name) else { continue }
            var to = i + 1; while to < l.count, l[to].first?.isWhitespace == true, !isBlank(l[to]) { to += 1 }
            l.removeSubrange(i..<to)
            return l.joined(separator: "\n")
        }
        return nil
    }

    // MARK: What stays

    /// Other files, or other lines in the same ones, that still name it after it was removed from these places. A case study on the site, for example.
    static func mentions(_ name: String, _ l: [Place], _ p: ProfilePaths) -> [String] {
        guard let word = try? NSRegularExpression(pattern: "(?<![\\w-])\(NSRegularExpression.escapedPattern(for: name))(?![\\w-])") else { return [] }
        let items = l.first { $0.kind == .portfolio }.flatMap { ((try? JSONSerialization.jsonObject(with: Data($0.text.utf8))) as? [String: Any])?["items"] as? [[String: Any]] } ?? []
        let page = items.first { same($0["title"] as? String ?? "", name) }?["caseStudy"] as? String ?? ""
        func has(_ t: String) -> Bool { word.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)) != nil || page.count > 3 && t.contains(page) }
        var out = l.filter { has(new(name, $0) ?? $0.text) }.map(\.path)
        for (kind, root) in [(PlaceKind.portfolio, p.portfolio), (.linkedin, p.linkedin)] where !root.isEmpty && l.contains(where: { $0.kind == kind }) {
            guard let e = FileManager.default.enumerator(at: URL(fileURLWithPath: full(root)), includingPropertiesForKeys: [.fileSizeKey], options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { continue }
            for case let u as URL in e {
                if ["node_modules", "dist", "build", "out", "coverage"].contains(u.lastPathComponent) { e.skipDescendants(); continue }
                guard ["js", "jsx", "ts", "tsx", "json", "md", "mdx", "xml", "txt", "html", "vue", "svelte", "astro", "yml", "yaml"].contains(u.pathExtension.lowercased()), u.lastPathComponent != "package-lock.json", !l.contains(where: { $0.path == u.path }), (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0 < 2_000_000 else { continue }
                if let t = try? String(contentsOf: u, encoding: .utf8), has(t) { out.append(u.path) }
            }
        }
        return out.sorted()
    }
}
