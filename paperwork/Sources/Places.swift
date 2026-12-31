import Foundation
import PDFKit

/// Where a profile is kept: a portfolio site, resumes in LaTeX, texts for LinkedIn and a GitHub profile. Empty when there is none.
struct ProfilePaths: Codable, Equatable {
    var portfolio = "", resumes = "", linkedin = "", github = ""
    var projects: [String] = []             // folders that have repositories in them
    var isEmpty: Bool { portfolio.isEmpty && resumes.isEmpty && linkedin.isEmpty && github.isEmpty }
}

enum PlaceKind: String, Codable { case portfolio, resume, linkedin, github }

struct Place: Identifiable, Equatable {
    struct Shown: Equatable { var title: String, hidden = false }
    var kind: PlaceKind, name: String, path: String      // path: the file with the projects
    var text = "", projects: [Shown] = [], periods: Set<String> = [], changed: Date?
    var id: String { kind == .resume ? "resume:" + (path as NSString).lastPathComponent : kind.rawValue }
    func shows(_ title: String) -> Bool? { projects.first { same($0.title, title) }.map { !$0.hidden } }
}

/// The same project, however it is written: Modular RAG, modular-rag.
func same(_ a: String, _ b: String) -> Bool { bare(a) == bare(b) }
func bare(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }

struct Mismatch: Identifiable, Equatable {
    enum Fix: Equatable { case addTo(place: String, project: String), writeUp(String), rebuild(String), none }
    var id: String, title: String, detail: String, fix = Fix.none
}

enum Places {
    static let portfolioFile = "/src/data/projects.json", linkedinFile = "/05-projects.md"

    static func read(_ p: ProfilePaths) -> [Place] {
        var l: [Place] = []
        func add(_ kind: PlaceKind, _ name: String, _ path: String, also: [String] = []) {
            guard let t = try? String(contentsOfFile: path, encoding: .utf8) else { return }
            var x = Place(kind: kind, name: name, path: path, text: t, projects: projects(t, kind))
            x.changed = (try? FileManager.default.attributesOfItem(atPath: path))?[.modificationDate] as? Date
            x.periods = periods(([t] + also.compactMap { try? String(contentsOfFile: $0, encoding: .utf8) }).joined(separator: "\n"))
            l.append(x)
        }
        if !p.portfolio.isEmpty { add(.portfolio, "Portfolio", full(p.portfolio) + portfolioFile, also: [full(p.portfolio) + "/src/data/experience.json"]) }
        if !p.linkedin.isEmpty { add(.linkedin, "LinkedIn", full(p.linkedin) + linkedinFile, also: [full(p.linkedin) + "/04-experience.md"]) }
        if !p.github.isEmpty { add(.github, "GitHub", full(p.github).hasSuffix(".md") ? full(p.github) : full(p.github) + "/README.md") }
        if !p.resumes.isEmpty {
            let f = ((try? FileManager.default.contentsOfDirectory(atPath: full(p.resumes))) ?? []).filter { $0.hasSuffix(".tex") }.sorted()
            let start = f.count > 1 ? f.dropFirst().reduce(f[0]) { $0.commonPrefix(with: $1) } : ""        // the name of the person
            for n in f { add(.resume, n.dropFirst(start.count).dropLast(4).replacingOccurrences(of: "_", with: " "), full(p.resumes) + "/" + n) }
        }
        return l
    }

    static func projects(_ t: String, _ kind: PlaceKind) -> [Place.Shown] {
        switch kind {
        case .portfolio:
            let d = (try? JSONSerialization.jsonObject(with: Data(t.utf8))) as? [String: Any]
            return (d?["items"] as? [[String: Any]] ?? []).compactMap { ($0["title"] as? String).map { .init(title: $0) } }
        case .resume:
            var out: [Place.Shown] = [], next = false, inside = false
            for l in t.components(separatedBy: "\n") {
                if l.contains("\\section{") { inside = l.contains("\\section{Projects") }
                if inside, l.contains("\\resumeProjectHeading") { next = true; continue }
                if next, let m = l.firstMatch(of: #/^(\s*%?)\s*\{\\textbf\{([^}]*)\}/#) { out.append(.init(title: bareTitle(String(m.2)), hidden: m.1.contains("%"))); next = false }
            }
            return out
        case .linkedin:
            var out: [Place.Shown] = [], hidden = false
            for l in t.components(separatedBy: "\n") {
                if l.contains("<!--") { hidden = true }
                if let m = l.firstMatch(of: #/^## (?:\d+\.\s*)?(.+)$/#) { out.append(.init(title: bareTitle(String(m.1)), hidden: hidden)) }
                if l.contains("-->") { hidden = false }
            }
            return out
        case .github:
            var out: [Place.Shown] = [], inside = false
            for l in t.components(separatedBy: "\n") {
                if l.hasPrefix("#") { inside = l.lowercased().contains("project") }
                if inside, let m = l.firstMatch(of: #/^[-*] \*\*\[?([^\]*]+)/#) { out.append(.init(title: bareTitle(String(m.1)))) }
            }
            return out
        }
    }
    /// "Fernway -- Trail Maps Offline" and "Crumb: Recipe Scaling" without what comes after the name.
    private static func bareTitle(_ s: String) -> String { (s.components(separatedBy: " -- ")[0].components(separatedBy: " – ")[0].components(separatedBy: ": ")[0]).trimmingCharacters(in: CharacterSet(charactersIn: " :")) }

    private static let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    /// From when to when, written the same way everywhere: 2024-10 to now.
    static func periods(_ t: String) -> Set<String> {
        func month(_ m: Substring, _ y: Substring) -> String? { months.firstIndex(of: String(m.lowercased().prefix(3))).map { "\(y)-\(String(format: "%02d", $0 + 1))" } }
        var out = Set<String>()
        for m in t.matches(of: #/([A-Z][a-z]{2,8})\.? (\d{4})\s*(?:--|–|-|to)\s*(?:([A-Z][a-z]{2,8})\.? (\d{4})|[Pp]resent)/#) {
            guard let a = month(m.1, m.2) else { continue }
            if let x = m.3, let y = m.4 { if let b = month(x, y) { out.insert("\(a) to \(b)") } } else { out.insert("\(a) to now") }
        }
        for m in t.matches(of: #/Start date:\*\* `([A-Z][a-z]+) (\d{4})`\s*\n- \*\*End date:\*\* `(?:([A-Z][a-z]+) (\d{4})|Present)`/#) {
            guard let a = month(m.1, m.2) else { continue }
            if let x = m.3, let y = m.4 { if let b = month(x, y) { out.insert("\(a) to \(b)") } } else { out.insert("\(a) to now") }
        }
        return out
    }

    // MARK: What doesn't agree

    static func mismatches(_ l: [Place], _ p: ProfilePaths) -> [Mismatch] {
        var out = pdfs(l, p)
        guard let main = l.first(where: { $0.kind == .portfolio }) else { return out }
        for x in l where x.kind != .portfolio {
            for s in x.projects where !s.hidden && main.shows(s.title) == nil {
                out.append(.init(id: "extra|\(x.id)|\(bare(s.title))", title: "\(s.title) isn't in your portfolio", detail: "It's on \(x.kind == .resume ? "your \(x.name) resume" : x.name)", fix: .writeUp(s.title)))
            }
            if x.kind != .resume { for s in main.projects where x.shows(s.title) == nil {
                out.append(.init(id: "missing|\(x.id)|\(bare(s.title))", title: "\(s.title) is missing on \(x.name)", detail: "It's in your portfolio", fix: .addTo(place: x.id, project: s.title)))
            } }
            let gone = roles(p).filter { !x.periods.contains($0.period) }
            for r in gone { out.append(.init(id: "dates|\(x.id)|\(r.name)|\(r.period)", title: "\(r.name) has other dates on \(x.kind == .resume ? "your \(x.name) resume" : x.name)", detail: "Your portfolio says \(r.text)")) }
        }
        // One project that is on several resumes is one thing to do.
        var seen = Set<String>()
        return out.filter { m in m.id.hasPrefix("extra|") ? seen.insert(m.title).inserted : true }
    }
    private static func roles(_ p: ProfilePaths) -> [(name: String, period: String, text: String)] {
        guard let d = FileManager.default.contents(atPath: full(p.portfolio) + "/src/data/experience.json"), let j = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any] else { return [] }
        return (j["roles"] as? [[String: Any]] ?? []).compactMap { r in
            guard let n = r["role"] as? String, let t = r["period"] as? String, let q = periods(t).first else { return nil }
            return (n, q, t)
        }
    }
    /// Resumes whose PDF is older than its source, and copies of them that are out of date.
    private static func pdfs(_ l: [Place], _ p: ProfilePaths) -> [Mismatch] {
        let fm = FileManager.default
        func at(_ f: String) -> Date { ((try? fm.attributesOfItem(atPath: f))?[.modificationDate] as? Date) ?? .distantPast }
        return l.filter { $0.kind == .resume }.compactMap { x in
            let pdf = String(x.path.dropLast(4)) + ".pdf"
            guard fm.fileExists(atPath: pdf) else { return .init(id: "pdf|\(x.id)", title: "The \(x.name) resume has no PDF", detail: "Its source is there", fix: .rebuild(x.id)) }
            // Files that were copied or checked out together differ by a few seconds.
            if at(x.path).timeIntervalSince(at(pdf)) > 60 { return .init(id: "pdf|\(x.id)|\(Int(at(x.path).timeIntervalSince1970))", title: "The PDF of your \(x.name) resume is old", detail: "The source was changed after it", fix: .rebuild(x.id)) }
            return nil
        }
    }
    /// Files elsewhere with the same content as this PDF. A link to it follows by itself.
    static func copies(of pdf: String, _ p: ProfilePaths) -> [String] {
        guard let d = FileManager.default.contents(atPath: pdf) else { return [] }
        return [p.portfolio.isEmpty ? "" : full(p.portfolio) + "/public", p.linkedin.isEmpty ? "" : full(p.linkedin) + "/media"].filter { !$0.isEmpty }.flatMap { dir in
            ((try? FileManager.default.contentsOfDirectory(atPath: dir)) ?? []).filter { $0.hasSuffix(".pdf") }.map { dir + "/" + $0 }.filter { (try? FileManager.default.destinationOfSymbolicLink(atPath: $0)) == nil && FileManager.default.contents(atPath: $0) == d }
        }.sorted()
    }

    // MARK: Projects that aren't there yet

    struct Repo: Identifiable, Equatable { var path: String, name: String, commits: Int, first: Day, last: Day, about: String; var id: String { path } }
    /// Repositories with real work in them that no place mentions.
    static func fresh(_ p: ProfilePaths, places: [Place], now: Date = Date()) -> [Repo] {
        let own = Set([p.portfolio, p.resumes, p.linkedin, p.github].filter { !$0.isEmpty }.map(full))
        let known = Set(places.flatMap(\.projects).map { bare($0.title) }), said = places.map(\.text).joined(separator: "\n").lowercased()
        let repos = Array(Set(p.projects.flatMap { Git.below(full($0)) })).filter { !own.contains($0) }.sorted()
        let lock = NSLock(); var out: [Repo] = []
        DispatchQueue.concurrentPerform(iterations: repos.count) { i in
            let r = repos[i], name = (r as NSString).lastPathComponent, link = Git.link(r)
            if known.contains(bare(name)) || (link.map { said.contains($0.lowercased()) } ?? false) { return }
            let me = (Git.line(r, ["config", "user.name"]), Git.line(r, ["config", "user.email"]))
            let mine = Git.run(r, ["log", "--all", "--no-merges", "--format=%at%x09%an%x09%ae"]).out.split(separator: "\n").compactMap { l -> Double? in
                let c = l.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
                return c.count == 3 && Git.isMine(name: c[1], email: c[2], me: me) ? Double(c[0]) : nil
            }
            guard mine.count >= 10, let a = mine.min(), let b = mine.max(), now.timeIntervalSince1970 - b < 120 * 86400 else { return }
            let x = Repo(path: r, name: name, commits: mine.count, first: Day(Date(timeIntervalSince1970: a)), last: Day(Date(timeIntervalSince1970: b)), about: about(r))
            lock.lock(); out.append(x); lock.unlock()
        }
        return out.sorted { ($0.last, $1.name) > ($1.last, $0.name) }
    }
    /// The first sentence of its README.
    static func about(_ repo: String) -> String {
        guard let t = readme(repo) else { return "" }
        let l = t.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.first { l in l.count > 30 && !"#<![|>`-*".contains(l.first!) } ?? ""
        let s = l.replacing(#/\[([^\]]+)\]\([^)]*\)/#) { String($0.1) }.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "")
        return s.firstRange(of: ". ").map { String(s[..<$0.lowerBound]) } ?? (s.hasSuffix(".") ? String(s.dropLast()) : s)
    }
    static func readme(_ repo: String) -> String? { ["README.md", "readme.md", "Readme.md", "README.rst", "docs/README.md"].lazy.compactMap { try? String(contentsOfFile: repo + "/" + $0, encoding: .utf8) }.first }
}

extension Git {
    /// Its page on the web, from the address it is pushed to.
    static func link(_ repo: String) -> String? {
        let u = line(repo, ["config", "--get", "remote.origin.url"])
        guard let m = u.firstMatch(of: #/^(?:https?:\/\/(?:[^@\/]+@)?|git@|ssh:\/\/git@)([^:\/]+)[:\/](.+?)(?:\.git)?\/?$/#) else { return nil }
        return "https://\(m.1.hasPrefix("github") ? "github.com" : String(m.1))/\(m.2)"       // github-personal is a name for github.com
    }
}
