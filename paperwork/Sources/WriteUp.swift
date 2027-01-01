import Foundation

/// The words for one project, for every place. Nothing is written anywhere until it is approved.
struct WriteUp: Codable, Identifiable, Equatable {
    var id = UUID()
    var repo = "", name = "", dates = "", link = "", showsLink = false
    var kicker = "", about = "", points: [String] = [], stack: [String] = [], icon = "package"
    var resumeKicker = "", resumePoints: [String] = []
    var post = "", skills: [String] = []
    var line = ""
    var places: Set<String> = []            // where it goes
    var instead: [String: String] = [:]     // on a resume, the project it replaces
    var unproven: [String] = []             // numbers that aren't in what it was written from
    var applied: Date?, toPaste = false     // LinkedIn takes no text from programs
    var update: Update?                     // it is on the profile already, and gets new words there

    /// `news` is what came since then, in a few words. `words` are those that differ from place to place.
    struct Update: Codable, Equatable { var since: Day, at: Date, commits: Int, news: [String] = [], words: [String: Words] = [:] }
    struct Words: Codable, Equatable { var kicker = "", points: [String] = [], dates = "" }
    subscript(kicker id: String) -> String { get { update == nil ? resumeKicker : update!.words[id]?.kicker ?? "" } set { if update == nil { resumeKicker = newValue } else { update!.words[id, default: .init()].kicker = newValue } } }
    subscript(points id: String) -> [String] { get { update == nil ? resumePoints : update!.words[id]?.points ?? [] } set { if update == nil { resumePoints = newValue } else { update!.words[id, default: .init()].points = newValue } } }
    subscript(dates id: String) -> String { get { update == nil ? dates : update!.words[id]?.dates ?? "" } set { if update == nil { dates = newValue } else { update!.words[id, default: .init()].dates = newValue } } }
    /// The places it can go to. An update only changes what is there.
    func canGo(_ p: Place) -> Bool { update == nil || p.shows(name) != nil }

    /// What can't be right in one place.
    func problem(_ kind: PlaceKind, at id: String = "") -> String? {
        switch kind {
        case .portfolio: return about.isEmpty || points.allSatisfy(\.isEmpty) ? "Add a description and a point" : nil
        case .resume: return self[points: id].allSatisfy(\.isEmpty) ? "Add a point" : nil
        case .linkedin: return post.isEmpty ? "Add the text" : post.count > 2000 ? "\(post.count - 2000) characters too long for LinkedIn" : nil
        case .github: return line.isEmpty ? "Add the line" : nil
        }
    }
}

/// Puts a write-up into the files, in the form the other entries have. Nil when the file isn't what it should be.
enum Insert {
    static func new(_ w: WriteUp, _ p: Place) -> String? {
        if w.update != nil { return Entry.revised(w, p) }
        switch p.kind {
        case .portfolio: return portfolio(p.text, w)
        case .resume: return resume(p.text, w, instead: w.instead[p.id])
        case .linkedin: return linkedin(p.text, w)
        case .github: return github(p.text, w)
        }
    }

    static func quoted(_ s: String) -> String {
        let e = JSONEncoder(); e.outputFormatting = .withoutEscapingSlashes
        return String(decoding: (try? e.encode(s)) ?? Data("\"\"".utf8), as: UTF8.self)
    }
    static func portfolio(_ t: String, _ w: WriteUp) -> String? {
        guard let a = t.firstRange(of: #/"items"\s*:\s*\[/#) else { return nil }
        var depth = 1, i = a.upperBound, text = false, escaped = false, end: String.Index?
        while i < t.endIndex {
            let c = t[i]
            if text { if escaped { escaped = false } else if c == "\\" { escaped = true } else if c == "\"" { text = false } }
            else if c == "\"" { text = true } else if c == "[" || c == "{" { depth += 1 } else if c == "]" || c == "}" { depth -= 1; if depth == 0 { end = i; break } }
            i = t.index(after: i)
        }
        guard let end else { return nil }
        var l = ["\"icon\": \(quoted(w.icon))", "\"title\": \(quoted(w.name))", "\"kicker\": \(quoted(w.kicker))", "\"featured\": false", "\"description\": \(quoted(w.about))",
                 "\"points\": [\n" + w.points.filter { !$0.isEmpty }.map { "        " + quoted($0) }.joined(separator: ",\n") + "\n      ]", "\"stack\": [\(w.stack.map(quoted).joined(separator: ", "))]"]
        if w.showsLink, !w.link.isEmpty { l.append("\"repository\": \(quoted(w.link))") }
        let before = t[..<end].trimmingCharacters(in: .whitespacesAndNewlines), empty = before.hasSuffix("[")
        let out = before + (empty ? "\n" : ",\n") + "    {\n" + l.map { "      " + $0 }.joined(separator: ",\n") + "\n    }\n  " + t[end...]
        return (try? JSONSerialization.jsonObject(with: Data(out.utf8))) == nil ? nil : (t.first?.isWhitespace == true ? "\n" + out : out)
    }

    static func tex(_ s: String) -> String {
        s.map { c -> String in
            switch c {
            case "\\": return "\\textbackslash{}"; case "&", "%", "$", "#", "_", "{", "}": return "\\\(c)"
            case "~": return "$\\sim$"; case "^": return "\\^{}"; case "–": return "--"; case "—": return "---"; case "’": return "'"; case "“": return "``"; case "”": return "''"; case "→": return "$\\rightarrow$"
            default: return String(c)
            }
        }.joined()
    }
    static func resume(_ t: String, _ w: WriteUp, instead: String? = nil) -> String? {
        var l = t.components(separatedBy: "\n")
        guard let s = l.firstIndex(where: { $0.contains("\\section{Projects") }), let end = l[s...].firstIndex(where: { $0.contains("\\resumeSubHeadingListEnd") }) else { return nil }
        let link = w.showsLink && !w.link.isEmpty ? " $|$ \\href{\(w.link)}{\(tex(w.link.replacingOccurrences(of: "https://", with: "")))}" : ""
        let block = ["  \\resumeProjectHeading", "    {\\textbf{\(tex(w.name)) -- \(tex(w.resumeKicker.isEmpty ? w.kicker : w.resumeKicker))}\(link)}{\(tex(w.dates))}", "    \\resumeItemListStart"]
            + w.resumePoints.filter { !$0.isEmpty }.map { "      \\resumeItem{\(tex($0))}" } + ["    \\resumeItemListEnd", ""]
        guard let instead else { l.insert(contentsOf: block, at: end); return l.joined(separator: "\n") }
        // The one it replaces stays in the file, but isn't printed.
        guard let name = l[s..<end].firstIndex(where: { $0.contains("{\\textbf{") && !$0.trimmingCharacters(in: .whitespaces).hasPrefix("%") && same(Places.projects("\\section{Projects}\n\\resumeProjectHeading\n" + $0, .resume).first?.title ?? "", instead) }),
              let from = l[s..<name].lastIndex(where: { $0.contains("\\resumeProjectHeading") }), let to = l[name..<end].firstIndex(where: { $0.contains("\\resumeItemListEnd") }) else { return nil }
        for i in from...to { l[i] = "%" + l[i] }
        l.insert("  % \(instead) hidden for now; uncomment to restore", at: from)
        l.insert(contentsOf: block, at: from)
        return l.joined(separator: "\n")
    }

    static func linkedin(_ t: String, _ w: WriteUp) -> String? {
        guard t.contains("## ") else { return nil }
        let n = (t.matches(of: #/(?m)^## (\d+)\./#).compactMap { Int($0.1) }.max() ?? 0) + 1, title = w.kicker.isEmpty ? w.name : "\(w.name): \(w.kicker)"
        var s = "## \(n). \(title)\n\n- **Project name:** `\(title)`\n- **Dates:** `\(w.dates)`\n"
        if w.showsLink, !w.link.isEmpty { s += "- **Project URL:** `\(w.link)`\n" }
        s += "- **Description (~\(Int((Double(w.post.count) / 10).rounded()) * 10) / 2,000 characters):**\n\n```text\n\(w.post.replacingOccurrences(of: "```", with: ""))\n```\n"
        if !w.skills.isEmpty { s += "\n- **LinkedIn Skills:** \(w.skills.map { "`\($0)`" }.joined(separator: ", "))\n" }
        // Before what is hidden at the end.
        if let h = t.range(of: "<!--", options: .backwards), t[h.lowerBound...].trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("-->") { return t[..<h.lowerBound].trimmingCharacters(in: .newlines) + "\n\n---\n\n" + s + "\n" + t[h.lowerBound...] }
        return t.trimmingCharacters(in: .newlines) + "\n\n---\n\n" + s
    }

    static func github(_ t: String, _ w: WriteUp) -> String? {
        var l = t.components(separatedBy: "\n"), inside = false, last: Int?
        for (i, x) in l.enumerated() { if x.hasPrefix("#") { inside = x.lowercased().contains("project") }; if inside, x.hasPrefix("- ") || x.hasPrefix("* ") { last = i } }
        guard let last else { return nil }
        l.insert("- **\(w.showsLink && !w.link.isEmpty ? "[\(w.name)](\(w.link))" : w.name):** \(w.line)", at: last + 1)
        return l.joined(separator: "\n")
    }

    struct Change: Equatable, Identifiable { var id: Int, text: String, added: Bool }
    /// The lines that differ.
    static func changes(_ old: String, _ new: String) -> [Change] {
        let a = old.components(separatedBy: "\n"), b = new.components(separatedBy: "\n")
        var x = a.startIndex, out: [Change] = []
        while x < a.count, x < b.count, a[x] == b[x] { x += 1 }
        var y = 0
        while y < a.count - x, y < b.count - x, a[a.count - 1 - y] == b[b.count - 1 - y] { y += 1 }
        // An entry that goes looks like the start of the next one. Move up to where it really begins.
        if b.count - y == x, a.count - y > x {
            let n = a.count - y - x; while x > 0, a[x - 1] == a[x + n - 1] { x -= 1; y += 1 }
            while y > 0, a[x].trimmingCharacters(in: .whitespaces).hasPrefix("}"), a[x] == a[x + n] { x += 1; y -= 1 }
        }
        let p = Array(a[x..<(a.count - y)]), q = Array(b[x..<(b.count - y)]), d = q.difference(from: p)
        var gone: [Int: String] = [:], came: [Int: String] = [:]
        for c in d { switch c { case .remove(let i, let e, _): gone[i] = e; case .insert(let i, let e, _): came[i] = e } }
        for i in p.indices { if let t = gone[i], !t.isEmpty { out.append(.init(id: out.count, text: t, added: false)) } }
        for i in q.indices { if let t = came[i], !t.isEmpty { out.append(.init(id: out.count, text: t, added: true)) } }
        return out
    }
}
