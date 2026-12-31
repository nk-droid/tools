import Foundation

/// Runs another program and waits for it. What goes in and comes out passes through files, so a lot of it can't block either side.
enum Tool {
    struct Result { var status: Int32, out: Data, err: Data, timedOut: Bool }

    static func path(_ name: String) -> String? {
        ["\(home)/.local/bin/", "/opt/homebrew/bin/", "/usr/local/bin/", "\(home)/google-cloud-sdk/bin/", "/usr/bin/"].map { $0 + name }.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    /// `started` gets the process, so it can be stopped. Nil when it couldn't start.
    static func run(_ path: String, _ arguments: [String], input: Data = Data(), folder: String? = nil, extra: [String: String] = [:], seconds: Double, started: (Process) -> Void = { _ in }) -> Result? {
        let fm = FileManager.default, tmp = fm.temporaryDirectory.appendingPathComponent("paperwork-" + UUID().uuidString)
        guard (try? fm.createDirectory(at: tmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])) != nil else { return nil }
        defer { try? fm.removeItem(at: tmp) }
        let files = ["in", "out", "err"].map { tmp.appendingPathComponent($0) }
        for (i, f) in files.enumerated() { fm.createFile(atPath: f.path, contents: i == 0 ? input : nil, attributes: [.posixPermissions: 0o600]) }
        guard let i = try? FileHandle(forReadingFrom: files[0]), let o = try? FileHandle(forWritingTo: files[1]), let e = try? FileHandle(forWritingTo: files[2]) else { return nil }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: path); p.arguments = arguments
        p.currentDirectoryURL = folder.map { URL(fileURLWithPath: $0) } ?? tmp
        var env = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("CLAUDE") && !$0.key.hasPrefix("ANTHROPIC") && !$0.key.hasPrefix("GIT_") }
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        p.environment = env.merging(extra) { $1 }
        p.standardInput = i; p.standardOutput = o; p.standardError = e
        guard (try? p.run()) != nil else { return nil }
        started(p)
        var late = false
        let stop = DispatchWorkItem { if p.isRunning { late = true; p.terminate() } }
        DispatchQueue.global().asyncAfter(deadline: .now() + seconds, execute: stop)
        p.waitUntilExit(); stop.cancel()
        for h in [i, o, e] { try? h.close() }
        return Result(status: p.terminationStatus, out: (try? Data(contentsOf: files[1])) ?? Data(), err: (try? Data(contentsOf: files[2])) ?? Data(), timedOut: late)
    }
}
