import AppKit
let args = Array(CommandLine.arguments.dropFirst())
if args.first?.hasPrefix("--") == true && !args.contains("--settings") && !args.contains("--diagnostics") {
    Task {
        do {
            if args[0] == "--download" { for key in ["Model","TDT"] {try await Models.check(key,download:true) {print(key,Int($0*100),"%")}} }
            else if args[0] == "--replay" { try await replay(Array(args.dropFirst())) }
            else {throw Fault("Unknown option")}
            exit(0)
        } catch {print(error); exit(1)}
    }
    dispatchMain()
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { App() }
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
