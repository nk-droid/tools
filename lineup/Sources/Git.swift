import CryptoKit
import Foundation

/// How a repository looked at one moment, to tell afterwards what a task changed.
struct GitState: Codable, Equatable {
    var head: String?                    // nil before the first commit
    var tips: [String]                   // where the branches were
    var dirty: [String: String]          // files with changes, and a mark that changes with their content

    private static func git(_ folder: String, _ arguments: [String]) -> String? {
        Tools.output("/usr/bin/git", ["--no-optional-locks", "-c", "core.quotepath=off", "-c", "core.fsmonitor=false"] + arguments, in: folder, timeout: 30)
    }
    private static func words(_ s: String?) -> [String] { (s ?? "").split(whereSeparator: \.isNewline).map(String.init) }

    /// Nil if the folder isn't in a git repository.
    static func now(_ folder: String) -> GitState? {
        guard let root = words(git(folder, ["rev-parse", "--show-toplevel"])).first, let list = git(folder, ["status", "--porcelain=v1", "-z", "-uall"]) else { return nil }
        var dirty: [String: String] = [:]
        var parts = list.split(separator: "\0").map(String.init)[...]
        while let p = parts.popFirst() {
            guard p.count > 3 else { continue }
            let path = String(p.dropFirst(3))
            dirty[path] = dirty.count < 2000 ? mark("\(root)/\(path)") : "many"
            if p.hasPrefix("R") || p.hasPrefix("C"), let from = parts.popFirst(), p.hasPrefix("R") { dirty[from] = mark("\(root)/\(from)") }
        }
        return GitState(head: words(git(folder, ["rev-parse", "--verify", "-q", "HEAD"])).first,
                        tips: words(git(folder, ["for-each-ref", "refs/heads", "--format=%(objectname)"])), dirty: dirty)
    }

    private static func mark(_ path: String) -> String {
        guard let a = try? fm.attributesOfItem(atPath: path) else { return "gone" }
        let size = (a[.size] as? NSNumber)?.intValue ?? 0
        if a[.type] as? FileAttributeType == .typeRegular, size < 1 << 20, let d = fm.contents(atPath: path) { return SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
        return "\(size) \((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0)"
    }

    /// The files that changed since, committed or not, and how many commits were made. Changes that were there before don't count.
    static func changes(since before: GitState, start: Date, in folder: String) -> (files: [String], commits: Int)? {
        guard let after = now(folder) else { return nil }
        var files = Set(after.dirty.filter { before.dirty[$0.key] != $0.value }.keys)
        let root = words(git(folder, ["rev-parse", "--show-toplevel"])).first ?? folder
        // A change from before that is gone now was committed or taken back.
        for (path, was) in before.dirty where after.dirty[path] == nil && mark("\(root)/\(path)") != was { files.insert(path) }
        if after.head != before.head, let head = after.head {
            let empty = "4b825dc642cb6eb9a060e54bf8d69288fbee4904"        // git's name for no files at all
            let list = git(folder, ["diff", "--name-only", "--no-renames", "-z", before.head ?? empty, head]) ?? ""
            for p in list.split(separator: "\0").map(String.init) where before.dirty[p] == nil { files.insert(p) }
        }
        let old = Set(before.tips + [before.head].compactMap { $0 })
        var commits = 0
        if after.head != nil {
            let r = git(folder, ["rev-list", "--count", "--since=\(Int(start.timeIntervalSince1970))", "HEAD", "--branches"] + (old.isEmpty ? [] : ["--not"] + old.sorted()))
            commits = r.flatMap { Int($0.trimmingCharacters(in: .whitespacesAndNewlines)) } ?? 0
        }
        return (files.sorted(), commits)
    }
}
