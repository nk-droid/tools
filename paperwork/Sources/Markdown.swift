import Foundation

/// A text in Markdown, cut into the parts that are shown below each other. It knows what profiles use, and the HTML that READMEs on GitHub have for links, pictures and centering.
enum Markdown {
    struct Picture: Hashable { var name = "", source = "", link: String? }
    /// An item has its depth and its sign: a dot or a number.
    enum Kind: Hashable { case heading(Int, String), text(String), item(Int, String, String), quote(String), code(String), table([[String]]), pictures([Picture]), line }
    struct Block: Hashable { var kind: Kind, centered = false }

    static func blocks(_ t: String) -> [Block] {
        enum Open { case text, quote, item(Int, String) }
        var out: [Block] = [], open = Open.text, words = "", breaks = false, rows: [[String]] = [], tags: [(name: String, centered: Bool)] = [], code: [String]?, fence = "", cut = 0
        func add(_ k: Kind) { out.append(.init(kind: k, centered: tags.contains(where: \.centered))) }
        func end() {
            if !rows.isEmpty { add(.table(rows)); rows = [] }
            defer { words = ""; breaks = false; open = .text }
            guard !words.isEmpty else { return }
            let s = plain(words)
            if let h = tags.last(where: { $0.name.hasPrefix("h") }), let n = Int(h.name.dropFirst()) { if !s.isEmpty { add(.heading(n, named(s))) }; return }
            switch open {
            case .text: if let p = pictures(s) { add(.pictures(p)) } else if !s.isEmpty { add(.text(named(s))) }
            case .quote: add(.quote(named(s)))
            case .item(let d, let m): add(.item(d, m, named(s)))
            }
        }
        func more(_ line: String) {
            let s = line.trimmingCharacters(in: .whitespaces)
            words += (words.isEmpty ? "" : breaks ? "\n" : " ") + (s.hasSuffix("\\") ? String(s.dropLast()) : s); breaks = line.hasSuffix("  ") || s.hasSuffix("\\")
        }
        func read(_ line: String) {
            let s = line.trimmingCharacters(in: .whitespaces)
            if s.isEmpty { return end() }
            if s.hasPrefix("|") {
                if rows.isEmpty { end() }
                if s.contains("-"), s.allSatisfy({ "|-: ".contains($0) }) { return }
                let inner = s.dropFirst().dropLast(s.count > 1 && s.hasSuffix("|") && !s.hasSuffix("\\|") ? 1 : 0)
                rows.append(inner.replacingOccurrences(of: "\\|", with: "\u{1}").components(separatedBy: "|").map { named(plain($0.replacingOccurrences(of: "\u{1}", with: "|").trimmingCharacters(in: .whitespaces))) }); return
            }
            if !rows.isEmpty { end() }
            if let m = s.wholeMatch(of: #/(#{1,6})\s+(.*?)(?:\s+#+)?/#) { end(); return add(.heading(m.1.count, named(plain(String(m.2))))) }
            if case .text = open, !words.isEmpty, s.allSatisfy({ $0 == "=" }) || s.count > 1 && s.allSatisfy({ $0 == "-" }) { let w = words; words = ""; return add(.heading(s.hasPrefix("=") ? 1 : 2, named(plain(w)))) }
            if s.wholeMatch(of: #/(?:-\s*){3,}|(?:\*\s*){3,}|(?:_\s*){3,}/#) != nil { end(); return add(.line) }
            if s.hasPrefix(">") { if case .quote = open {} else { end(); open = .quote }; return more(String(s.dropFirst())) }
            if let m = line.wholeMatch(of: #/(\s*)([-*+]|\d{1,3}[.)])\s+(.*)/#) {
                var deepest = 0; if case .item(let d, _) = open { deepest = d + 1 } else if words.isEmpty, case .item(let d, _, _)? = out.last?.kind { deepest = d + 1 }
                end(); open = .item(min(m.1.replacingOccurrences(of: "\t", with: "    ").count / 2, deepest), "-*+".contains(m.2) ? "•" : String(m.2))
                return more(String(m.3).replacing(#/^\[( |x|X)\] /#) { $0.1 == " " ? "☐ " : "☑ " })
            }
            more(line)
        }
        // What is in a comment isn't shown anywhere.
        for line in t.replacing(#/<!--[\s\S]*?-->/#, with: "").components(separatedBy: "\n") {
            let s = line.trimmingCharacters(in: .whitespaces)
            if code != nil {
                if s.hasPrefix(fence), s.allSatisfy({ $0 == fence.first }) { add(.code(code!.joined(separator: "\n"))); code = nil } else { code!.append(String(line.dropFirst(min(cut, line.prefix { $0 == " " }.count)))) }
                continue
            }
            if let m = s.prefixMatch(of: #/`{3,}|~{3,}/#) { end(); code = []; fence = String(m.0); cut = line.prefix { $0 == " " }.count; continue }
            // A line can open and close several of these.
            var rest = line[...], any = false
            while let m = rest.firstMatch(of: #/<(/?)(div|p|center|h[1-6])\b([^>]*)>/#.ignoresCase()) {
                any = true
                let before = String(rest[..<m.range.lowerBound]), name = m.2.lowercased(); if !before.trimmingCharacters(in: .whitespaces).isEmpty { read(before) }
                end()
                if m.1.isEmpty { tags.append((name, name == "center" || m.3.lowercased().contains(#/align\s*=\s*["']?center/#))) } else if let i = tags.lastIndex(where: { $0.name == name }) { tags.removeSubrange(i...) }
                rest = rest[m.range.upperBound...]
            }
            if !any { read(line) } else if !rest.trimmingCharacters(in: .whitespaces).isEmpty { read(String(rest)) }
        }
        if let code { add(.code(code.joined(separator: "\n"))) }
        end()
        return out
    }

    /// HTML inside a line, written as Markdown. What is in `code` stays as it is.
    private static func plain(_ s: String) -> String {
        func attribute(_ n: String, _ s: Substring) -> String { (try? Regex("\\b\(n)\\s*=\\s*[\"']([^\"']*)[\"']", as: (Substring, Substring).self).ignoresCase()).flatMap { s.firstMatch(of: $0) }.map { String($0.1) } ?? "" }
        var out = "", rest = s[...]
        func html(_ s: Substring) -> String {
            String(s).replacing(#/<br\s*/?>\s*/#.ignoresCase(), with: "\n")
                .replacing(#/<img\b([^>]*)>/#.ignoresCase()) { "![\(attribute("alt", $0.1))](\(attribute("src", $0.1)))" }
                .replacing(#/<a\b([^>]*)>([\s\S]*?)</a>/#.ignoresCase()) { attribute("href", $0.1).isEmpty ? String($0.2) : "[\($0.2.trimmingCharacters(in: .whitespaces))](\(attribute("href", $0.1)))" }
                .replacing(#/</?(?:b|strong)>/#.ignoresCase(), with: "**").replacing(#/</?(?:i|em)>/#.ignoresCase(), with: "*").replacing(#/</?(?:code|kbd)>/#.ignoresCase(), with: "`")
                .replacing(#/</?[a-zA-Z][a-zA-Z0-9-]*(?:\s[^>]*)?/?>/#, with: "")
        }
        while let m = rest.firstMatch(of: #/(`+)[^`]+\1/#) { out += html(rest[..<m.range.lowerBound]) + m.0; rest = rest[m.range.upperBound...] }
        return (out + html(rest)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
    /// Nil when there is anything else than pictures.
    private static func pictures(_ s: String) -> [Picture]? {
        var rest = s[...], out: [Picture] = []
        while let m = rest.prefixMatch(of: #/\s*(?:\[!\[([^\]]*)\]\(([^)\s]*)[^)]*\)\]\(([^)\s]*)[^)]*\)|!\[([^\]]*)\]\(([^)\s]*)[^)]*\))\s*/#) {
            out.append(.init(name: String(m.1 ?? m.4 ?? ""), source: String(m.2 ?? m.5 ?? ""), link: m.3.map(String.init))); rest = rest[m.range.upperBound...]
        }
        return rest.isEmpty && !out.isEmpty ? out : nil
    }
    /// A picture in the middle of a text is only its name.
    private static func named(_ s: String) -> String { s.replacing(#/!\[([^\]]*)\]\([^)]*\)/#) { String($0.1) } }

    /// Which of them aren't in the old text, by their place in the new one.
    static func new(_ l: [Block], than old: [Block]) -> Set<Int> { Set(l.difference(from: old).insertions.compactMap { if case .insert(let i, let e, _) = $0, e.kind != .line { return i }; return nil }) }

    /// The signs most READMEs have below the name. They are drawn here, so that nothing has to be loaded.
    struct Badge: Equatable { var label = "", text = "", color = "" }
    static func badge(_ source: String) -> Badge? {
        guard let m = source.firstMatch(of: #/^https?://img\.shields\.io/badge/([^?]+)/#) else { return nil }
        let p = String(m.1).replacingOccurrences(of: "--", with: "\u{1}").components(separatedBy: "-").map { ($0.replacingOccurrences(of: "__", with: "\u{2}").replacingOccurrences(of: "_", with: " ").replacingOccurrences(of: "\u{2}", with: "_").replacingOccurrences(of: "\u{1}", with: "-")).removingPercentEncoding ?? $0 }
        guard p.count == 2 || p.count == 3, let c = p.last else { return nil }
        let names = ["brightgreen": "44cc11", "green": "97ca00", "yellowgreen": "a4a61d", "yellow": "dfb317", "orange": "fe7d37", "red": "e05d44", "blue": "007ec6", "lightgrey": "9f9f9f", "lightgray": "9f9f9f", "grey": "555555", "gray": "555555", "black": "000000", "white": "ffffff", "success": "44cc11", "important": "fe7d37", "critical": "e05d44", "informational": "007ec6", "inactive": "9f9f9f"]
        let hex = names[c.lowercased()] ?? (c.count == 3 ? c.map { "\($0)\($0)" }.joined() : c)
        return .init(label: p.count == 3 ? p[0] : "", text: p[p.count - 2], color: hex.count == 6 && hex.allSatisfy(\.isHexDigit) ? hex.lowercased() : "9f9f9f")
    }
}
