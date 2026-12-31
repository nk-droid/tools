import Foundation

/// A meeting from the calendar.
struct Meeting: Codable, Equatable { var id: String, title: String, start: Date, end: Date, calendar = "" }

/// Work that isn't on an invoice yet.
struct Find: Identifiable, Equatable {
    enum Kind { case work, meeting }
    struct Part: Equatable { var key: String, day: Day, hours: Double, notes: [String] }
    var id: String, kind: Kind, name: String, parts: [Part]
    var place = ""                          // the project folder

    var exact: Double { parts.map(\.hours).reduce(0, +) }
    /// Work is a guess, so it is given in half hours.
    var hours: Double { kind == .meeting ? (exact * 4).rounded() / 4 : max(0.5, (exact * 2).rounded() / 2) }
    var title: String { kind == .meeting && parts.count > 1 ? "\(name) (x\(parts.count))" : name }
    var commits: Int { kind == .work ? parts.map(\.notes.count).reduce(0, +) : 0 }
    var about: String {
        if kind == .meeting { return parts.count == 1 ? parts[0].day.short() : "\(parts.count) meetings, \(parts.first!.day.short()) to \(parts.last!.day.short())" }
        let d = parts.count == 1 ? parts[0].day.short() : count(parts.count, "day") + ", last \(parts.last!.day.short())"
        return commits == 0 ? d : d + ", " + count(commits, "commit")
    }
}

enum Finds {
    /// The name on the invoice for a project that hasn't been on one yet.
    static func defaultName(_ project: String) -> String { "Worked on " + (project as NSString).lastPathComponent }

    static func all(_ v: Invoice, others: [Invoice], log: WorkLog, meetings: [Meeting], roots: [String], names: [String: String], hidden: Set<String> = []) -> [Find] {
        var counted: [String: Double] = [:]
        for r in (others.filter { $0.id != v.id } + [v]).flatMap(\.rows) { counted.merge(r.from, uniquingKeysWith: +) }
        var parts: [String: [Find.Part]] = [:]
        for (text, projects) in log.days {
            guard let d = Day(text), d >= v.start, d <= v.until else { continue }
            for (p, w) in projects where roots.contains(where: { p == $0 || p.hasPrefix($0 + "/") }) && !hidden.contains(p) {
                let key = "work|\(p)|\(text)", left = w.minutes / 60 - (counted[key] ?? 0)
                if left >= 0.1 { parts[p, default: []].append(.init(key: key, day: d, hours: left, notes: counted[key] == nil ? w.commits : [])) }
            }
        }
        let work = parts.map { p, l in Find(id: p, kind: .work, name: names[p] ?? defaultName(p), parts: l.sorted { $0.day < $1.day }, place: p) }
            .filter { $0.exact >= 0.25 || $0.commits > 0 }.sorted { ($0.exact, $1.id) > ($1.exact, $0.id) }

        var groups: [String: [Meeting]] = [:]
        for m in meetings { groups[m.title.lowercased().split(separator: " ").joined(separator: " "), default: []].append(m) }
        let met = groups.compactMap { title, list -> Find? in
            let id = "meeting|" + title
            guard !hidden.contains(id) else { return nil }
            let l = list.sorted { $0.start < $1.start }.compactMap { m -> Find.Part? in
                let d = Day(m.start), key = "meeting|\(m.id)|\(d)"
                return d >= v.start && d <= v.until && counted[key] == nil ? .init(key: key, day: d, hours: m.end.timeIntervalSince(m.start) / 3600, notes: []) : nil
            }
            return l.isEmpty ? nil : Find(id: id, kind: .meeting, name: names[id] ?? list[0].title, parts: l)
        }.sorted { ($0.exact, $1.id) > ($1.exact, $0.id) }
        return work + met
    }

    /// Puts a find on the invoice: in the row that has the same work already, or in a new one.
    static func add(_ f: Find, to v: inout Invoice, rate: Int) -> UUID {
        let from = Dictionary(f.parts.map { ($0.key, $0.hours) }, uniquingKeysWith: +)
        if let i = v.rows.firstIndex(where: { $0.from.keys.contains { source($0, isOf: f) } }) {
            v.rows[i].hours = (v.rows[i].hours ?? 0) + f.hours
            v.rows[i].from.merge(from, uniquingKeysWith: +)
            return v.rows[i].id
        }
        let r = Row(name: f.title, hours: f.hours, rate: rate, guess: f.kind == .work, from: from)
        if let i = v.rows.firstIndex(where: \.isBlank) { v.rows[i] = r } else { v.rows.append(r) }
        return r.id
    }
    private static func source(_ key: String, isOf f: Find) -> Bool { f.kind == .work && key.hasPrefix("work|\(f.place)|") }

    /// The project a row is about, when it is about one only.
    static func project(of r: Row) -> String? {
        let p = Set(r.from.keys.filter { $0.hasPrefix("work|") }.map { $0.split(separator: "|")[1] })
        return p.count == 1 && r.from.keys.allSatisfy { $0.hasPrefix("work|") } ? String(p.first!) : nil
    }

    /// Names from earlier invoices, the newest first, without how many times it was.
    static func usedNames(_ all: [Invoice], without v: Invoice?) -> [String] {
        func bare(_ s: String) -> String { s.replacing(#/\s*\(x\d+\)\s*$/#, with: "").trimmingCharacters(in: .whitespaces) }
        var seen = Set((v?.rows ?? []).map { bare($0.name).lowercased() })
        return all.filter { $0.id != v?.id }.sorted { $0.number > $1.number }.flatMap(\.rows).map { bare($0.name) }.filter { !$0.isEmpty && seen.insert($0.lowercased()).inserted }
    }
}
