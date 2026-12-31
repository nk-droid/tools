import Foundation

let home = ProcessInfo.processInfo.environment["PAPERWORK_USER"] ?? NSHomeDirectory()

/// A date without a time, kept as 2026-12-20.
struct Day: Hashable, Comparable, Codable, CustomStringConvertible {
    let text: String
    static let calendar: Calendar = { var c = Calendar(identifier: .gregorian); c.locale = Locale(identifier: "en_US_POSIX"); return c }()

    init?(_ text: String) {
        let p = text.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, text.count == 10, let d = Day.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2])), Day(d).text == text else { return nil }
        self.text = text
    }
    init(_ date: Date) {
        let c = Day.calendar.dateComponents([.year, .month, .day], from: date)
        text = String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }
    /// A working day ends at 5 in the morning, so a late night counts as one day.
    init(working date: Date) { self.init(date.addingTimeInterval(-5 * 3600)) }
    init(from d: Decoder) throws {
        let s = try d.singleValueContainer().decode(String.self)
        guard let v = Day(s) else { throw DecodingError.dataCorrupted(.init(codingPath: d.codingPath, debugDescription: "Not a day: \(s)")) }
        self = v
    }
    func encode(to e: Encoder) throws { var c = e.singleValueContainer(); try c.encode(text) }

    static var today: Day { Day(Date()) }
    static func < (a: Day, b: Day) -> Bool { a.text < b.text }
    var description: String { text }
    var date: Date { let p = text.split(separator: "-").map { Int($0)! }; return Day.calendar.date(from: DateComponents(year: p[0], month: p[1], day: p[2]))! }
    func adding(_ n: Int, _ unit: Calendar.Component = .day) -> Day { Day(Day.calendar.date(byAdding: unit, value: n, to: date)!) }
    func days(to d: Day) -> Int { Day.calendar.dateComponents([.day], from: date, to: d.date).day! }

    /// As on the invoice: 20.12.2026
    var dotted: String { text.split(separator: "-").reversed().joined(separator: ".") }
    init?(dotted: String) { self.init(dotted.split(separator: ".").reversed().joined(separator: "-")) }
    /// 20 Dec, or 20 Dec 2025 when that is long ago.
    func short(_ now: Day = .today) -> String { Day.format(abs(days(to: now)) < 300 ? "d MMM" : "d MMM yyyy", date) }
    var month: String { Day.format("MMM yyyy", date) }

    private static func format(_ f: String, _ d: Date) -> String {
        let x = DateFormatter(); x.locale = Locale(identifier: "en_US_POSIX"); x.calendar = calendar; x.dateFormat = f
        return x.string(from: d)
    }
}

func count(_ n: Int, _ word: String, _ many: String? = nil) -> String { "\(n) \(n == 1 ? word : many ?? word + "s")" }

extension Date {
    /// Now, without a part of a second: that is lost when it is saved.
    static var whole: Date { Date(timeIntervalSince1970: Date().timeIntervalSince1970.rounded()) }
}
