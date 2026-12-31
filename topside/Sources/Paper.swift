import Foundation

/// Something Paperwork is waiting for, like an invoice that is due. Paperwork writes these to a file of its own.
struct Paper: Codable, Equatable {
    var text: String, page: String, from: String        // from: the first day it counts, as 2026-12-31

    static let path = NSHomeDirectory() + "/Library/Application Support/Paperwork/needs.json"
    static func day(_ d: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    static func due(_ data: Data?, on day: String = day()) -> [Paper] {
        (data.flatMap { try? JSONDecoder().decode([Paper].self, from: $0) } ?? []).filter { $0.from <= day && !$0.text.isEmpty }
    }
    /// Only ever one line.
    static func line(_ l: [Paper]) -> String? { l.first.map { l.count == 1 ? $0.text : "\($0.text), and \(l.count - 1) more" } }
    static func link(_ l: [Paper]) -> URL? { l.first.flatMap { p in URL(string: "paperwork://" + (["jobs", "invoices", "profile"].contains(p.page) ? p.page : "invoices")) } }
}
