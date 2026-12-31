import AppKit
import CoreText

/// Draws an invoice. The sizes and places are those of the invoices made by hand until now, with straight columns.
enum Page {
    static let size = CGSize(width: 595.5, height: 842.25)
    static let blue = CGColor(srgbRed: 0, green: 74 / 255, blue: 173 / 255, alpha: 1), ink = CGColor(srgbRed: 61 / 255, green: 59 / 255, blue: 58 / 255, alpha: 1)
    private static let left = 77.4, right = 519.6, hoursAt = 325.1, rateAt = 419.5, names = 215.0
    private static let firstRow = 401.0, tableEnd = 580.5, pitch = 18.75, second = 11.25

    enum Face: String, CaseIterable { case regular = "OpenSans-Regular", medium = "OpenSans-Medium", bold = "OpenSans-Bold", italic = "OpenSans-Italic", rupee = "NotoSans-Rupee" }
    enum Side { case left, middle, right }

    static var fontFolder: URL = Bundle.main.resourceURL!.appendingPathComponent("fonts")
    private static var fonts: [Face: CGFont] = [:]
    static func font(_ f: Face, _ size: Double) -> CTFont {
        if fonts[f] == nil { fonts[f] = CGDataProvider(url: fontFolder.appendingPathComponent(f.rawValue + ".ttf") as CFURL).flatMap(CGFont.init) }
        return fonts[f].map { CTFontCreateWithGraphicsFont($0, size, nil, nil) } ?? CTFontCreateWithName((f == .bold || f == .rupee ? "Helvetica-Bold" : "Helvetica") as CFString, size, nil)
    }

    static func line(_ s: String, _ f: Face, _ size: Double, _ color: CGColor = ink, spacing: Double = 0) -> CTLine {
        let a = NSMutableAttributedString(string: s, attributes: [.init(kCTFontAttributeName as String): font(f, size), .init(kCTForegroundColorAttributeName as String): color, .init(kCTKernAttributeName as String): spacing * size])
        for r in s.ranges(of: "₹") { a.addAttribute(.init(kCTFontAttributeName as String), value: font(.rupee, size), range: NSRange(r, in: s)) }     // Open Sans doesn't have it
        return CTLineCreateWithAttributedString(a)
    }
    /// Without the space after the last letter.
    static func width(_ l: CTLine, spacing: Double = 0, size: Double = 10) -> Double { max(0, CTLineGetTypographicBounds(l, nil, nil, nil) - spacing * size) }

    /// Breaks text into lines that fit.
    static func wrap(_ s: String, _ f: Face, width w: Double, spacing: Double = 0) -> [String] {
        s.components(separatedBy: "\n").flatMap { part -> [String] in
            var out: [String] = [], now = ""
            for word in part.split(separator: " ").map(String.init) {
                let next = now.isEmpty ? word : now + " " + word
                if width(line(next, f, 10, spacing: spacing), spacing: spacing) <= w { now = next; continue }
                if !now.isEmpty { out.append(now) }
                now = ""
                for c in word {         // a word that is longer than the line
                    if width(line(now + String(c), f, 10, spacing: spacing), spacing: spacing) > w, !now.isEmpty { out.append(now); now = "" }
                    now.append(c)
                }
            }
            return out + (now.isEmpty && !out.isEmpty ? [] : [now])
        }
    }

    struct Placed { var row: Row, lines: [String], y: Double }
    /// Where every row goes, page by page. Rows move closer together before they go on to a second page.
    static func layout(_ rows: [Row]) -> [[Placed]] {
        let all = rows.filter { !$0.isBlank }.map { r in (r, wrap(r.name, .regular, width: names, spacing: 0.1)) }
        let extra = all.map { Double($0.1.count - 1) * second }.reduce(0, +), room = tableEnd - 6 - firstRow - extra
        let gap = all.count < 2 ? pitch : min(pitch, room / Double(all.count - 1) - 0.01)
        func place(_ list: ArraySlice<(Row, [String])>, from top: Double, gap: Double) -> [Placed] {
            var y = top
            return list.map { r, l in defer { y += gap + Double(l.count - 1) * second }; return Placed(row: r, lines: l, y: y) }
        }
        if gap >= 15.5 || all.count < 2 && extra < room + extra { return [place(all[...], from: firstRow, gap: gap)] }
        var pages: [[Placed]] = [], rest = all[...], top = firstRow
        while true {
            let whole = place(rest, from: top, gap: pitch)
            if whole.last.map({ $0.y + Double($0.lines.count - 1) * second <= tableEnd - 6 }) ?? true, !pages.isEmpty { return pages + [whole] }
            // The last page has the total, so it always gets a row.
            var fits = whole.prefix { $0.y + Double($0.lines.count - 1) * second <= 770 }.count
            fits = max(1, min(fits, rest.count - 1))
            pages.append(place(rest.prefix(fits), from: top, gap: pitch)); rest = rest.dropFirst(fits); top = 140
            if rest.isEmpty { return pages }
        }
    }

    static func pdf(_ v: Invoice, _ d: Details, signature: CGImage? = nil) -> Data {
        let data = NSMutableData(); var box = CGRect(origin: .zero, size: size)
        let about = [kCGPDFContextTitle: "Invoice \(padded(v.number))", kCGPDFContextAuthor: d.name, kCGPDFContextCreator: "Paperwork"] as CFDictionary
        guard let to = CGDataConsumer(data: data as CFMutableData), let c = CGContext(consumer: to, mediaBox: &box, about) else { return Data() }

        func text(_ s: String, _ f: Face = .regular, _ size: Double = 10, x: Double, y: Double, _ side: Side = .left, color: CGColor = ink, spacing: Double = 0.1) {
            let l = line(s, f, size, color, spacing: spacing), w = width(l, spacing: spacing, size: size)
            c.textPosition = CGPoint(x: side == .left ? x : side == .right ? x - w : x - w / 2, y: Page.size.height - y)
            CTLineDraw(l, c)
        }
        func rule(_ y: Double) {
            c.setStrokeColor(ink); c.setLineWidth(0.75)
            c.strokeLineSegments(between: [CGPoint(x: 69.6, y: size.height - y), CGPoint(x: 526, y: size.height - y)])
        }
        func head(_ y: Double) {
            text("DESCRIPTION", .bold, x: left, y: y, color: blue); text("HOURS", .bold, x: hoursAt, y: y, .middle, color: blue)
            text("RATE PER", .bold, x: rateAt, y: y - 5, .middle, color: blue); text("HOUR", .bold, x: rateAt, y: y + 6.25, .middle, color: blue)
            text("AMOUNT", .bold, x: right, y: y, .right, color: blue)
            rule(y + 12.6)
        }

        let pages = layout(v.rows)
        for (i, rows) in pages.enumerated() {
            c.beginPDFPage(nil)
            c.setFillColor(CGColor(gray: 1, alpha: 1)); c.fill(box)
            if i == 0 {
                text(d.name, .bold, 21, x: 78, y: 71.8, color: blue, spacing: 0)
                text("INVOICE", .bold, 31, x: 520.2, y: 76.2, .right, color: blue)
                var y = 125.6
                if !d.address.isEmpty {
                    text("ADDRESS:", .bold, x: left, y: y)
                    for l in d.address.components(separatedBy: "\n").flatMap({ wrap($0, .medium, width: 215, spacing: 0.1) }) { text(l, .medium, x: 141.7, y: y); y += 13.5 }
                    y += 7.3
                }
                for (name, value) in [("PHONE:", d.phone), ("EMAIL ID:", d.email), ("PAN NO:", d.pan)] where !value.isEmpty { text(name, .bold, x: left, y: y); text(value, .medium, x: 141.7, y: y); y += 15.1 }
                text("INVOICE NO:", .bold, x: 448.6, y: 125.6, .right); text(padded(v.number), .bold, x: right, y: 125.6, .right)
                text("DATE:", x: 448.6, y: 141.1, .right); text(v.date.dotted, x: right, y: 141.1, .right)
                text("BILL TO:", .bold, x: left, y: 239.2)
                for (n, l) in d.billTo.components(separatedBy: "\n").enumerated() { text(l, .medium, x: left, y: 255.2 + 13.5 * Double(n)) }
                head(371.7)
            } else {
                text(d.name, .bold, 14, x: 78, y: 71.8, color: blue, spacing: 0)
                text("INVOICE \(padded(v.number)), CONTINUED", .bold, x: right, y: 71.8, .right, color: blue)
                head(110.7)
            }
            for p in rows {
                for (n, l) in p.lines.enumerated() { text(l, x: left, y: p.y + Double(n) * second) }
                text(hoursText(p.row.hours ?? 0), x: hoursAt, y: p.y, .middle); text(String(p.row.rate), x: rateAt, y: p.y, .middle)
                text(money(p.row.amount), .bold, x: right, y: p.y, .right)
            }
            if i == pages.count - 1 {
                rule(tableEnd + 0.4)
                text("SUBTOTAL", .bold, x: left, y: 596.4); text(money(v.total), .bold, x: right, y: 596.4, .right)
                text("TOTAL", .bold, x: 461.5, y: 612.2, .right); text(money(v.total), .bold, x: right, y: 612.2, .right)
                if !d.bank.isEmpty {
                    text("ACCOUNT DETAILS", .bold, x: left, y: 640.1)
                    for (n, l) in d.bank.components(separatedBy: "\n").enumerated() { text(l, x: left, y: 661.6 + 13.5 * Double(n), spacing: 0) }
                }
                if let s = signature {
                    let r = CGRect(x: 360, y: 656, width: 160, height: 62), k = min(r.width / Double(s.width), r.height / Double(s.height)), w = Double(s.width) * k, h = Double(s.height) * k
                    c.interpolationQuality = .high
                    c.draw(s, in: CGRect(x: r.midX - w / 2, y: size.height - r.midY - h / 2, width: w, height: h))
                }
                for (n, l) in wrap(d.declaration, .italic, width: 372).enumerated() where !d.declaration.isEmpty { text(l, .italic, x: 297.7, y: 753.4 + 13.5 * Double(n), .middle, spacing: 0) }
            }
            if pages.count > 1 { text("Page \(i + 1) of \(pages.count)", x: right, y: 812, .right, spacing: 0) }
            c.endPDFPage()
        }
        c.closePDF()
        return data as Data
    }
}
