import Foundation

/// A project on the profile that has changed a lot since its words were written.
struct Outdated: Identifiable, Equatable {
    var repo: Places.Repo, name: String             // as it is written on the profile
    var since: Date, commits: Int, added: [String]  // the titles of those that add something, the newest first
    var id: String { repo.path }
    var about: String { "\(count(commits, "commit")) since \(Day(since).short())" }

    /// At least 20 commits of yours, and a sixth of what there was before. Five of them add something.
    static func isALot(_ commits: Int, adding: Int, before: Int) -> Bool { adding >= 5 && commits >= max(20, before / 6) }
    static let week = 7 * 86400.0

    /// `right` says when the words of a project were fine, by its name.
    static func all(_ p: ProfilePaths, places: [Place], right: [String: Date] = [:], now: Date = Date()) -> [Outdated] {
        var seen = Set<String>()
        let names = places.flatMap(\.projects).map(\.title).filter { seen.insert(bare($0)).inserted }, written = written(places), repos = Places.repos(p)
        let lock = NSLock(); var out: [(Int, Outdated)] = []
        DispatchQueue.concurrentPerform(iterations: names.count) { i in
            let n = names[i], key = bare(n)
            guard let at = [written[key], right[key]].compactMap({ $0 }).max(), now.timeIntervalSince(at) >= week, let r = Places.folder(n, places: places, repos: repos) else { return }
            let l = Git.mine(r), new = l.filter { $0.at > at.timeIntervalSince1970 }, added = new.map(\.title).filter(adds)
            guard isALot(new.count, adding: added.count, before: l.count - new.count), let first = l.map(\.at).min(), let last = l.map(\.at).max() else { return }
            let x = Outdated(repo: .init(path: r, name: n, commits: l.count, first: Day(Date(timeIntervalSince1970: first)), last: Day(Date(timeIntervalSince1970: last)), about: ""), name: n, since: at, commits: new.count, added: added)
            lock.lock(); out.append((i, x)); lock.unlock()
        }
        return out.sorted { $0.0 < $1.0 }.map(\.1)
    }

    /// Whether the title of a commit says that the project can do something new. Tests and documents aren't that.
    static func adds(_ title: String) -> Bool {
        let t = title.lowercased()
        guard let m = t.firstMatch(of: #/^(?:feat(?:\([^)]*\))?!?:|(?:\w+(?:\([^)]*\))?!?:\s*)?(?:add|adds|added|build|builds|built|implement|implements|implemented|introduce|introduces|introduced|create|creates|created|support|supports|supported|allow|allows|allowed|let|lets|launch|launched|new)\b)/#) else { return false }
        return !t[m.range.upperBound...].split(separator: " ").prefix(5).contains { $0.wholeMatch(of: #/(?:unit|e2e|regression)?-?(?:tests?|readme|docs?|documentation|comments?|license|screenshots?|specs?|plans?|changelog|notes?|gitignore|lint|linting)[.,:]?/#) != nil }
    }

    // MARK: When the words were written

    /// By the name of the project. The history of a repository knows it for each entry. The date of a file is only used when no repository has the project.
    static func written(_ places: [Place]) -> [String: Date] {
        var known: [String: Date] = [:], guess: [String: Date] = [:]
        func later(_ d: inout [String: Date], _ k: String, _ v: Date) { d[k] = max(d[k] ?? .distantPast, v) }
        for p in places {
            let now = Dictionary(p.projects.compactMap { s in Entry.words(s.title, p.text, p.kind).map { (bare(s.title), (s.title, $0)) } }, uniquingKeysWith: { a, _ in a })
            let dir = URL(fileURLWithPath: p.path).resolvingSymlinksInPath().path, root = Git.root(dir)
            let past = root.map { r in Git.run(r, ["log", "-n", "80", "--format=%H %at", "--", String(dir.dropFirst(r.count + 1))]).out.split(separator: "\n").compactMap { l -> (String, Double)? in let c = l.split(separator: " "); return c.count == 2 ? Double(c[1]).map { (String(c[0]), $0) } : nil } } ?? []
            guard let root, !past.isEmpty else { if let c = p.changed { for k in now.keys { later(&guess, k, c) } }; continue }
            var open = now, since: [String: Date] = [:]
            for (rev, at) in past where !open.isEmpty {
                let t = Git.run(root, ["show", "\(rev):\(dir.dropFirst(root.count + 1))"]).out
                for (k, v) in open { if Entry.words(v.0, t, p.kind) == v.1 { since[k] = Date(timeIntervalSince1970: at) } else { open[k] = nil } }
            }
            // Not committed yet, so it was changed when the file was.
            for k in now.keys { later(&known, k, since[k] ?? p.changed ?? Date()) }
        }
        return guess.merging(known) { $1 }
    }
}

extension Git {
    /// Your commits, the newest first. One that is on two branches counts once.
    static func mine(_ repo: String) -> [(at: Double, title: String)] {
        let me = (line(repo, ["config", "user.name"]), line(repo, ["config", "user.email"])); var seen = Set<String>()
        return run(repo, ["log", "--branches", "HEAD", "--no-merges", "--format=%at%x09%an%x09%ae%x09%s"]).out.split(separator: "\n").compactMap { l in
            let c = l.split(separator: "\t", maxSplits: 3, omittingEmptySubsequences: false).map(String.init)
            guard c.count == 4, let at = Double(c[0]), isMine(name: c[1], email: c[2], me: me), seen.insert(c[0] + c[3]).inserted else { return nil }
            return (at, c[3])
        }.sorted { $0.at > $1.at }
    }
}

extension Places {
    /// The repositories in the project folders, and their pages on the web.
    static func repos(_ p: ProfilePaths) -> [String: String] {
        let l = Array(Set(p.projects.flatMap { Git.below(full($0)) })), lock = NSLock(); var out: [String: String] = [:]
        DispatchQueue.concurrentPerform(iterations: l.count) { i in let u = Git.link(l[i])?.lowercased() ?? ""; lock.lock(); out[l[i]] = u; lock.unlock() }
        return out
    }
    /// The folder of a project, by its name or by the link next to it. When there are several, the one that was worked on last.
    static func folder(_ name: String, places: [Place], repos: [String: String]) -> String? {
        let said = places.compactMap { Entry.text(name, $0) }.joined(separator: "\n").lowercased()
        let links = Set(said.matches(of: #/https?:\/\/[\w.-]+\/[\w.-]+\/[\w.-]+/#).map { String($0.0) })
        let l = repos.filter { same(($0.key as NSString).lastPathComponent, name) || links.contains($0.value) }.keys.sorted()
        return l.count < 2 ? l.first : l.max { (Double(Git.line($0, ["log", "-1", "--format=%at"])) ?? 0) < (Double(Git.line($1, ["log", "-1", "--format=%at"])) ?? 0) }
    }
}
