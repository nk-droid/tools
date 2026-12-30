import Foundation

// What Google Cloud has really cost, from the billing export in the user's own BigQuery. Google has no other way to look it up.
// It is read with the `bq` and `gcloud` programs, which use their own login.

struct CloudBill: Codable, Equatable {
    /// One project in one month. Amounts are in the currency of the bill. Credits are below zero.
    struct Line: Codable, Equatable { var month: String, project: String, currency: String, used: Double, credits: Double, promo: Double, promoUSD: Double }
    var lines: [Line], upTo: Date, readAt: Date

    /// "202612". Google's months start at midnight in California.
    static func month(_ now: Date = Date()) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "en_US_POSIX"); f.timeZone = TimeZone(identifier: "America/Los_Angeles"); f.dateFormat = "yyyyMM"; return f.string(from: now)
    }
    var currency: String { lines.first?.currency ?? "USD" }
    private func these(_ now: Date) -> [Line] { let m = Self.month(now); return lines.filter { $0.month == m } }
    func used(_ now: Date = Date()) -> Double { these(now).reduce(0) { $0 + $1.used } }
    /// After every credit.
    func toPay(_ now: Date = Date()) -> Double { max(0, these(now).reduce(0) { $0 + $1.used + $1.credits }) }
    func charges(_ now: Date = Date()) -> Bool { toPay(now) >= (currency == "INR" ? 1 : 0.01) }
    /// The biggest first.
    func projects(_ now: Date = Date()) -> [(name: String, used: Double)] {
        Dictionary(grouping: these(now), by: \.project).map { ($0, $1.reduce(0) { $0 + $1.used }) }.filter { $0.1 >= 0.005 }.sorted { ($0.1, $1.0) > ($1.1, $0.0) }.map { (name: $0.0, used: $0.1) }
    }
    /// Trial credit used so far, nil in a currency the bill doesn't have.
    func creditUsed(_ code: String) -> Double? {
        code == "USD" ? -lines.reduce(0) { $0 + $1.promoUSD } : code == currency ? -lines.reduce(0) { $0 + $1.promo } : nil
    }

    /// Reads what `bq` prints, which can start with warnings. Nil when there is no answer in it, and a bill without lines when the export is still empty.
    static func parse(_ data: Data, now: Date = Date()) -> CloudBill? {
        guard let l = list(data) else { return nil }
        func n(_ v: Any?) -> Double { (v as? NSNumber)?.doubleValue ?? (v as? String).flatMap(Double.init) ?? 0 }
        let lines = l.compactMap { d -> Line? in
            guard let m = d["month"] as? String else { return nil }
            return Line(month: m, project: d["project"] as? String ?? "Other", currency: d["currency"] as? String ?? "USD", used: n(d["used"]), credits: n(d["credits"]), promo: n(d["promo"]), promoUSD: n(d["promoUSD"]))
        }
        return CloudBill(lines: lines, upTo: Date(timeIntervalSince1970: l.map { n($0["upto"]) }.max() ?? 0), readAt: now)
    }
    static func list(_ data: Data) -> [[String: Any]]? {
        for line in data.split(separator: 10).reversed() where line.first == UInt8(ascii: "[") { if let l = (try? JSONSerialization.jsonObject(with: line)) as? [[String: Any]] { return l } }
        return nil
    }

    static func query(_ from: String) -> String {
        """
        SELECT invoice.month AS month, IFNULL(project.name, 'Other') AS project, currency, SUM(cost) AS used,
          SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c), 0)) AS credits,
          SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c WHERE c.type = 'PROMOTION'), 0)) AS promo,
          SUM(IFNULL((SELECT SUM(c.amount) FROM UNNEST(credits) c WHERE c.type = 'PROMOTION'), 0) / IFNULL(NULLIF(currency_conversion_rate, 0), 1)) AS promoUSD,
          UNIX_SECONDS(MAX(export_time)) AS upto
        FROM \(from) GROUP BY month, project, currency ORDER BY month DESC, used DESC
        """
    }
}

extension Subscription {
    /// The entry that is the user's Google Cloud account.
    var isGoogleCloud: Bool { status != .cancelled && (" " + name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " ").contains(#/ (google cloud|gcp) /#) }
    /// "$300" in its name, plan or note.
    var credit: (amount: Double, currency: String)? {
        for t in [name, plan, note] { if let m = t.firstMatch(of: #/([$₹])\s?([0-9][0-9,]*)/#), let v = Double(m.2.replacing(",", with: "")), v > 0 { return (v, m.1 == "$" ? "USD" : "INR") } }
        return nil
    }
    /// The part of the credit that is used, from 0 to 1.
    func creditPart(_ b: CloudBill) -> Double? { credit.flatMap { c in b.creditUsed(c.currency).map { min(1, $0 / c.amount) } } }

    /// "$84 of $300 credit used, nothing to pay"
    func spending(_ b: CloudBill, now: Date = Date()) -> String {
        if b.charges(now) { return "\(cents(b.toPay(now), b.currency)) to pay so far this month" }
        if let c = credit, let u = b.creditUsed(c.currency) { return "\(money(u.rounded(), c.currency)) of \(money(c.amount, c.currency)) credit used, nothing to pay" }
        return "\(cents(b.used(now), b.currency)) used this month, nothing to pay"
    }
}
/// Without cents from 100 on.
func cents(_ v: Double, _ currency: String) -> String { money(v >= 100 ? v.rounded() : (v * 100).rounded() / 100, currency) }

/// When to speak up about the bill: at 50, 80 and 95% of the trial credit, and at the first real charge of a month.
enum BillAlert {
    static func due(_ t: Subscription, _ b: CloudBill, told: Set<String>, now: Date = Date()) -> (keys: Set<String>, title: String, text: String)? {
        let pay = "pay:" + CloudBill.month(now)
        if b.charges(now), !told.contains(pay) { return ([pay], "Google Cloud is charging you", t.spending(b, now: now)) }
        guard let part = t.creditPart(b), let c = t.credit, let step = [95, 80, 50].first(where: { part * 100 >= Double($0) }), !told.contains("credit:\(step)") else { return nil }
        return (Set([95, 80, 50].filter { $0 <= step }.map { "credit:\($0)" }), part >= 1 ? "The Google Cloud credit is used up" : "\(Int(part * 100))% of the Google Cloud credit is used", "\(money((b.creditUsed(c.currency) ?? 0).rounded(), c.currency)) of \(money(c.amount, c.currency))" + (t.trialEnds.map { ", and the trial ends \(shortDay($0, now: now))" } ?? ""))
    }
}

enum BillReader {
    enum Answer: Equatable { case bill(CloudBill), off, failed(String) }          // off: the export isn't turned on
    static let page = URL(string: "https://console.cloud.google.com/billing/export")!
    static let steps = ["On Google's page, under Standard usage cost, choose Edit settings", "Pick a project, create a dataset in the US or EU multi-region, and save", "Check again in a few hours. Older days can take up to five days to arrive"]

    /// Google's programs are slow and print warnings with the old Python that comes with macOS.
    private static func ask(_ name: String, _ a: [String], input: String = "") -> Tool.Result? {
        let python = ["/opt/homebrew/bin/python3", "/usr/local/bin/python3"].first { FileManager.default.isExecutableFile(atPath: $0) }
        return Tool.path(name).flatMap { Tool.run($0, a, input: Data(input.utf8), extra: python.map { ["CLOUDSDK_PYTHON": $0] } ?? [:], seconds: 60) }
    }
    private static func words(_ r: Tool.Result?) -> [String]? { r.flatMap { $0.status == 0 ? String(decoding: $0.out, as: UTF8.self).split(whereSeparator: \.isNewline).map(String.init) : nil } }

    /// Looks through the projects that are billed. "project:dataset.table"
    static func find() -> (table: String?, problem: String?) {
        guard Tool.path("gcloud") != nil, Tool.path("bq") != nil else { return (nil, "Needs Google's gcloud program on this Mac") }
        let r = ask("gcloud", ["billing", "accounts", "list", "--filter=open=true", "--format=value(name.basename())"])
        guard let accounts = words(r) else { return (nil, why(r)) }
        // Not being able to look isn't the same as finding nothing. A project that doesn't use BigQuery can't have the export.
        let lock = NSLock(); var problem: String?
        func failed(_ r: Tool.Result?) { let t = r.map { String(decoding: $0.out + $0.err, as: UTF8.self) } ?? ""; if !unused(t) { lock.lock(); problem = problem ?? why(r); lock.unlock() } }
        func names(_ a: [String], _ f: ([String: Any]) -> String?) -> [String] {
            let r = ask("bq", ["--headless", "--quiet", "--format=json"] + a)
            guard let r, r.status == 0 else { failed(r); return [] }
            return (CloudBill.list(r.out) ?? []).compactMap(f)
        }
        let projects = Array(Set(each(accounts) { a in
            let r = ask("gcloud", ["billing", "projects", "list", "--billing-account=" + a, "--format=value(projectId)"])
            return words(r) ?? { failed(r); return [] }()
        }))
        let sets = each(projects) { p -> [String] in
            names(["--project_id=" + p, "ls", "--max_results=200"]) { ($0["datasetReference"] as? [String: Any])?["datasetId"] as? String }.map { p + ":" + $0 }
        }
        let tables = each(sets) { s -> [String] in
            names(["ls", "--max_results=1000", s]) { ($0["tableReference"] as? [String: Any])?["tableId"] as? String }.map { s + "." + $0 }
        }
        let found = best(tables)
        return (found, found == nil ? problem : nil)
    }
    static func unused(_ text: String) -> Bool { text.contains("has not been used in project") || text.contains("it is disabled") || text.contains("API has not been enabled") }
    static func isGone(_ text: String) -> Bool { text.contains("Not found: Table") || text.contains("Not found: Dataset") || text.contains("Not found: Project") }
    /// The standard export, or else the detailed one.
    static func best(_ l: [String]) -> String? { l.sorted().first { $0.contains(".gcp_billing_export_v1_") } ?? l.sorted().first { $0.contains(".gcp_billing_export_resource_v1_") } }
    private static func each(_ l: [String], _ work: @escaping (String) -> [String]) -> [String] {
        let lock = NSLock(); var out: [String] = []
        DispatchQueue.concurrentPerform(iterations: l.count) { i in let r = work(l[i]); lock.lock(); out += r; lock.unlock() }
        return out
    }

    static func read(_ table: String) -> Answer {
        guard let m = table.wholeMatch(of: #/([A-Za-z0-9.:_-]+):([A-Za-z0-9_]+)\.([A-Za-z0-9_]+)/#) else { return .off }
        let r = ask("bq", ["--headless", "--quiet", "--format=json", "--project_id=" + m.1, "query", "--use_legacy_sql=false", "--maximum_bytes_billed=1000000000", "--max_rows=1000"], input: CloudBill.query("`\(m.1).\(m.2).\(m.3)`"))
        if let r, r.status == 0, let b = CloudBill.parse(r.out) { return .bill(b) }
        return r.map { isGone(String(decoding: $0.out + $0.err, as: UTF8.self)) } ?? false ? .off : .failed(why(r))
    }
    static func why(_ r: Tool.Result?) -> String {
        let t = r.map { String(decoding: $0.out + $0.err, as: UTF8.self).lowercased() } ?? ""
        if t.contains("reauth") || t.contains("auth login") || t.contains("credentials") || t.contains("invalid_grant") { return "Google's sign-in has run out. Run gcloud auth login" }
        return r?.timedOut ?? false ? "Google didn't answer in time" : t.contains("denied") || t.contains("permission") ? "This Google account can't read the bill" : "Google couldn't be asked"
    }
}
