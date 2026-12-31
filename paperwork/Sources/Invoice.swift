import Foundation

/// One line of an invoice.
struct Row: Codable, Identifiable, Equatable {
    var id = UUID()
    var name = "", hours: Double?, rate = 500
    var guess = false                       // the hours were worked out from sessions, not typed or read from a calendar
    var from: [String: Double] = [:]        // what it came from, and how many hours of that are in here

    var amount: Double { ((hours ?? 0) * Double(rate) * 100).rounded() / 100 }
    var isBlank: Bool { name.trimmingCharacters(in: .whitespaces).isEmpty && hours == nil }
}

struct Invoice: Codable, Identifiable, Equatable {
    var id = UUID()
    var number: Int, date: Day
    var start: Day                          // the work it is for
    var end: Day? = nil                     // without one, up to its date
    var rows: [Row] = []
    var saved: Saved?, imported = false
    var picked: Bool?                       // its date was chosen. Until then a draft has today's
    var sent: Day?                          // when you sent its PDF
    var paid: Day?                          // when the money came
    var asked: Day?                         // when you last asked for it
    var remind: Date?                       // when you want to be reminded that it isn't paid

    /// What the last PDF said, to know when it is out of date.
    struct Saved: Codable, Equatable { var at: Date, file: String, number: Int, date: Day, rows: [Row] }

    var until: Day { end ?? date }
    var total: Double { rows.map(\.amount).reduce(0, +) }
    var hours: Double { rows.compactMap(\.hours).reduce(0, +) }
    var isChanged: Bool { saved.map { $0.number != number || $0.date != date || !same($0.rows, rows) } ?? false }
    var isDraft: Bool { saved == nil && !imported }
    /// Later work still goes on it. What was sent is done, unless you change it again. What was paid is done for good.
    var takesWork: Bool { !imported && paid == nil && (sent == nil || isChanged) }
    /// One that was made before went out on its date, as far as anyone knows.
    var went: Day? { sent ?? (imported ? date : nil) }
    /// Those from before are only followed when you want to be reminded.
    var isWaiting: Bool { went != nil && paid == nil && (!imported || remind != nil || asked != nil) }
    /// When it is time to ask for the money: when you chose to, or else a week after you did, or when it is late.
    func toAsk(after days: Int) -> Day? { isWaiting ? remind.map { Day($0) } ?? asked?.adding(7) ?? went!.adding(days) : nil }
    func isToAsk(after days: Int, _ now: Date = Date()) -> Bool { toAsk(after: days).map { $0 <= Day(now) && (remind ?? now) <= now } ?? false }
    func isLate(after days: Int, _ now: Day = .today) -> Bool { isWaiting && went!.adding(days) <= now }
    /// Until it is sent: on its date when it was made ahead, or else the day after it was saved.
    var toSend: Day? { guard let s = saved, sent == nil else { return nil }; let d = Day(s.at); return d < date ? date : d.adding(1) }
    private func same(_ a: [Row], _ b: [Row]) -> Bool { a.map { [$0.name, "\($0.hours ?? 0)", "\($0.rate)"] } == b.map { [$0.name, "\($0.hours ?? 0)", "\($0.rate)"] } }

    /// Why it can't be saved as a PDF yet.
    func problem(others: [Invoice]) -> String? {
        let used = rows.filter { !$0.isBlank }
        if used.isEmpty { return "Add a row first" }
        let unnamed = used.filter { $0.name.trimmingCharacters(in: .whitespaces).isEmpty }.count, empty = used.filter { ($0.hours ?? 0) <= 0 }.count
        if unnamed > 0 { return unnamed == 1 ? "One row has no name" : "\(unnamed) rows have no name" }
        if empty > 0 { return empty == 1 ? "One row has no hours" : "\(empty) rows have no hours" }
        if others.contains(where: { $0.id != id && $0.number == number }) { return "Invoice \(padded(number)) already exists" }
        return nil
    }
}

func padded(_ n: Int) -> String { String(format: "%02d", n) }
/// ₹35000 and ₹2250.50, as on the invoices so far.
func money(_ v: Double) -> String { "₹" + plain(v, places: 2, keepsZeros: true) }
func hoursText(_ v: Double) -> String { plain(v, places: 2) }
private func plain(_ v: Double, places: Int, keepsZeros: Bool = false) -> String {
    if v == v.rounded() { return String(Int(v)) }
    var s = String(format: "%.\(places)f", v)
    if !keepsZeros { while s.hasSuffix("0") { s.removeLast() } }
    return s
}
/// "4.5", "4:30", "4h 30m" and "45m". Nil when it isn't a time.
func readHours(_ text: String) -> Double? {
    let t = text.lowercased().replacingOccurrences(of: ",", with: ".").filter { !$0.isWhitespace }
    let v: Double?
    if let m = t.wholeMatch(of: #/(\d+):([0-5]\d)/#) { v = Double(m.1)! + Double(m.2)! / 60 }
    else if let m = t.wholeMatch(of: #/(\d+(?:\.\d+)?)h(?:(\d+)m?)?/#) { v = Double(m.1)! + (m.2.flatMap { Double($0) } ?? 0) / 60 }
    else if let m = t.wholeMatch(of: #/(\d+)m/#) { v = Double(m.1)! / 60 }
    else { v = t.allSatisfy { $0.isNumber || $0 == "." } ? Double(t) : nil }
    return v.flatMap { $0 >= 0 && $0 < 1000 ? ($0 * 100).rounded() / 100 : nil }
}

/// Everything that stays the same on every invoice.
struct Details: Codable, Equatable {
    var name = "", address = "", phone = "", email = "", pan = ""
    var billTo = "", bank = "", declaration = ""
    var rate = 500, usualHours: Double?, dueDay = 18, payIn = 30     // payIn: days until one that was sent is late
    var folder = "~/Documents/Invoices", file = "Invoice {number}"
    var workFolders: [String] = []          // work in these can go on an invoice
    var lookAt = 20 * 60                    // when it looks for work every evening, as minutes after midnight
    var isEmpty: Bool { name.isEmpty && billTo.isEmpty && bank.isEmpty }

    init() {}
    init(from d: Decoder) throws {          // a file from an older version may miss some
        self.init()
        let c = try d.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ k: CodingKeys, _ v: inout T) { if let x = try? c.decode(T.self, forKey: k) { v = x } }
        read(.name, &name); read(.address, &address); read(.phone, &phone); read(.email, &email); read(.pan, &pan)
        read(.billTo, &billTo); read(.bank, &bank); read(.declaration, &declaration)
        read(.rate, &rate); usualHours = try? c.decode(Double.self, forKey: .usualHours); read(.dueDay, &dueDay); read(.payIn, &payIn)
        read(.folder, &folder); read(.file, &file); read(.workFolders, &workFolders); read(.lookAt, &lookAt)
    }
    func fileName(_ n: Int) -> String {
        let s = file.replacingOccurrences(of: "{number}", with: padded(n)).replacingOccurrences(of: "/", with: "-").trimmingCharacters(in: .whitespaces)
        return (s.isEmpty ? "Invoice \(padded(n))" : s) + ".pdf"
    }
}

func full(_ path: String) -> String { path == "~" ? home : path.hasPrefix("~/") ? home + path.dropFirst() : path }
func tilde(_ path: String) -> String { path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path }

/// When the next invoice is due: the usual day in the month after the last one.
func nextDue(after last: Day, on day: Int) -> Day {
    let next = Day.calendar.date(byAdding: .month, value: 1, to: Day(String(last.text.prefix(7)) + "-01")!.date)!
    let length = Day.calendar.range(of: .day, in: .month, for: next)!.count
    return Day(String(Day(next).text.prefix(8)) + String(format: "%02d", min(max(day, 1), length)))!
}
