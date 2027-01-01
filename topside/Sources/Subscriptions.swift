import Foundation

/// Something that costs money now or will, as written in the list: a free trial or a paid plan.
/// Dates are whole days, in the Mac's time zone.
struct Subscription: Identifiable, Equatable {
    enum Status: String { case trial, active, cancelled }
    var id = "", name = "", plan = ""
    var status = Status.active, changed: Date?
    var trialEnds: Date?            // the day a trial charges, or stops when `charges` is false
    var cancelBy: Date?             // the last safe day to cancel a trial
    var renews: Date?               // any day it renewed or will. The next one is counted from it.
    var charges = true
    var price: Double?, currency = "USD", every = ""        // week, month, 3 months, 6 months or year. Empty means once.
    var after = ""                  // instead of a price: "pay as you go"
    var card = "", upi = "", account = "", note = "", page: URL?
    var category: Category?         // as written, or what the name says
    var projects: [String] = []     // what uses it, for tech

    /// How often something can charge, and what part of it falls in a month.
    static let periods: [(name: String, unit: Calendar.Component, step: Int, monthly: Double)] =
        [("week", .day, 7, 52 / 12), ("month", .month, 1, 1), ("3 months", .month, 3, 1 / 3), ("6 months", .month, 6, 1 / 6), ("year", .year, 1, 1 / 12)]
    private var period: (name: String, unit: Calendar.Component, step: Int, monthly: Double)? { Self.periods.first { $0.name == every } }
    /// Every 3 months or less often, which is easy to forget.
    var isRare: Bool { period.map { $0.monthly < 0.5 } ?? false }

    /// In use and never charged, like the free plan of an app.
    var isFree: Bool { status == .active && (!charges || price == 0) }
    /// What the filters on the page go by. Cancelled ones have none.
    var kind: SubscriptionForm.Kind? { status == .trial ? .trial : status == .cancelled ? nil : isFree ? .free : .paid }
    /// Days until the last safe day to cancel a trial. 0 is today.
    func daysLeft(_ now: Date = Date()) -> Int? { cancelBy.map { days(from: now, to: $0) } }

    /// The next renewal of an active one. Counted from the first date, so the 31st stays the 31st.
    func nextRenewal(_ now: Date = Date()) -> Date? {
        guard status == .active, !isFree, let first = renews ?? trialEnds else { return nil }
        if days(from: now, to: first) >= 0 { return first }
        guard let p = period else { return nil }
        return (1...6000).lazy.compactMap { Calendar.current.date(byAdding: p.unit, value: p.step * $0, to: first) }.first { days(from: now, to: $0) >= 0 }
    }
    /// The period it is in: from the last renewal to the next one, and how much of it has passed. Nothing if it was paid further ahead.
    func period(_ now: Date = Date()) -> (from: Date, to: Date, passed: Double)? {
        guard let to = nextRenewal(now), let p = period, let first = renews ?? trialEnds else { return nil }
        let steps = to == first ? 0 : (1...6000).first { Calendar.current.date(byAdding: p.unit, value: p.step * $0, to: first) == to } ?? 0
        guard let from = Calendar.current.date(byAdding: p.unit, value: p.step * (steps - 1), to: first), days(from: from, to: now) >= 0 else { return nil }
        return (from, to, Double(days(from: from, to: now)) / Double(max(1, days(from: from, to: to))))
    }
    func nextCharge(_ now: Date = Date()) -> Date? { status == .trial ? (charges && !overdue(now) ? trialEnds : nil) : nextRenewal(now) }

    enum Group { case decide, trial, active, free, cancelled }
    static let soon = 7
    func group(_ now: Date = Date()) -> Group {
        if status != .trial { return status == .active ? isFree ? .free : .active : .cancelled }
        guard let trialEnds else { return charges ? .decide : .trial }
        if !charges { return days(from: now, to: trialEnds) < 0 ? .cancelled : .trial }
        return (daysLeft(now) ?? 0) <= Self.soon ? .decide : .trial
    }
    /// The trial ended, and nobody said what happened.
    func overdue(_ now: Date = Date()) -> Bool { status == .trial && charges && trialEnds.map { days(from: now, to: $0) <= 0 } ?? false }

    /// "$10 a month", "₹999 every 3 months"
    var cost: String? { price.map { money($0, currency) + (every.isEmpty ? "" : every.first!.isNumber ? " every \(every)" : " a \(every)") } ?? (after.isEmpty ? nil : after) }
    /// Per month, to add up. Nothing for one-time prices.
    var monthly: Double? { isFree ? nil : price.flatMap { p in period.map { p * $0.monthly } } }

    /// The second line of a row: what it costs, or what happens if nothing is done.
    func outcome(_ now: Date = Date()) -> String {
        switch status {
        case .cancelled: return "Cancelled" + (changed.map { " \(shortDay($0, now: now))" } ?? "")
        case .active:
            if isFree { return "Free, nothing is charged" }
            let c = cost ?? "Price missing"
            return c.prefix(1).uppercased() + c.dropFirst() + (nextRenewal(now).map { ", renews \(shortDay($0, now: now))" } ?? "")
        case .trial:
            guard let trialEnds else { return !charges ? "Ends without a charge" : "End date missing" + (cost.map { ", then \($0)" } ?? "") }
            if !charges { return days(from: now, to: trialEnds) < 0 ? "Ended \(shortDay(trialEnds, now: now)), no charge" : "Stops by itself on \(shortDay(trialEnds, now: now)), no charge" }
            let c = cost ?? "a price that isn't in the list"
            switch days(from: now, to: trialEnds) {
            case ..<0: return "Ended \(shortDay(trialEnds, now: now)), may have charged \(c)"
            case 0: return "Charges \(c) today"
            default: return "Then \(c) from \(shortDay(trialEnds, now: now))"
            }
        }
    }
    /// What a row says it costs: "then", "$20", "a month".
    func amount() -> (before: String, price: String, after: String) {
        if isFree { return ("", "Free", "") }
        if !charges { return ("", "No charge", "") }
        let then = status == .trial ? "then" : ""
        guard let price else { return after.isEmpty ? ("", "Price missing", "") : (then, after, "") }
        return (then, money(price, currency), every.isEmpty ? "" : every.first!.isNumber ? "every \(every)" : "a \(every)")
    }
    /// What happens next, without the price.
    func next(_ now: Date = Date()) -> String {
        if status == .active { return isFree ? "Nothing is charged" : nextRenewal(now).map { "Renews \(shortDay($0, now: now))" } ?? (every.isEmpty ? "Paid once" : "Renewal date missing") }
        guard let trialEnds else { return charges ? "End date missing" : "Ends without a charge" }
        let n = days(from: now, to: trialEnds), day = shortDay(trialEnds, now: now)
        return !charges ? n < 0 ? "Ended \(day)" : "Stops by itself on \(day)" : n < 0 ? "Ended \(day), may have charged you" : n == 0 ? "Charges today" : "Charges from \(day)"
    }
    /// When that is.
    func nextDay(_ now: Date = Date()) -> Date? { status == .active ? nextRenewal(now) : trialEnds }
    /// On the right of a row.
    func countdown(_ now: Date = Date()) -> String {
        if status == .active { return nextRenewal(now).map { untilText(days(from: now, to: $0)) } ?? "" }
        if !charges { return trialEnds.map { untilText(days(from: now, to: $0)) } ?? "add a date" }
        guard let trialEnds, let left = daysLeft(now) else { return "add a date" }
        if days(from: now, to: trialEnds) < 0 { return "check it" }
        return left < 0 ? "cancel now" : left == 0 ? "last day to cancel" : left == 1 ? "1 day to cancel" : "\(left) days to cancel"
    }
}

func days(from a: Date, to b: Date) -> Int { let c = Calendar.current; return c.dateComponents([.day], from: c.startOfDay(for: a), to: c.startOfDay(for: b)).day ?? 0 }
func untilText(_ n: Int) -> String { n < 0 ? "ended" : n == 0 ? "today" : n == 1 ? "tomorrow" : "in \(n) days" }

private let dayFormat: DateFormatter = { let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.dateFormat = "yyyy-MM-dd"; f.isLenient = false; return f }()
func parseDay(_ s: Any?) -> Date? { (s as? String).flatMap { dayFormat.date(from: $0.trimmingCharacters(in: .whitespaces)) } }
func dayText(_ d: Date) -> String { dayFormat.string(from: d) }
/// "12 Jan", with the year when it isn't this one or the next months'.
func shortDay(_ d: Date, now: Date = Date()) -> String {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = abs(d.timeIntervalSince(now)) > 300 * 86400 ? "d MMM yyyy" : "d MMM"; return f.string(from: d)
}
/// "19" and "Jan", and the year if it isn't the next 19 January.
func dayAndMonth(_ d: Date, now: Date = Date()) -> (day: String, month: String) {
    let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d"; let day = f.string(from: d)
    f.dateFormat = (-300...364).contains(days(from: now, to: d)) ? "MMM" : "MMM yyyy"; return (day, f.string(from: d))
}
/// "$10", "$9.99", "₹499"
func money(_ v: Double, _ currency: String) -> String {
    let f = NumberFormatter(); f.locale = Locale(identifier: currency.uppercased() == "INR" ? "en_IN" : "en_US"); f.numberStyle = .currency; f.currencyCode = currency.uppercased()
    if v == v.rounded() { f.maximumFractionDigits = 0 }
    return f.string(from: v as NSNumber) ?? "\(currency) \(v)"
}
/// "$48 and ₹499 a month". Different currencies aren't mixed.
func monthlyTotal(_ l: [Subscription]) -> String? {
    var sums: [String: Double] = [:]
    for t in l { if let m = t.monthly { sums[t.currency.uppercased(), default: 0] += m } }
    return sums.isEmpty ? nil : sums.sorted { $0.value > $1.value }.map { money($0.value < 100 ? ($0.value * 100).rounded() / 100 : $0.value.rounded(), $0.key) }.joined(separator: " and ")
}

// MARK: What was typed

/// A date the way people write it: "12 Jan", "Jan 12, 2027", "12/1", "2027-01-12", "tomorrow", "in 14 days".
/// Without a year it is the next one, or one from the last two months.
func typedDay(_ s: String, now: Date = Date(), dayFirst: Bool = (DateFormatter.dateFormat(fromTemplate: "dM", options: 0, locale: .current) ?? "d").first != "M") -> Date? {
    if let d = parseDay(s) { return d }
    let cal = Calendar.current, today = cal.startOfDay(for: now)
    var words = s.lowercased().matches(of: #/[0-9]+|\p{L}+/#).map { String($0.output) }
    if words == ["today"] { return today }
    if words == ["tomorrow"] { return cal.date(byAdding: .day, value: 1, to: today) }
    if words.first == "in" { words.removeFirst() }
    if words.count == 2, let n = Int(words[0]), n <= 1000, let (part, step) = ["day": (Calendar.Component.day, 1), "week": (.day, 7), "month": (.month, 1), "year": (.year, 1)][words[1].hasSuffix("s") ? String(words[1].dropLast()) : words[1]] {
        return cal.date(byAdding: part, value: n * step, to: today)
    }
    let months = ["january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december"]
    let weekdays = ["monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday"]
    var n: [Int] = [], month: Int?
    for w in words {
        if let i = Int(w) { n.append(i) }
        else if w == "sept" || w.count > 2 && months.contains(where: { $0.hasPrefix(w) }) { guard month == nil else { return nil }; month = months.firstIndex { $0.hasPrefix(w.prefix(3)) }! + 1 }
        else if !["st", "nd", "rd", "th", "of"].contains(w), !(w.count > 2 && weekdays.contains { $0.hasPrefix(w) }) { return nil }
    }
    var day = 0, year: Int?
    if let m = month {
        guard n.count == 1 || n.count == 2 else { return nil }
        if n.count == 2, n[0] > 31 { n.swapAt(0, 1) }
        (day, month, year) = (n[0], m, n.count == 2 ? n[1] : nil)
    } else {
        if n.count == 3, n[0] > 31 { (day, month, year) = (n[2], n[1], n[0]) }
        else if n.count == 2 || n.count == 3 { let first = n[0] > 12 || n[1] <= 12 && dayFirst; (day, month, year) = (first ? n[0] : n[1], first ? n[1] : n[0], n.count == 3 ? n[2] : nil) }
        else { return nil }
    }
    func made(_ y: Int) -> Date? { cal.date(from: DateComponents(year: y, month: month, day: day)).flatMap { let c = cal.dateComponents([.month, .day], from: $0); return c.month == month && c.day == day ? $0 : nil } }
    if let y = year { let full = y < 100 ? y + 2000 : y; return (2000...2100).contains(full) ? made(full) : nil }
    let from = cal.component(.year, from: now) - 1
    return (from...from + 9).lazy.compactMap(made).first { days(from: now, to: $0) >= -60 }
}

/// "15", "$9.99", "₹1,299", "499 INR". The currency only if one was typed.
func typedPrice(_ s: String) -> (Double, String?)? {
    guard let m = s.uppercased().wholeMatch(of: #/\s*([$€£₹]|[A-Z]{3})?\s*([0-9][0-9.,]*)\s*([$€£₹]|[A-Z]{3})?\s*/#) else { return nil }
    var n = String(m.2)
    if !n.contains("."), let c = n.lastIndex(of: ","), n.distance(from: c, to: n.endIndex) == 3, n.filter({ $0 == "," }).count == 1 { n.replaceSubrange(c...c, with: ".") }   // 9,99
    guard let v = Double(n.replacingOccurrences(of: ",", with: "")), v.isFinite else { return nil }
    guard let sign = (m.1 ?? m.3).map(String.init) else { return (v, nil) }
    guard let code = ["$": "USD", "€": "EUR", "£": "GBP", "₹": "INR"][sign] ?? (Locale.commonISOCurrencyCodes.contains(sign) ? sign : nil) else { return nil }
    return (v, code)
}

/// Only the end of a card number is ever kept.
func shortCard(_ s: String) -> String {
    s.replacing(#/[0-9](?:[ -]?[0-9]){11,}/#) { "ending " + $0.output.filter(\.isNumber).suffix(4) }
}

/// The form on the page, as typed so far.
struct SubscriptionForm: Equatable {
    enum Field: String, CaseIterable { case name, plan, date, price, card, upi, projects, account, page, note }
    var id: String?                 // the entry it changes. Nil makes a new one.
    var trial = true, stops = false // stops: nothing is charged, when the trial ends or ever
    enum Kind: String, CaseIterable { case trial = "Trials", paid = "Paid", free = "Free" }
    var kind: Kind {
        get { trial ? .trial : stops ? .free : .paid }
        set { if newValue != kind { trial = newValue == .trial; stops = newValue == .free } }
    }
    var chosen: Category?           // by hand. Until then it goes by the name.
    var category: Category? { chosen ?? Category.guess(self[.name]) }
    var currency = "USD", every = "month"
    var byUPI = false { didSet { if byUPI, !oldValue, clean(.price).isEmpty { currency = "INR" } } }        // UPI pays in rupees
    private var text: [Field: String] = [:]
    subscript(f: Field) -> String { get { text[f] ?? "" } set { text[f] = newValue.isEmpty ? nil : newValue } }
    private func clean(_ f: Field) -> String { self[f].trimmingCharacters(in: .whitespacesAndNewlines) }

    /// A new one starts with the currency and way to pay of the last one. The first one starts with the Mac's currency.
    init(after last: Subscription? = nil, region: String? = Locale.current.currency?.identifier) {
        currency = last?.currency.uppercased() ?? (region == "INR" ? "INR" : "USD"); byUPI = last.map { !$0.upi.isEmpty } ?? false
    }
    init(_ t: Subscription, now: Date = Date()) {
        id = t.id; trial = t.status == .trial; byUPI = !t.upi.isEmpty; stops = !t.charges || t.isFree; currency = t.currency.uppercased(); every = t.price == nil && t.every.isEmpty ? "month" : t.every
        self[.name] = t.name; self[.plan] = t.plan; self[.card] = t.card; self[.upi] = t.upi; self[.account] = t.account; self[.note] = t.note; self[.page] = t.page?.absoluteString ?? ""
        chosen = t.category; self[.projects] = t.projects.joined(separator: ", ")
        self[.date] = (trial ? t.trialEnds : t.nextRenewal(now) ?? t.renews ?? t.trialEnds).map(Self.text) ?? ""
        self[.price] = t.price.map { $0 == $0.rounded() ? String(Int($0)) : "\($0)" } ?? t.after
    }
    static func text(_ d: Date) -> String { let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = "d MMM yyyy"; return f.string(from: d) }

    func day(_ now: Date = Date()) -> Date? { typedDay(clean(.date), now: now) }
    /// Instead of a number, words like "pay as you go".
    private var words: String? { let p = clean(.price); return typedPrice(p) == nil && p.first?.isLetter == true ? p : nil }
    private var link: String? {
        let p = clean(.page), full = p.contains("://") ? p : "https://" + p
        guard !p.contains(" "), let u = URL(string: full), ["https", "http"].contains(u.scheme?.lowercased()), u.host()?.contains(".") == true else { return nil }
        return full
    }
    /// The fields that matter most, in order. Return goes to the next one that is empty.
    var asked: [Field] { kind == .free ? [.name] : stops ? [.name, .date] : [.name, .date, .price] }
    var fields: [Field] {
        Field.allCases.filter { f in
            if f == .projects { return category == .tech }
            return kind == .free ? ![.date, .price, .card, .upi].contains(f) : f != (byUPI ? .card : .upi) && (f != .price || !stops)
        }
    }
    var shownCurrency: String { typedPrice(clean(.price))?.1 ?? currency }        // what was typed with the price wins

    /// What has to be fixed before it can be saved.
    func problem(_ now: Date = Date()) -> (field: Field, text: String)? {
        if clean(.name).isEmpty { return (.name, "It needs a name") }
        return wrong(now).first
    }
    /// Fields with something in them that can't be read.
    func wrong(_ now: Date = Date()) -> [(field: Field, text: String)] {
        var l: [(field: Field, text: String)] = []
        if fields.contains(.date), !clean(.date).isEmpty, day(now) == nil { l.append((.date, "Write the date like 12 Jan or 2027-01-12")) }
        if fields.contains(.price), !clean(.price).isEmpty, typedPrice(clean(.price)) == nil, words == nil { l.append((.price, "Write the price like 15 or $9.99")) }
        if !clean(.page).isEmpty, link == nil { l.append((.page, "The cancel page isn't a web address")) }
        return l
    }
    /// The list will warn before this one charges.
    func willAlert(_ now: Date = Date()) -> Bool { day(now) != nil && !stops && (trial || Subscription(every: every).isRare) }
    /// What the date means.
    func hint(_ now: Date = Date()) -> String {
        if kind == .free { return "Nothing is charged, so there are no alerts" }
        if clean(.name).isEmpty, clean(.date).isEmpty { return "Only the name is needed" }
        guard let d = day(now) else { return clean(.date).isEmpty && (trial || Subscription(every: every).isRare) ? "Add a date to get alerts" : "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "en_GB"); f.dateFormat = days(from: now, to: d) > 300 ? "EEE d MMM yyyy" : "EEE d MMM"
        if trial {
            let n = days(from: now, to: d)
            if n < 0 { return "Ended \(-n) day\(n == -1 ? "" : "s") ago" }
            if stops { return "Stops \(f.string(from: d)), \(untilText(n))" }
            guard n > 0, let by = Calendar.current.date(byAdding: .day, value: -1, to: d) else { return "Charges today" }
            return "Cancel by \(f.string(from: by)), \(untilText(n - 1))"
        }
        guard let next = Subscription(renews: d, every: every).nextRenewal(now) else { return "" }
        return "Next on \(f.string(from: next)), \(untilText(days(from: now, to: next)))"
    }

    /// The entry with what was changed in the form. Everything else in it stays.
    func entry(_ old: [String: Any], from was: SubscriptionForm?, now: Date = Date()) -> [String: Any] {
        var d = old
        let before = was ?? SubscriptionForm(region: nil), new = was == nil, free = kind == .free, switched = new || kind != before.kind
        func put(_ k: String, _ v: String?) { d[k] = v?.isEmpty == false ? v : nil }
        func changed(_ f: Field) -> Bool { self[f] != before[f] }
        if changed(.name) { put("name", clean(.name)) }
        if changed(.plan) { put("plan", clean(.plan)) }
        if changed(.card) || changed(.upi) || byUPI != before.byUPI { put("card", byUPI ? nil : shortCard(clean(.card))); put("upi", byUPI ? clean(.upi) : nil) }
        if changed(.account) { put("account", clean(.account)) }
        if changed(.page) { put("cancel", link) }
        if changed(.note) { put("note", clean(.note)) }
        if new || category != before.category || changed(.projects) { put("category", category?.rawValue.lowercased()) }
        if changed(.projects) || category != before.category { let l = category == .tech ? ProjectNames.list(self[.projects]) : []; d["projects"] = l.isEmpty ? nil : l }
        if switched { d["status"] = trial ? "trial" : "active"; d["was"] = nil; d["changed"] = nil }
        if switched || changed(.date) { for k in ["trialEnds", "cancelBy", "renews"] { d[k] = nil }; if !free { put(trial ? "trialEnds" : "renews", day(now).map(dayText)) } }
        if switched || stops != before.stops { d["charges"] = stops ? false : nil }
        if free { if switched { for k in ["price", "every", "currency", "after"] { d[k] = nil } } }
        else if switched || changed(.price) || currency != before.currency || every != before.every {
            let p = typedPrice(clean(.price))
            d["price"] = p?.0; put("every", p == nil ? nil : every); put("currency", p == nil ? nil : p?.1 ?? currency); put("after", p == nil ? words : nil)
        }
        return d
    }
}

/// The list is a file. The page changes only what was chosen or typed there, so a person or Claude can edit it too.
enum SubscriptionList {
    static let path = AnswerDesk.folder + "/subscriptions.json"
    static let how = "One entry per free trial or paid plan. Dates are year-month-day. status: trial, active or cancelled. trialEnds: the day a trial charges. cancelBy: the last safe day to cancel a trial, the day before if left out. renews: any renewal date of an active plan. every: week, month, 3 months, 6 months or year. card or upi: what pays for it. charges: false if a trial just stops, or if an active one is free. category: tech, entertainment, productivity, learning, health or other, worked out from the name if left out. projects: a list of what uses it, for tech."
    static let example: [String: Any] = ["name": "Example app", "plan": "Pro", "status": "trial", "trialEnds": "2027-01-31", "cancelBy": "2027-01-30", "renews": "", "price": 10, "currency": "USD", "every": "month",
                                         "card": "Visa ending 1234", "account": "you@example.com", "cancel": "https://example.com/billing", "note": "", "charges": true, "category": "tech", "projects": ["website"]]

    /// Nil when the file isn't a list. Entries without a name are left out.
    static func read(_ data: Data) -> [Subscription]? {
        guard let top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let list = top["subscriptions"] as? [[String: Any]] else { return nil }
        return names(list).compactMap(entry)
    }
    private static func entry(_ id: String, _ d: [String: Any]) -> Subscription? {
        func s(_ k: String) -> String { (d[k] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !s("name").isEmpty else { return nil }
        var t = Subscription(id: id, name: s("name"), plan: s("plan"))
        t.status = status(d); t.changed = parseDay(d["changed"])
        t.charges = d["charges"] as? Bool ?? true
        t.trialEnds = parseDay(d["trialEnds"]); t.renews = parseDay(d["renews"])
        t.cancelBy = parseDay(d["cancelBy"]) ?? t.trialEnds.flatMap { Calendar.current.date(byAdding: .day, value: -1, to: $0) }
        t.price = (d["price"] as? NSNumber)?.doubleValue ?? Double(s("price"))
        if !s("currency").isEmpty { t.currency = s("currency") }
        t.every = ["monthly": "month", "yearly": "year", "annual": "year", "weekly": "week", "quarterly": "3 months", "quarter": "3 months", "half-yearly": "6 months"][s("every").lowercased()] ?? s("every").lowercased()
        t.after = s("after"); t.card = s("card"); t.upi = s("upi"); t.account = s("account"); t.note = s("note")
        t.projects = (d["projects"] as? [String]).map { ProjectNames.list($0.joined(separator: ",")) } ?? ProjectNames.list(s("projects"))
        t.category = Category(typed: s("category")) ?? (t.projects.isEmpty ? Category.guess(t.name) : .tech)
        t.page = URL(string: s("cancel")).flatMap { ["https", "http"].contains($0.scheme?.lowercased()) ? $0 : nil }
        return t
    }
    /// Without a status, something with an end date is a trial.
    private static func status(_ d: [String: Any]) -> Subscription.Status {
        (d["status"] as? String).flatMap { Subscription.Status(rawValue: $0.lowercased()) } ?? (parseDay(d["trialEnds"]) == nil ? .active : .trial)
    }
    /// The same app can be in the list twice, so the second one gets a number.
    private static func names(_ l: [[String: Any]]) -> [(String, [String: Any])] {
        var seen: [String: Int] = [:]
        return l.map { d in
            let k = "t:\(d["name"] as? String ?? ""):\(d["trialEnds"] as? String ?? d["renews"] as? String ?? "")"
            seen[k, default: 0] += 1
            return (seen[k]! == 1 ? k : "\(k):\(seen[k]!)", d)
        }
    }

    /// The file with one status changed, and everything else in it as it was. Nil goes back to the status before.
    static func set(_ id: String, _ new: Subscription.Status?, in data: Data, now: Date = Date()) -> Data? {
        guard var top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], var list = top["subscriptions"] as? [[String: Any]],
              let i = names(list).firstIndex(where: { $0.0 == id }) else { return nil }
        if let new {
            list[i]["was"] = status(list[i]).rawValue; list[i]["status"] = new.rawValue; list[i]["changed"] = dayText(now)
        } else {
            list[i]["status"] = list[i]["was"]; list[i]["was"] = nil; list[i]["changed"] = nil
        }
        top["subscriptions"] = list
        return write(top)
    }
    /// The file with what was typed in the form, and the id of that entry.
    static func put(_ f: SubscriptionForm, in data: Data, now: Date = Date()) -> (Data, String)? {
        guard var top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], var list = top["subscriptions"] as? [[String: Any]], f.problem(now) == nil else { return nil }
        var i = list.count
        if let id = f.id {
            guard let at = names(list).firstIndex(where: { $0.0 == id }), let old = entry(id, list[at]) else { return nil }
            i = at; list[i] = f.entry(list[i], from: SubscriptionForm(old, now: now), now: now)
        } else { list.append(f.entry([:], from: nil, now: now)) }
        top["subscriptions"] = list
        return write(top).map { ($0, names(list)[i].0) }
    }
    static func remove(_ id: String, in data: Data) -> Data? {
        guard var top = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], var list = top["subscriptions"] as? [[String: Any]], let i = names(list).firstIndex(where: { $0.0 == id }) else { return nil }
        list.remove(at: i); top["subscriptions"] = list
        return write(top)
    }
    static func write(_ top: [String: Any]) -> Data? { try? JSONSerialization.data(withJSONObject: tidy(top), options: [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]) }

    /// Prices stay as they were typed: 9.99, not 9.9900000000000002.
    private static func tidy(_ v: Any) -> Any {
        if let d = v as? [String: Any] { return d.mapValues(tidy) }
        if let l = v as? [Any] { return l.map(tidy) }
        if let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue != n.doubleValue.rounded() { return NSDecimalNumber(string: "\(n.doubleValue)") }
        return v
    }

    /// Makes an empty list if there is none.
    static func create(_ path: String = path) {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: path), let d = write(["how": how, "example": example, "subscriptions": []]) else { return }
        try? fm.createDirectory(atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        save(d, path)
    }
    @discardableResult static func save(_ d: Data, _ path: String = path) -> Bool {
        guard (try? d.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else { return false }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: path)      // it holds account names
        return true
    }
}

/// When to warn about a trial: a week, three days and one day before the last safe day, on that day, and once if it ran out.
/// About a plan that renews every 3 months or less often: a week and a day before. Weekly and monthly plans renew without a word.
enum ChargeAlert {
    static func stage(_ t: Subscription, _ now: Date = Date()) -> Int? {
        if t.status == .active, t.isRare, let r = t.nextRenewal(now) { let n = days(from: now, to: r); return n <= 1 ? 2 : n <= Subscription.soon ? 1 : nil }
        guard t.status == .trial, t.charges, let left = t.daysLeft(now) else { return nil }
        if t.overdue(now) { return 5 }
        return left <= 0 ? 4 : left == 1 ? 3 : left <= 3 ? 2 : left <= Subscription.soon ? 1 : nil
    }
    /// Every renewal is told on its own.
    static func key(_ t: Subscription, _ now: Date = Date()) -> String { t.id + (t.nextRenewal(now).map { ":" + dayText($0) } ?? "") }
    /// The ones to tell about now. `told` holds the last stage told for each.
    static func due(_ l: [Subscription], told: [String: Int], now: Date = Date()) -> [Subscription] { l.filter { t in stage(t, now).map { $0 > told[key(t, now)] ?? 0 } ?? false } }
}
