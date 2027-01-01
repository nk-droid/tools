import Foundation

/// A posting, as the search wrote it down.
struct Job: Codable, Identifiable, Equatable {
    var id: String, company: String, title: String, url: String
    var place = "", rank = 1, pay = "", posted: Day?, time: Date?, years: Int?, text = ""      // the time it was posted, from sites that say it
    enum CodingKeys: String, CodingKey { case id, company, title, url, place, rank = "place_rank", pay, posted, time, years = "min_years", text }

    init(id: String, company: String, title: String, url: String = "", place: String = "", rank: Int = 1, pay: String = "", posted: Day? = nil, time: Date? = nil, years: Int? = nil, text: String = "") {
        self.id = id; self.company = company; self.title = title; self.url = url; self.place = place; self.rank = rank; self.pay = pay; self.posted = posted; self.time = time; self.years = years; self.text = text
    }
    init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        func s(_ k: CodingKeys) -> String { (try? c.decodeIfPresent(String.self, forKey: k)) ?? "" }
        id = try c.decode(String.self, forKey: .id); url = s(.url); place = s(.place); pay = s(.pay); text = s(.text)
        rank = (try? c.decodeIfPresent(Int.self, forKey: .rank)) ?? 1; years = (try? c.decodeIfPresent(Int.self, forKey: .years)) ?? nil
        time = ((try? c.decodeIfPresent(Date.self, forKey: .time)) ?? nil) ?? Job.time(s(.posted)); posted = time.map { Day($0) } ?? Day(String(s(.posted).prefix(10)))       // the day here, not in Greenwich
        // Posts on Hacker News have everything in the title: Company | Role | Place | Pay.
        let p = s(.title).split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }, name = s(.company)
        (company, title) = p.count > 2 && p[0].lowercased() == name.lowercased() ? (p[0], p[1]) : (name, p.joined(separator: ", "))
        place = place.replacingOccurrences(of: " (check India is allowed)", with: "")
    }
    private static let clock = ISO8601DateFormatter()
    static func time(_ s: String) -> Date? { clock.date(from: s.replacing(#/\.\d+/#) { _ in "" }) }
    /// Posted in the last days, to the minute. Where only the day is known, yesterday is still within 24 hours.
    func isWithin(_ days: Int, _ now: Date = Date()) -> Bool { time.map { now.timeIntervalSince($0) <= Double(days) * 86400 } ?? posted.map { $0.days(to: Day(now)) <= days } ?? false }
    /// The remote ones and the newest first, and Bengaluru at the end. A few sites don't say when: those count as three weeks old.
    func order(_ now: Day = .today, tier: Int? = nil) -> [Int] { let a = posted.map { max(0, $0.days(to: now)) } ?? 21; return [rank == 0 ? 1 : 0, a / 7, -rank, tier ?? 9, a] }
    var form: String {
        if url.contains("jobs.ashbyhq.com/"), !url.hasSuffix("/application") { return url.components(separatedBy: "?")[0] + "/application" }
        if url.contains("jobs.lever.co/"), !url.hasSuffix("/apply") { return url.components(separatedBy: "?")[0] + "/apply" }
        if url.contains("apply.workable.com/"), !url.contains("/apply/") { return url.components(separatedBy: "?")[0].trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/apply/" }
        return url
    }
}

enum Stage: String, Codable { case open, skipped, applied, interview, offer, rejected, silent
    var name: String { switch self { case .open: return "Not applied"; case .skipped: return "Skipped"; case .applied: return "Applied"; case .interview: return "Interview"; case .offer: return "Offer"; case .rejected: return "Rejected"; case .silent: return "No reply" } }
}
/// Where a job is on the page.
enum Shelf: String, CaseIterable { case new = "New", ready = "To apply", applied = "Applied", talks = "Interviews", past = "Past" }

/// How a list is sorted. The first of each list is how it starts.
enum Order: String, CaseIterable {
    case best = "Best first", tier = "Tier 1 first", latest = "Latest change", next = "Next interview", followUp = "Next follow-up", answers = "Fewest to answer", newest = "Newest", pay = "Highest pay", years = "Fewest years asked", remote = "Remote first", company = "Company, A to Z"
    static func all(_ s: Shelf) -> [Order] {
        switch s {
        case .new: return [.best, .tier, .newest, .pay, .years, .remote, .company]
        case .ready: return [.best, .tier, .answers, .newest, .pay, .years, .remote, .company]
        case .applied: return [.latest, .followUp, .pay, .company]
        case .talks: return [.next, .latest, .pay, .company]
        case .past: return [.latest, .company]
        }
    }
}

/// How long ago a job was posted, in days.
enum Posted {
    static let all: [Int?] = [nil, 1, 3, 7, 30]
    static func name(_ n: Int?) -> String { n == nil ? "Any time" : n == 1 ? "Last 24 hours" : n == 7 ? "Last week" : n == 30 ? "Last month" : "Last \(n!) days" }
}

/// What Claude made of a posting.
struct Verdict: Codable, Equatable {
    enum Fit: String, Codable { case good, maybe, no }
    var fit = Fit.maybe, why = "", watch = "", pay = ""
}

struct Question: Codable, Equatable, Identifiable {
    enum Kind: String, Codable { case text, long, choice, many, file }
    var label: String, kind = Kind.text, options: [String] = [], required = false
    var id: String { plain(label) }
    init(_ label: String, _ kind: Kind = .text, options: [String] = [], required: Bool = false) { self.label = label; self.kind = kind; self.options = options; self.required = required }
}
func plain(_ s: String) -> String { String(s.lowercased().unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }) }

/// What is sent for one job. The experience, projects and skills come from the resumes word for word, only the headline, the summary, the letter and the answers are written.
struct Application: Codable, Equatable {
    var base = "", headline: [String] = [], summary = "", skills: [String] = [], lead: [String] = [], projects: [String] = []
    var letter = "", form = ""
    var questions: [Question] = [], answers: [String: String] = [:]     // by the question's id
    var hints: [String: String] = [:]
    var checks: [String] = []               // what to know before sending it
    var unproven: [String] = []             // what isn't in the resumes or the post
    var fine: [String]?                     // of those, what you said is right
    var folder = "", pdf = ""
    var made: Date?
}

struct Track: Codable, Equatable {
    var stage = Stage.open, verdict: Verdict?, application: Application?
    var applied: Day?, followUp: Day?, asked = 0, interview: Day?, changed: Day?
    var note = "", reason = "", closed = false, star: Bool?      // the star is for the ones you want most
    var job: Job?                           // kept, because a posting leaves the list when it is old
    var isEmpty: Bool { self == Track() }
}

struct JobRules: Codable, Equatable {
    var on = false, times: [Int]?, perDay = 3      // two times a day, as minutes after midnight
    var minimum: Int?, maxYears: Int?       // lakhs a year, and years of experience
    var roles = "", avoid: [String] = [], browser = ""
    var watch: [String] = []                // for the search: tell when these close
    var tiers: [String: Int]?               // yours, by the company's key, and 0 for none
    var searches: [Int] { get { let l = times ?? []; return l.count == 2 ? l : [18 * 60, 22 * 60] } set { times = newValue } }

    /// Why a job isn't worth reading, going by what is known without reading it.
    func outside(_ j: Job, _ v: Verdict? = nil) -> String? {
        if let m = maxYears, let y = j.years, y > m { return "Asks for \(y)+ years" }
        if let m = minimum, let p = Pay.lakhs(j.pay.isEmpty ? v?.pay ?? "" : j.pay), p < Double(m) { return "Pays up to \(Int(p.rounded())) LPA" }
        return nil
    }
    func avoids(_ company: String) -> Bool { let c = plain(company); return avoid.contains { !plain($0).isEmpty && c.contains(plain($0)) } }
}

/// The pay in a posting, which every site writes in another way.
enum Pay {
    // Rough on purpose: it only decides whether a job is far below what is wanted.
    private static let rates: [(String, Double)] = [("INR", 1), ("₹", 1), ("USD", 85), ("EUR", 95), ("€", 95), ("GBP", 110), ("£", 110), ("SGD", 65), ("CAD", 62), ("AUD", 56), ("$", 85)]
    private static func read(_ s: String) -> (low: Double, high: Double, unit: String, rate: Double)? {
        guard let (unit, rate) = rates.first(where: { s.contains($0.0) }) ?? (s.lowercased().contains("lpa") || s.lowercased().contains("lakh") ? ("INR", 1) : nil) else { return nil }
        let low = s.lowercased(), many: Double = low.contains("month") ? 12 : low.contains("hour") ? 1920 : low.contains("week") ? 52 : 1
        let lakhs = low.contains("lpa") || low.contains("lakh") || low.firstMatch(of: #/\d\s*l\b/#) != nil
        // "Rs 2000000 to 3000000 (20-30 LPA)" says it twice. The short one is hard to get wrong.
        if lakhs, low.contains(#/\d[\d,]{4,}/#), let m = low.firstMatch(of: #/(\d+(?:\.\d+)?)(?:\s*(?:-|–|to)\s*(\d+(?:\.\d+)?))?\s*(?:lpa|lakh)/#), let a = Double(m.1), a < 1000 { return (a * 100_000, max(a, m.2.flatMap { Double($0) } ?? a) * 100_000, unit, rate) }
        let l = low.matches(of: #/(\d[\d,]*(?:\.\d+)?)\s*([mk])?/#).compactMap { m -> Double? in Double(m.1.replacingOccurrences(of: ",", with: "")).map { $0 * (m.2 == "m" ? 1_000_000 : m.2 == "k" ? 1000 : lakhs && $0 < 1000 ? 100_000 : 1) } }.filter { $0 >= 5 }.prefix(2)
        guard let a = l.first else { return nil }
        let b = l.count > 1 && l.last! >= a ? l.last! : a
        return (a * many, b * many, unit, rate)
    }
    /// The most it pays, in lakhs of rupees a year.
    static func lakhs(_ s: String) -> Double? { read(s).map { $0.high * $0.rate / 100_000 } }
    /// ₹20 to 30 LPA, or $50,000 a year.
    static func short(_ s: String) -> String {
        guard let (a, b, unit, rate) = read(s) else { return s.count < 30 ? s : "" }
        if rate == 1 { func n(_ x: Double) -> String { let v = x / 100_000; return v == v.rounded() ? "\(Int(v))" : String(format: "%.1f", v) }; return a == b ? "₹\(n(a)) LPA" : "₹\(n(a)) to \(n(b)) LPA" }
        let sign = ["USD": "$", "EUR": "€", "GBP": "£"][unit] ?? (unit.count == 1 ? unit : unit + " "); func n(_ x: Double) -> String { x >= 1000 ? "\(Int((x / 1000).rounded()))k" : "\(Int(x))" }
        return (a == b ? sign + n(a) : "\(sign)\(n(a)) to \(n(b))") + " a year"
    }
}

/// Finds a posting again from the address of its form.
enum Link {
    private static let numbers = [#/(?:gh_jid=|[?&]token=|greenhouse\.io/[^?]*/jobs/)(\d{5,})/#, #/(?:ashbyhq\.com|lever\.co)/[^/?#]+/([0-9a-f-]{36})/#, #/workable\.com/(?:[\w-]+/)?j/(\w+)/#,
                                  #/myworkdayjobs\.com/.*/job/(?:[^/?#]+/)?([^/?#]+_[^/?#]+)/#, #/ats\.rippling\.com/.*/jobs/([0-9a-f-]{36})/#, #/apple\.com/[\w-]+/details/([\d-]+)/#, #/amazon\.jobs/(?:[\w-]+/)?jobs/(\d+)/#, #/careers/applications/jobs/results/(\d{6,})/#,
                                  #/careers/details/(\d+)/#, #/(?:/careers|oraclecloud\.com/.*|hcmUI/.*)/job/(\d+)/#, #/^https://jobs\.[^/]+/(?:[\w-]+/)?job/[^/]+/[^/]+/\d+/(\d+)/#]
    static func number(_ url: String) -> String? { numbers.lazy.compactMap { url.firstMatch(of: $0).map { String($0.1) } }.first }
    static func same(_ url: String, _ j: Job, form: String = "") -> Bool {
        guard let n = number(url) else { return !url.isEmpty && [j.url, form].contains { !$0.isEmpty && bare($0) == bare(url) } }
        return j.id.hasSuffix(":" + n) || number(j.url) == n || number(form) == n
    }
    private static func bare(_ u: String) -> String { u.components(separatedBy: "?")[0].replacing(#/(/apply|/application)?/?$/#) { _ in "" } }
    static func host(_ u: String) -> String { let h = URL(string: u)?.host() ?? ""; return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h }
    /// These don't allow programs to act for someone. Text is copied by hand there.
    static let byHand = ["linkedin.com", "naukri.com", "cutshort.io", "instahyre.com", "hirist.tech", "hirist.com", "iimjobs.com", "foundit.in", "wellfound.com"]
    static func isByHand(_ u: String) -> Bool { let h = host(u); return byHand.contains { h == $0 || h.hasSuffix("." + $0) } }
}

// MARK: Answers for forms

struct About: Codable, Equatable {
    struct Standard: Codable, Equatable, Identifiable { var id = UUID(), question = "", answer = "" }
    var first = "", last = "", email = "", phone = "", city = "", country = "", linkedin = "", github = "", website = ""
    var answers: [Standard] = []

    /// From the top of a resume.
    static func read(_ tex: String) -> About {
        var a = About(), t = tex
        if let r = t.range(of: "\\begin{center}"), let e = t.range(of: "\\end{center}") { t = String(t[r.upperBound..<e.lowerBound]) }
        let n = (t.firstMatch(of: #/\\textbf\{([^}]+)\}/#).map { String($0.1) } ?? "").capitalized.split(separator: " ").map(String.init)
        a.first = n.first ?? ""; a.last = n.dropFirst().joined(separator: " ")
        a.email = t.firstMatch(of: #/mailto:([^}]+)\}/#).map { String($0.1) } ?? ""; a.phone = t.firstMatch(of: #/\+\d[\d ]{8,}\d/#).map { String($0.output) } ?? ""
        if let m = t.firstMatch(of: #/\\small ([A-Z][\w ]+), ([A-Z][\w ]+?) (?:\$|\\)/#) { a.city = String(m.1); a.country = String(m.2) }
        for m in t.matches(of: #/\\href\{(https?:[^}]+)\}/#) { let u = String(m.1); if u.contains("linkedin.com") { a.linkedin = u } else if u.contains("github.com") { a.github = u } else if a.website.isEmpty { a.website = u } }
        return a
    }
}

enum Answers {
    enum Found: Equatable { case value(String, String), you(String), new }          // the answer and where it is from, or why it's left

    private static let sensitive = try! Regex("(?i)\\b(gender|sex|race|racial|ethnic\\w*|veteran|disab\\w*|pronouns?|sexual|orientation|religion|caste|marital|date of birth|age|hispanic|latin[oax]|transgender|sanction\\w*|export control\\w*)\\b")
    static func isSensitive(_ q: String) -> Bool { q.firstMatch(of: sensitive) != nil }
    /// Agreeing to something is never done for you.
    static func isConsent(_ q: String) -> Bool { q.firstMatch(of: #/(?i)\b(i (agree|consent|acknowledge|certify|confirm|understand|have read)|privacy (policy|notice)|terms (of|and)|consent)\b/#) != nil }

    enum Kind: String { case notice = "Notice", nowPay = "Current pay", wantedPay = "Expected pay", authorised, sponsor, both, travel, relocate }
    private static let asksFor: [(Kind, String)] = [
        (.nowPay, "(current|present|existing) .{0,16}(salary|ctc|compensation|pay)\\b"),
        (.wantedPay, "(expected|desired|target) .{0,16}(salary|ctc|compensation|pay)\\b|(salary|compensation|pay|ctc) (expectation|requirement)|expectations? .{0,20}(salary|compensation|pay)"),
        (.notice, "notice period|how soon (can|could|are|would)|(able|ready|available) to (start|join)|earliest .{0,12}start|when (can|could) you (start|join)")]
    /// "Current and expected CTC?" is two of them.
    static func several(_ q: String) -> [Kind] { let l = q.lowercased(); return asksFor.filter { l.range(of: $0.1, options: .regularExpression) != nil }.map(\.0) }
    static func kind(_ q: String) -> Kind? {
        let l = q.lowercased()
        func has(_ r: String) -> Bool { l.range(of: r, options: .regularExpression) != nil }
        if let k = several(q).first { return k }
        // "Yes" to being allowed and "yes" to needing a visa mean the opposite, so a question that mixes them is left.
        let allowed = has("authori[sz]ed|right to work|legally|eligible to work|work permit"), needs = has("sponsor|(require|need)\\w*\\b.{0,60}\\b(visa|permit)")
        if has("without\\b.{0,40}(sponsor|visa|permit)") || allowed && !needs { return .authorised }
        if needs { return allowed ? .both : .sponsor }
        if has("relocat") { return .relocate }
        if has("willing to travel|able to travel|comfortable .{0,16}travel|travel .{0,20}(customers|required|%)") { return .travel }
        return nil
    }
    /// Whether a question about working somewhere is about India, or about where you are.
    private static func isHere(_ q: String, _ a: About) -> Bool {
        let l = q.lowercased()
        return (!a.country.isEmpty && l.contains(a.country.lowercased())) || l.range(of: "current (location|country)|(where|in which) you (currently )?(live|reside|are (currently )?(based|located|living|residing))", options: .regularExpression) != nil
    }

    static func find(_ q: Question, _ a: About, _ app: Application? = nil) -> Found {
        let l = q.label.lowercased()
        if let v = app?.answers[q.id], !v.isEmpty { return .value(v, "answered here") }
        if let s = a.answers.first(where: { plain($0.question) == q.id && !$0.answer.isEmpty }) { return fit(s.answer, q, "your standard answers") }
        if isSensitive(q.label) { return .you("Only you answer this one") }
        if isConsent(q.label), q.kind != .text { return .you("Read it and tick it yourself") }
        if q.kind == .file { return l.contains("cover") || l.contains("letter") ? .value("letter", "file") : l.firstMatch(of: #/resume|cv\b|résumé/#) != nil ? .value("resume", "file") : .new }
        if l.firstMatch(of: #/cover letter/#) != nil, q.kind == .long, let t = app?.letter, !t.isEmpty { return .value(t, "the letter") }
        if let v = contact(l, a) { return v.isEmpty ? .new : fit(v, q, "your details") }
        if let k = kind(q.label) {
            func standard(_ k: Kind) -> String? { a.answers.first { kind($0.question) == k && !$0.answer.isEmpty }?.answer }
            let l = several(q.label)
            if l.count > 1, q.options.isEmpty { let a = l.compactMap { k in standard(k).map { "\(k.rawValue): \($0)" } }; return a.count == l.count ? .value(a.joined(separator: ", "), "your standard answers") : .new }
            if k == .both || l.count > 1 { return .you("It asks two things at once") }
            // Being allowed to work in one country says nothing about another.
            if k == .authorised || k == .sponsor {
                guard isHere(q.label, a) else { return .you("About another country, or it doesn't say which") }
                if !q.options.isEmpty, let w = standard(k)?.split(whereSeparator: { !$0.isLetter }).first, ["yes", "no"].contains(w.lowercased()) { return fit(String(w), q, "your standard answers") }
                if k == .sponsor, standard(.sponsor) == nil { return standard(.authorised)?.lowercased().hasPrefix("yes") == true ? fit("No", q, "your standard answers") : .new }
            }
            if let v = standard(k) { return fit(v, q, "your standard answers") }
        }
        return .new
    }
    private static func contact(_ l: String, _ a: About) -> String? {
        func has(_ r: String) -> Bool { l.range(of: r, options: .regularExpression) != nil }
        guard l.count < 80 else { return nil }
        if !has("\\b(hear|heard|find|found|experience|describe|used?|using|how|why|familiar|actions|copilot)\\b") { if has("linked ?in") { return a.linkedin }; if has("\\bgit ?hub\\b") { return a.github } }
        // About someone or something else.
        guard l.count < 60, !has("\\brefer|employer|compan|manager|school|universit|college|emergency|recruiter|someone") else { return nil }
        if has("\\b(first|given) name") { return a.first }
        if has("\\b(last|family) name|surname") { return a.last }
        if has("^(your |legal )?name( \\(.*\\))?$|full (legal )?name") { return (a.first + " " + a.last).trimmingCharacters(in: .whitespaces) }
        if has("preferred name") { return a.first }
        if has("e-?mail") { return a.email }
        if has("\\b(phone|mobile|contact number|telephone)\\b") { return a.phone }
        if has("^(personal |your )?(website|portfolio)|portfolio (url|link)|website (url|link)|personal (site|website)") { return a.website }
        if has("^(what is your )?(current |your )?country( of residence)?\\??$|which country (do you|are you) (currently )?(live|based|located|reside)") { return a.country }
        if has("^(current |your )?city( and country)?$") { return l.contains("country") ? "\(a.city), \(a.country)" : a.city }
        if has("^(what is |what's )?(your )?(current )?location( \\(.*\\))?\\??$|where are you (currently )?(based|located|living)") { return a.city.isEmpty ? "" : "\(a.city), \(a.country)" }
        return nil
    }
    /// For a choice, the option that says the same. Without a clear one it is left.
    static func fit(_ v: String, _ q: Question, _ from: String) -> Found {
        guard q.kind == .choice || q.kind == .many, !q.options.isEmpty else { return .value(v, from) }
        if let o = q.options.first(where: { plain($0) == plain(v) }) { return .value(o, from) }
        // "Yes, within India" isn't the same as "Yes".
        if ["yes", "no"].contains(plain(v)), let o = option(v, q.options) { return .value(o, from) }
        if from == "your details" { let l = q.options.filter { $0.lowercased().hasPrefix(v.lowercased() + " ") }; if l.count == 1 { return .value(l[0], from) } }     // India +91
        return .you("Your usual answer is \"\(v.count > 60 ? v.prefix(58) + "…" : v[...])\"")
    }
    static func option(_ v: String, _ all: [String]) -> String? {
        if let o = all.first(where: { plain($0) == plain(v) }) { return o }
        guard let w = v.lowercased().split(whereSeparator: { !$0.isLetter }).first, ["yes", "no"].contains(w) else { return nil }
        let l = all.filter { $0.lowercased().split(whereSeparator: { !$0.isLetter }).first == w }
        return l.count == 1 ? l[0] : nil
    }
}

// MARK: What was made up

enum Claims {
    static func numbers(_ s: String) -> [String] { s.replacing(#/https?:\/\/\S+/#) { _ in "" }.matches(of: #/\d+(?:[.,]\d+)*/#).map { String($0.output).replacingOccurrences(of: ",", with: "") } }
    // Only used to notice a claim, so the common ones are enough.
    private static let tools = "PyTorch TensorFlow Keras JAX Spark Hadoop Databricks Snowflake dbt Airflow Dagster Prefect Kafka Flink Kinesis AWS Azure SageMaker Bedrock Vertex GCP Terraform Ansible Pulumi Helm Kubernetes Docker Golang Rust Scala Kotlin Swift Java Ruby Rails PHP Laravel Elixir C++ C# .NET Django Flask FastAPI Spring NestJS Node.js Next.js React Angular Vue Svelte GraphQL gRPC RabbitMQ Celery Redis MongoDB Cassandra DynamoDB Elasticsearch OpenSearch Pinecone Weaviate Qdrant Milvus ChromaDB FAISS pgvector PostgreSQL MySQL BigQuery Redshift ClickHouse Neo4j LangChain LangGraph LlamaIndex CrewAI AutoGen DSPy Haystack vLLM TensorRT Triton CUDA Ray MLflow Kubeflow Langfuse LangSmith Datadog Splunk Prometheus Grafana OpenTelemetry Salesforce ServiceNow Tableau Looker TypeScript JavaScript Python SQL Semgrep Playwright Selenium Cypress Pytest".split(separator: " ").map(String.init)
    private static func has(_ tool: String, _ text: String) -> Bool {
        var from = text.startIndex
        while let r = text.range(of: tool, options: .caseInsensitive, range: from..<text.endIndex) {
            let a = r.lowerBound == text.startIndex ? " " : text[text.index(before: r.lowerBound)], b = r.upperBound == text.endIndex ? " " : text[r.upperBound]
            if !a.isLetter, !b.isLetter, !b.isNumber { return true }
            from = r.upperBound
        }
        return false
    }
    /// "I haven't used Kafka" claims nothing.
    private static func denies(_ s: String) -> Bool { s.contains(#/(?i)\b(not|never|cannot|no (experience|work|production))\b(?! (only|just|merely))|n['’]t\b/#) && !s.contains(#/(?i)\b(but|although|though|however)\b/#) }
    /// Numbers and tools that are in the words, but not where they should come from.
    static func unproven(_ words: String, mine: String, post: String) -> [String] {
        let known = Set(numbers(mine) + numbers(post)); var seen = Set<String>()
        let said = words.replacing(#/[.!?;]\s+|\n/#) { _ in "\u{1}" }.components(separatedBy: "\u{1}").filter { !denies($0) }.joined(separator: "\n")
        return numbers(words).filter { !known.contains($0) && seen.insert($0).inserted } + tools.filter { has($0, said) && !has($0, mine) }
    }
}

// MARK: A post in parts

enum Post {
    struct Part: Equatable, Identifiable { var kind: String, lines: [String]; var id: String { kind } }
    static let names = ["do": "What you would do", "ask": "What they ask for", "nice": "Nice to have", "offer": "What they offer", "role": "The role", "about": "About them", "small": "Small print"]
    // The first that fits wins, so "Preferred qualifications" is nice to have and not asked for.
    private static let kinds: [(String, Regex<AnyRegexOutput>)] = [
        ("small", #"equal (employment )?opportunit|accommodation|privacy|disclaimer|e-?verify|fraud|\bscams?\b|how to apply|to apply|hiring process|interview process|recruitment process|next steps|originally posted|note to|submit your|application (instructions|deadline)|apply now|\beeo\b|agenc(y|ies)|diversity|inclusion|belong"#),
        ("nice", #"preferred|nice[- ]to|bonus|good[- ]to[- ]have|desir(ed|able)|\bplus(es)?\b|stand out|extra credit|even better"#),
        ("offer", #"benefits?|perks|(we|we.ll) offer|what.?s in it|you.?ll (get|receive|enjoy)|why (join|us|work|you.?ll love|choose)|compensation|salary|\bpay\b|our offer|what we (provide|give)|life at|rewards"#),
        ("ask", #"requirements?|qualifications?|skill ?sets?|\bskills\b|must[- ]haves?|who you are|about you|you (have|bring|need)|you.?ll (bring|need)|look(ing)? for|you.?re (a|an) |your (profile|background)|ideal candidate|experience|\bfit\b|you should|expertise|what it takes|tech(nology|nical)? stack|eligib"#),
        ("do", #"responsibilit|you.?ll (do|be|work|own|build|drive|lead)|you will|dut(y|ies)|day[- ]to[- ]day|key (tasks|areas|accountabilit)|what you do|how you.?ll|your impact|success"#),
        ("role", #"(the|this|your|our) (role|job|position|opportunity|mission)\b|(job|role|position) (description|summary|purpose|overview)|scope|overview"#),
        ("about", #"about|who we are|our (company|mission|story|values|team|culture|vision|product)|the (company|team)|company|how we work"#)
    ].map { ($0.0, try! Regex("(?i)" + $0.1)) }
    private static func kind(_ h: String) -> String? { kinds.first { h.firstMatch(of: $0.1) != nil }?.0 }

    /// "# " starts a heading and "• " an item of a list, as the search leaves them.
    static func parts(_ text: String) -> [Part] {
        let lines = text.replacingOccurrences(of: " \u{B7} ", with: ", ").components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let marked = lines.filter { $0.hasPrefix("# ") }.count > 1
        var found: [String: [String]] = [:], now = "about"
        for l in lines {
            let item = l.firstMatch(of: #/^[•*●▪◦–\-\u{B7}]\s*(.+)/#).map { String($0.1) }
            var head = l.hasPrefix("# ") ? String(l.dropFirst(2)) : nil
            // Some posts have no real headings, so a short line that reads like one counts.
            if head == nil, item == nil, l.count < 60, !".!;,".contains(l.last!), l.hasSuffix(":") || (!marked && l.split(separator: " ").count < 7 && kind(l) != nil) { head = l }
            if let h = head?.trimmingCharacters(in: CharacterSet(charactersIn: ": ")) {
                if h.count < 90, let k = kind(h) { now = k; if !(found[k] ?? []).isEmpty { found[k]!.append("# " + h) } } else { found[now, default: []].append("# " + h) }
            } else { found[now, default: []] += item.map { ["• " + $0] } ?? sentences(l) }
        }
        if found["do"] == nil, let r = found.removeValue(forKey: "role") { found["do"] = r }
        return ["do", "ask", "nice", "offer", "role", "about", "small"].compactMap { k in
            guard var l = found[k] else { return nil }
            l = l.indices.filter { i in !(l[i].hasPrefix("# ") && (i + 1 == l.count || l[i + 1].hasPrefix("# "))) }.map { l[$0] }
            if ["do", "ask", "role"].contains(k), l.first?.hasPrefix("# ") == true { l.removeFirst() }
            return l.isEmpty ? nil : Part(kind: k, lines: l)
        }
    }
    private static func sentences(_ l: String) -> [String] {
        guard l.count >= 170 else { return [l] }
        var out: [String] = [], from = l.startIndex
        for m in l.matches(of: #/[a-z\d)][.!?]\s+(?=[A-Z])/#) { out.append(l[from..<m.range.upperBound].trimmingCharacters(in: .whitespaces)); from = m.range.upperBound }
        return out + [String(l[from...])]
    }
}
