import Foundation

/// Asks Claude Code one question. It gets no tools, so it can't open files or do anything, and answers in a fixed form.
enum Claude {
    struct Problem: Error, Equatable { var text: String; var isLimit: Bool { text == noUsage } }
    static let noUsage = "Claude has no usage left"

    static func arguments(_ schema: String, model: String? = nil, effort: String = "medium") -> [String] {
        ["-p", "--restricted", "--tools", "", "--permission-prompts", "none", "--strict-mcp-config", "--no-session-persistence", "--output-format", "json", "--json-schema", schema, "--effort", effort, "--settings", #"{"disableAllHooks":true}"#] + (model.map { ["--model", $0] } ?? [])
    }
    static func ask(_ prompt: String, schema: String, model: String? = nil, effort: String = "medium", seconds: Double = 420, started: @escaping (Process) -> Void = { _ in }) -> Result<[String: Any], Problem> {
        guard let c = Tool.path("claude") else { return .failure(.init(text: "Claude Code isn't installed")) }
        guard let r = Tool.run(c, arguments(schema, model: model, effort: effort), input: Data(prompt.utf8), seconds: seconds, started: started) else { return .failure(.init(text: "Claude Code couldn't be started")) }
        if let j = answer(r.out) { return .success(j) }
        return .failure(.init(text: r.timedOut ? "Claude took too long" : why(r)))
    }
    static func answer(_ d: Data) -> [String: Any]? { ((try? JSONSerialization.jsonObject(with: d)) as? [String: Any])?["structured_output"] as? [String: Any] }
    private static func why(_ r: Tool.Result) -> String {
        let t = (((try? JSONSerialization.jsonObject(with: r.out)) as? [String: Any])?["result"] as? String ?? String(decoding: r.err, as: UTF8.self)).lowercased()
        if t.contains("usage limit") || t.contains("hit your limit") || t.contains("limit reached") { return noUsage }
        if t.contains("not logged in") || t.contains("/login") || t.contains("401") { return "Claude Code isn't signed in" }
        return "Claude couldn't write it. Try again"
    }
}
