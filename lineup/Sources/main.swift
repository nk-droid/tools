import AppKit

// The same program is the app and the command line.
let args = Array(CommandLine.arguments.dropFirst())
if let first = args.first, Command.names.contains(first) || first == "--help" { exit(Command.run(args)) }
if let i = args.firstIndex(of: "--render"), i + 1 < args.count {
    MainActor.assumeIsolated { render(to: args[i + 1], state: args.firstIndex(of: "--state").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil } ?? "mixed") }
    exit(0)
}

let app = NSApplication.shared, delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
