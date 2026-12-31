import Foundation

/// How a company ranks for engineers in India, by what it pays and by its name. Nobody publishes such a list, so one comes with the app, and what you choose goes first.
struct Tiers {
    struct Company: Equatable, Identifiable { var name: String, tier: Int, look: String; var id: String { name } }       // look: its careers page, when the search can't read it
    static var file = Bundle.main.resourceURL!.appendingPathComponent("jobs/tiers.csv")
    static let all = Tiers((try? String(contentsOf: file, encoding: .utf8)) ?? "")
    private(set) var companies: [Company] = []
    private var known: [String: Int] = [:]
    init(_ csv: String) {
        for r in csv.split(separator: "\n").dropFirst() {
            let f = r.split(separator: ",", omittingEmptySubsequences: false).map(String.init); guard f.count == 4, let t = Int(f[1]) else { continue }
            companies.append(Company(name: f[0], tier: t, look: f[3])); for n in [f[0]] + f[2].split(separator: ";").map(String.init) { known[Self.key(n)] = t }
        }
    }
    func of(_ company: String) -> Int? { known[Self.key(company)] }
    private static let endings: Set = ["inc", "llc", "ltd", "limited", "pvt", "private", "corp", "corporation", "co", "company", "plc", "gmbh", "technologies", "technology", "software", "labs", "group", "holdings", "platforms", "india", "com", "ai", "io"]
    /// Meta Platforms, Inc. is Meta, but Meta Infotech isn't.
    static func key(_ s: String) -> String {
        var w = s.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init); if w.count > 1, w[0] == "the" { w.removeFirst() }
        while w.count > 1, endings.contains(w.last!) { w.removeLast() }
        return w.joined()
    }
}
extension JobRules {
    func tier(_ company: String) -> Int? { let mine = tiers?[Tiers.key(company)]; return mine == 0 ? nil : mine ?? Tiers.all.of(company) }
    mutating func set(_ tier: Int?, for company: String) { var l = tiers ?? [:]; l[Tiers.key(company)] = tier == Tiers.all.of(company) ? nil : tier ?? 0; tiers = l.isEmpty ? nil : l }
}
