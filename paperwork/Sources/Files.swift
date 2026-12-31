import Foundation

/// The app's own folder. Everything in it is private and stays on this Mac.
enum Files {
    static var folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["PAPERWORK_HOME"] ?? home + "/Library/Application Support/Paperwork")
    static func url(_ name: String) -> URL { folder.appendingPathComponent(name) }

    static func read<T: Decodable>(_ name: String, _ type: T.Type) -> T? {
        guard let d = try? Data(contentsOf: url(name)) else { return nil }
        if let v = try? decoder.decode(T.self, from: d) { return v }
        // Keep a file that can't be read, so nothing is written over it.
        try? FileManager.default.moveItem(at: url(name), to: url((name as NSString).deletingPathExtension + " unreadable \(Int(Date().timeIntervalSince1970)).json"))
        return nil
    }
    @discardableResult static func write<T: Encodable>(_ name: String, _ v: T) -> Bool { (try? encoder.encode(v)).map { write(name, data: $0) } ?? false }
    @discardableResult static func write(_ name: String, data: Data) -> Bool {
        let fm = FileManager.default, to = url(name)
        try? fm.createDirectory(at: to.deletingLastPathComponent(), withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard (try? data.write(to: to, options: .atomic)) != nil else { return false }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: to.path)
        return true
    }
    static let encoder: JSONEncoder = { let e = JSONEncoder(); e.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]; e.dateEncodingStrategy = .iso8601; return e }()
    static let decoder: JSONDecoder = { let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d }()
}
