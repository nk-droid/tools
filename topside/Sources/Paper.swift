import Foundation

/// Something Paperwork is waiting for, like an invoice that is due. Paperwork writes these to a file of its own.
struct Paper: Codable, Equatable {
    var text: String, page: String, from: String        // from: the first day it counts, as 2026-12-31
    var title: String?, detail: String?, at: String?    // for the note at the notch. at: when a search in the evening ended
    var time: String?                                   // when you want to be told, if you chose that in Paperwork
    var key: String { (time ?? at).map { "\(text) \($0)" } ?? text }
    var icon: String { page == "jobs" ? "briefcase.fill" : page == "profile" ? "person.text.rectangle.fill" : "doc.text.fill" }

    static let path = NSHomeDirectory() + "/Library/Application Support/Paperwork/needs.json"
    static func day(_ d: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func read(_ data: Data?) -> [Paper] { (data.flatMap { try? JSONDecoder().decode([Paper].self, from: $0) } ?? []).filter { !$0.text.isEmpty } }
    static func due(_ l: [Paper], on day: String = day(), now: Date = Date()) -> [Paper] {
        l.filter { $0.from <= day && ($0.time.flatMap { ISO8601DateFormatter().date(from: $0) } ?? now) <= now }
    }
    static func due(_ data: Data?, on day: String = day(), now: Date = Date()) -> [Paper] { due(read(data), on: day, now: now) }
    /// What hasn't been told at the notch yet. The end of a search by itself and only that night, until 5 in the morning. Everything else together, from 9.
    /// What has a time of its own comes at that time, or as soon as someone is back.
    static func news(_ l: [Paper], told: [String], now: Date = Date()) -> [Paper] {
        let new = l.filter { !told.contains($0.key) }, night = day(now.addingTimeInterval(-5 * 3600))
        let timed = new.filter { $0.time != nil }
        if !timed.isEmpty { return timed }
        if let p = new.first(where: { $0.at.flatMap { ISO8601DateFormatter().date(from: $0) }.map { day($0.addingTimeInterval(-5 * 3600)) == night } ?? false }) { return [p] }
        return Calendar.current.component(.hour, from: now) >= 9 ? new.filter { $0.at == nil } : []
    }
    /// The two lines of the note.
    static func note(_ l: [Paper]) -> (title: String, text: String) {
        guard l.count == 1, let p = l.first else { return ("\(l.count) things need you in Paperwork", l.map(\.text).joined(separator: ", ")) }
        return (p.title ?? p.text, p.detail ?? (p.title == nil ? "Open Paperwork to finish it" : p.text))
    }
    /// Only ever one line.
    static func line(_ l: [Paper]) -> String? { l.first.map { l.count == 1 ? $0.text : "\($0.text), and \(l.count - 1) more" } }
    static func link(_ l: [Paper]) -> URL? { l.first.flatMap { p in URL(string: "paperwork://" + (["jobs", "invoices", "profile"].contains(p.page) ? p.page : "invoices")) } }
}
