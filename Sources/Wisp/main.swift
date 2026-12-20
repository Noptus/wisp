import AppKit
let args = Array(CommandLine.arguments.dropFirst())
if !args.isEmpty {
    Task {
        do {
            if args[0] == "--download" { try await Models.check(download:true) { print(Int($0*100),"%") } }
            else if args[0] == "--replay" { try await replay(Array(args.dropFirst())) }
            else {throw Fault("Unknown option")}
            exit(0)
        } catch {print(error); exit(1)}
    }
    dispatchMain()
}
