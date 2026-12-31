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
    /// That day of its month, or of one after it. A shorter month uses its last day.
    func inMonth(_ day: Int, adding n: Int = 0) -> Day {
        let first = Day(String(text.prefix(8)) + "01")!.adding(n, .month), length = Day.calendar.range(of: .day, in: .month, for: first.date)!.count
        return Day(String(first.text.prefix(8)) + String(format: "%02d", min(max(day, 1), length)))!
    }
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

/// What happens by itself every day, at times given as minutes after midnight.
enum Clock {
    /// The last of these times that has passed since 5 in the morning. A Mac that slept through one catches up the same night, and not the day after.
    static func passed(_ times: [Int], _ now: Date = Date()) -> Date? {
        let c = Calendar.current, day = c.startOfDay(for: now.addingTimeInterval(-5 * 3600))
        return times.compactMap { t in c.date(byAdding: .day, value: t < 300 ? 1 : 0, to: day).flatMap { c.date(bySettingHour: t / 60, minute: t % 60, second: 0, of: $0) } }.filter { $0 <= now }.max()
    }
    static func isDue(_ times: [Int], last: Date?, _ now: Date = Date()) -> Bool { passed(times, now).map { s in last.map { $0 < s } ?? true } ?? false }
    static func next(_ times: [Int], _ now: Date = Date()) -> Int { let c = Calendar.current.dateComponents([.hour, .minute], from: now), m = c.hour! * 60 + c.minute!, l = times.sorted(); return l.first { $0 > m } ?? l.first ?? 0 }
    static func at(_ day: Day, _ t: Int) -> Date { Calendar.current.date(bySettingHour: t / 60, minute: t % 60, second: 0, of: day.date)! }
    /// A day and time of every month: when it was last, and when it is next.
    static func monthly(_ day: Int, _ t: Int, _ now: Date = Date()) -> (last: Date, next: Date) {
        let l = [-1, 0, 1].map { at(Day(now).inMonth(day, adding: $0), t) }
        return (l.last { $0 <= now }!, l.first { $0 > now }!)
    }
    static func text(_ t: Int) -> String { Calendar.current.date(bySettingHour: t / 60, minute: t % 60, second: 0, of: Date())!.formatted(date: .omitted, time: .shortened) }
}
