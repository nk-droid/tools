import Foundation

/// What a subscription is for.
enum Category: String, CaseIterable {
    case tech = "Tech", entertainment = "Entertainment", productivity = "Productivity", learning = "Learning", health = "Health", other = "Other"

    var icon: String {
        switch self {
        case .tech: return "chevron.left.forwardslash.chevron.right"
        case .entertainment: return "play.rectangle"
        case .productivity: return "checklist"
        case .learning: return "book"
        case .health: return "heart"
        case .other: return "square.grid.2x2"
        }
    }

    init?(typed: String) {
        guard let c = Self.allCases.first(where: { $0.rawValue.lowercased() == typed.lowercased() }) else { return nil }
        self = c
    }

    /// Names that say it by themselves, as whole words. The first category that has one wins.
    private static let known: [(Category, [String])] = [
        (.tech, ["github", "gitlab", "copilot", "vercel", "netlify", "cloudflare", "google cloud", "gcp", "aws", "azure", "digitalocean", "hetzner", "heroku", "render", "railway", "supabase", "firebase", "mongodb", "neon", "redis",
                 "docker", "tailscale", "ngrok", "sentry", "datadog", "postman", "twilio", "stripe", "sendgrid", "resend", "expo", "apple developer", "jetbrains", "cursor", "windsurf", "replit", "figma", "lovable", "claude", "anthropic",
                 "chatgpt", "openai", "gemini", "google ai", "codex", "ollama", "groq", "hugging face", "elevenlabs", "deepgram", "pinecone", "langsmith", "namecheap", "godaddy", "domain", "hosting", "api"]),
        (.learning, ["coursera", "udemy", "duolingo", "skillshare", "brilliant", "leetcode", "linkedin learning", "masterclass", "datacamp", "pluralsight", "educative", "medium", "scaler", "unacademy", "chegg"]),
        (.entertainment, ["netflix", "prime", "prime video", "hotstar", "jiohotstar", "disney", "spotify", "youtube", "apple tv", "apple music", "apple arcade", "sony liv", "sonyliv", "zee5", "hulu", "hbo", "crunchyroll", "audible", "kindle",
                          "playstation", "ps plus", "xbox", "nintendo", "steam", "twitch", "gaana", "jiosaavn", "mubi", "music"]),
        (.productivity, ["notion", "slack", "zoom", "google one", "google workspace", "icloud", "dropbox", "microsoft 365", "office 365", "1password", "bitwarden", "grammarly", "todoist", "evernote", "obsidian", "canva", "adobe", "linear",
                         "airtable", "calendly", "superhuman", "raycast", "loom", "proton", "nordvpn"]),
        (.health, ["gym", "fitness", "cult", "cultfit", "headspace", "calm", "strava", "healthify", "healthifyme", "myfitnesspal", "whoop", "fitbit"])]

    static func guess(_ name: String) -> Category? {
        let words = " " + name.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " "
        return known.first { $0.1.contains { words.contains(" \($0) ") } }?.0
    }
}

/// Projects as they are typed: "LastCall, VoxBridge".
enum ProjectNames {
    static func list(_ s: String) -> [String] {
        var out: [String] = []
        for p in s.split(whereSeparator: { ",;\n".contains($0) }).map({ $0.trimmingCharacters(in: .whitespaces) }) where !p.isEmpty && !has(out, p) { out.append(p) }
        return out
    }
    private static func has(_ l: [String], _ p: String) -> Bool { l.contains { $0.caseInsensitiveCompare(p) == .orderedSame } }

    /// The word someone is in the middle of.
    private static func started(_ s: String) -> String { (s.split(separator: ",", omittingEmptySubsequences: false).last ?? "").trimmingCharacters(in: .whitespaces) }
    /// Known projects that aren't in it yet, or the ones that fit what is being typed.
    static func suggestions(_ s: String, from known: [String]) -> [String] {
        let word = started(s).lowercased(), there = list(s)
        guard !word.isEmpty, !has(known, word) else { return known.filter { !has(there, $0) } }
        return known.filter { $0.lowercased().hasPrefix(word) }
    }
    /// With one of them added. It takes the place of a word that was only started.
    static func adding(_ p: String, to s: String) -> String {
        var l = list(s)
        let word = started(s)
        if !word.isEmpty, word.count < p.count, p.lowercased().hasPrefix(word.lowercased()), l.last == word { l.removeLast() }
        if !has(l, p) { l.append(p) }
        return l.joined(separator: ", ")
    }
    /// "LastCall, VoxBridge and 2 more"
    static func short(_ l: [String]) -> String { l.prefix(2).joined(separator: ", ") + (l.count > 2 ? " and \(l.count - 2) more" : "") }
}
