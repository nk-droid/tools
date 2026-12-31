import AppKit
import PDFKit

/// Reads an invoice that was made by hand, by where the words are on the page.
struct OldInvoice {
    var invoice: Invoice, details: Details, total: Double
    var warnings: [String] = []

    private struct Letter { var c: String, x: Double, y: Double }
    private struct Line { var y: Double, letters: [Letter]
        func text(_ from: Double = 0, _ to: Double = 1000) -> String {
            letters.filter { $0.x >= from && $0.x < to }.map(\.c).joined().split(separator: " ").joined(separator: " ")
        }
    }

    static func read(_ path: String) -> OldInvoice? { PDFDocument(url: URL(fileURLWithPath: path)).flatMap(read) }
    static func read(_ doc: PDFDocument) -> OldInvoice? {
        guard let page = doc.page(at: 0), let all = page.string as NSString? else { return nil }
        let H = page.bounds(for: .mediaBox).height, k = 841.9 / H
        var letters: [Letter] = []
        var n = 0           // places are counted without the line breaks
        for i in 0..<all.length {
            let c = all.substring(with: NSRange(location: i, length: 1))
            if c == "\n" || c == "\r" { continue }
            let b = page.characterBounds(at: n); n += 1
            // The place of a space isn't always right, so it stays with the letter before it.
            if c == " " || c == "\u{a0}" { if let l = letters.last { letters.append(Letter(c: " ", x: l.x + 0.01, y: l.y)) } }
            else if b.width > 0 { letters.append(Letter(c: c, x: b.minX * k, y: (H - b.midY) * k)) }
        }
        var lines: [Line] = []
        for l in letters.sorted(by: { $0.y < $1.y }) {
            if let n = lines.indices.last, l.y - lines[n].y < 5.4 { lines[n].letters.append(l) } else { lines.append(Line(y: l.y, letters: [l])) }
        }
        for i in lines.indices { lines[i].letters.sort { $0.x < $1.x } }
        func at(_ word: String, after y: Double = 0) -> Line? { lines.first { $0.y > y && $0.text().replacingOccurrences(of: " ", with: "").contains(word) } }
        guard let head = at("DESCRIPTION"), let sum = at("SUBTOTAL", after: head.y), let to = at("BILLTO:"),
              let n = lines.lazy.compactMap({ $0.text().firstMatch(of: #/INVOICE\s*NO:\s*(\d+)/#).flatMap { Int($0.1) } }).first else { return nil }
        let day = lines.lazy.compactMap { $0.text().firstMatch(of: #/(\d\d\.\d\d\.\d{4})/#).flatMap { Day(dotted: String($0.1)) } }.first

        var d = Details(), rows: [Row] = [], warnings: [String] = []
        d.name = lines.first { $0.y < 90 && !$0.text(0, 340).isEmpty }?.text(0, 340) ?? ""
        for l in lines where l.y > 90 && l.y < to.y {
            let value = l.text(138, 360), name = l.text(0, 138).replacingOccurrences(of: " ", with: "")
            if value.isEmpty { continue }
            if name.hasPrefix("PHONE") { d.phone = value } else if name.hasPrefix("EMAIL") { d.email = value.replacingOccurrences(of: " ", with: "") }
            else if name.hasPrefix("PAN") { d.pan = value } else { d.address += (d.address.isEmpty ? "" : "\n") + value }
        }
        d.billTo = lines.filter { $0.y > to.y + 5 && $0.y < head.y - 12 }.map { $0.text() }.joined(separator: "\n")
        for l in lines where l.y > head.y + 14 && l.y < sum.y - 8 {
            let name = l.text(0, 298), hours = l.text(298, 380), rate = l.text(380, 455), amount = l.text(455)
            if hours.isEmpty, amount.isEmpty, !rows.isEmpty { rows[rows.count - 1].name += " " + name; continue }
            let r = Row(name: name, hours: readHours(hours), rate: Int(rate) ?? 500)
            let said = Double(amount.filter { $0.isNumber || $0 == "." }) ?? 0
            if r.amount != said { warnings.append("\(name): \(hours) hours at \(rate) isn't \(amount)") }
            rows.append(r)
        }
        let total = Double(sum.text(455).filter { $0.isNumber || $0 == "." }) ?? 0
        if let bank = at("ACCOUNTDETAILS") {
            let end = at("GSTDeclaration", after: bank.y)?.y ?? H
            d.bank = lines.filter { $0.y > bank.y + 5 && $0.y < end - 5 }.map { $0.text(0, 340) }.filter { !$0.isEmpty }.joined(separator: "\n")
            d.declaration = lines.filter { $0.y > end - 5 && $0.y < end + 60 }.map { $0.text() }.joined(separator: " ")
        }
        if let r = rows.first { d.rate = r.rate }
        guard let day else { return nil }
        let v = Invoice(number: n, date: day, start: day.adding(-1, .month), rows: rows, imported: true)
        if v.total != total { warnings.append("The rows add up to \(money(v.total)), the invoice says \(money(total))") }
        return OldInvoice(invoice: v, details: d, total: total, warnings: warnings)
    }

    /// The signature as a picture with a clear background, cut to its own size.
    static func signature(_ path: String) -> CGImage? {
        guard let doc = PDFDocument(url: URL(fileURLWithPath: path)), let page = doc.page(at: 0) else { return nil }
        let box = CGRect(x: 370, y: 841.9 - 722, width: 185, height: 72), k = 8.0
        return withExtendedLifetime(doc) { clear(width: Int(box.width * k), height: Int(box.height * k)) { c in
            c.scaleBy(x: k, y: k); c.translateBy(x: -box.minX, y: -box.minY); page.draw(with: .mediaBox, to: c)
        } }
    }
    /// A picture of a signature on white paper, or one that is clear already.
    static func signature(picture: CGImage) -> CGImage? {
        let k = min(1, 1600 / Double(max(picture.width, picture.height))), w = Int(Double(picture.width) * k), h = Int(Double(picture.height) * k)
        return clear(width: w, height: h) { $0.draw(picture, in: CGRect(x: 0, y: 0, width: w, height: h)) }
    }
    private static func clear(width w: Int, height h: Int, _ draw: (CGContext) -> Void) -> CGImage? {
        guard w > 0, h > 0, let c = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(CGRect(x: 0, y: 0, width: w, height: h)); draw(c)
        guard let p = c.data?.bindMemory(to: UInt8.self, capacity: w * h * 4) else { return nil }
        var x0 = w, x1 = -1, y0 = h, y1 = -1
        for y in 0..<h { for x in 0..<w {
            let q = p + (y * w + x) * 4, dark = 255 - (Double(q[0]) * 0.3 + Double(q[1]) * 0.59 + Double(q[2]) * 0.11), a = min(1, dark / 196)       // as dark as the ink is
            if a > 0.08 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) }
            for (i, v) in [61.0, 59, 58].enumerated() { q[i] = UInt8(v * a) }
            q[3] = UInt8(255 * a)
        } }
        guard x1 > x0, y1 > y0 else { return nil }
        return c.makeImage()?.cropping(to: CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)).flatMap(smooth)
    }
    /// Drawn without steps when a page is made larger.
    static func smooth(_ i: CGImage) -> CGImage? {
        i.dataProvider.flatMap { CGImage(width: i.width, height: i.height, bitsPerComponent: i.bitsPerComponent, bitsPerPixel: i.bitsPerPixel, bytesPerRow: i.bytesPerRow, space: i.colorSpace ?? CGColorSpaceCreateDeviceRGB(), bitmapInfo: i.bitmapInfo, provider: $0, decode: nil, shouldInterpolate: true, intent: .defaultIntent) } ?? i
    }
}

func pngData(_ i: CGImage) -> Data? { NSBitmapImageRep(cgImage: i).representation(using: .png, properties: [:]) }
func picture(_ data: Data) -> CGImage? { NSBitmapImageRep(data: data)?.cgImage.flatMap(OldInvoice.smooth) }
