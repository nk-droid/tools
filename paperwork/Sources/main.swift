import AppKit
import SwiftUI
import ServiceManagement

let args = Array(CommandLine.arguments.dropFirst())
func value(_ name: String) -> String? { args.firstIndex(of: name).flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } }

// Started by Chrome, for the extension.
if args.first?.hasPrefix("chrome-extension://") == true { Helper.run(); exit(0) }
// paperwork --import old1.pdf old2.pdf: takes over invoices that were made before.
if let i = args.firstIndex(of: "--import") {
    MainActor.assumeIsolated { let m = Model(); m.load(); print(m.importOld(Array(args[(i + 1)...]))) }
    exit(0)
}
// --login on: opens at login from now on. Works for the installed app only.
if let v = value("--login") {
    do { if v == "on" { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() } } catch { print(error.localizedDescription) }
    print(SMAppService.mainApp.status == .enabled ? "Opens at login" : "Doesn't open at login"); exit(0)
}
// --pdf 16 file.pdf: writes one invoice, without marking it as saved.
if let i = args.firstIndex(of: "--pdf"), i + 2 < args.count, let n = Int(args[i + 1]) {
    MainActor.assumeIsolated {
        let m = Model(); m.load()
        guard let v = m.invoices.first(where: { $0.number == n }) else { print("There is no invoice \(padded(n))"); exit(1) }
        do { try m.pdf(v).write(to: URL(fileURLWithPath: args[i + 2])) } catch { print(error.localizedDescription); exit(1) }
    }
    exit(0)
}
// --render file.png --tab profile --state draft: a picture of the window with made-up data, or with --real as it is.
if let out = value("--render") {
    MainActor.assumeIsolated {
        _ = NSApplication.shared
        NSApp.appearance = NSAppearance(named: .darkAqua)
        let m = Model(), size = NSSize(width: Double(value("--width") ?? "") ?? 1240, height: Double(value("--height") ?? "") ?? 800)
        if args.contains("--real") { m.isSample = false; m.load(); m.isSample = true; m.profile.isSample = true; m.jobs.isSample = true; if let s = value("--state"), let f = Shelf.allCases.first(where: { $0.rawValue.lowercased() == s }) { m.jobs.show(f) }; if let n = value("--within").flatMap(Int.init) { m.jobs.within = n }; if let s = value("--part") { m.jobs.part = s }; let p = m.profile.saved.paths; m.profile.places = Places.read(p); m.profile.allMismatches = Places.mismatches(m.profile.places, p); m.profile.allFresh = Places.fresh(p, places: m.profile.places) }
        else { Sample.fill(m, value("--state") ?? "") }
        if let t = value("--tab") { m.tab = Tab.allCases.first { $0.rawValue.lowercased() == t } ?? .invoices; if let s = Tab.allCases.first(where: { $0.rawValue.lowercased() == value("--part") }) { m.settings = s } }
        let w = NSWindow(contentRect: NSRect(origin: NSPoint(x: -20000, y: -20000), size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        let v: NSView = NSHostingView(rootView: Root(model: m)); w.appearance = NSApp.appearance; w.contentView = v; w.orderFrontRegardless()
        if args.contains("--draft"), let d = m.profile.drafts.first { m.profile.pick = .draft(d.id) }
        if let s = value("--preview") { m.profile.preview = m.profile.places.first { $0.name.lowercased().hasPrefix(s.lowercased()) }?.id }
        RunLoop.main.run(until: Date().addingTimeInterval(Double(value("--wait") ?? "") ?? 0.6))
        // A sheet is a window of its own, so that is drawn when there is one.
        let shown = w.attachedSheet?.contentView ?? v, b = shown.bounds.size; shown.layoutSubtreeIfNeeded()
        let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(b.width * 2), pixelsHigh: Int(b.height * 2), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        r.size = b; shown.cacheDisplay(in: shown.bounds, to: r)
        try? r.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
    }
    exit(0)
}

let app = NSApplication.shared, delegate = MainActor.assumeIsolated { AppDelegate() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
