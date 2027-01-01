import Foundation

/// The logos of well-known services. They come with the app, so no website is asked about what is in the list.
enum Logos {
    struct Logo: Decodable { let names: [String], color: String, path: String }
    static let all = read(Bundle.main.url(forResource: "logos", withExtension: "json"))
    static func read(_ file: URL?) -> [String: Logo] { file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Logo].self, from: $0) } ?? [:] }

    /// The service that is named first in it, and the longest name of those: "Apple TV (amazon)" is Apple TV.
    static func find(_ name: String, in all: [String: Logo] = all) -> Logo? {
        func words(_ s: String) -> String { " " + s.lowercased().split { !$0.isLetter && !$0.isNumber }.joined(separator: " ") + " " }
        let text = words(name)
        var best: (at: Int, length: Int, logo: Logo)?
        for l in all.values { for n in l.names {
            let w = words(n)
            guard let r = text.range(of: w) else { continue }
            let at = text.distance(from: text.startIndex, to: r.lowerBound)
            if best.map({ (at, -w.count) < ($0.at, -$0.length) }) ?? true { best = (at, w.count, l) }
        } }
        return best?.logo
    }
    /// Stands in for a logo.
    static func letter(_ name: String) -> String { name.first { $0.isLetter || $0.isNumber }.map { $0.uppercased() } ?? "?" }

    /// Its own colour, as light as it has to be on a dark board. Black and gray ones turn white.
    static func shown(_ hex: String) -> [Double] {
        guard hex.count == 6, let n = Int(hex, radix: 16) else { return [1, 1, 1] }
        var c = [n >> 16, n >> 8 & 255, n & 255].map { Double($0) / 255 }
        func light() -> Double { zip(c, [0.2126, 0.7152, 0.0722]).map { v, k in k * (v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)) }.reduce(0, +) }
        if c.max()! - c.min()! < 0.12 { return light() > 0.5 ? c : [1, 1, 1] }
        while light() < 0.2 { c = c.map { $0 + (1 - $0) * 0.08 } }
        return c
    }
    static func picture(_ l: Logo, _ color: String? = nil) -> Data {
        let c = color ?? shown(l.color).map { String(format: "%02X", Int(($0 * 255).rounded())) }.joined()
        return Data("<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"96\" height=\"96\" viewBox=\"0 0 24 24\"><path fill=\"#\(c)\" d=\"\(l.path)\"/></svg>".utf8)
    }
}
