import AppKit

signal(SIGPIPE, SIG_IGN)
let args = Array(CommandLine.arguments.dropFirst())
if ["--render-onboarding", "--mic-test", "--lab"].contains(args.first ?? "") {
  let lab = MainActor.assumeIsolated { Lab() }
  let app = NSApplication.shared
  app.setActivationPolicy(.accessory)
  app.delegate = lab
  withExtendedLifetime(lab) { app.run() }
  exit(0)
}
if args.first?.hasPrefix("--") == true && !args.contains("--settings")
  && !args.contains("--diagnostics") && !args.contains("--practice50")
{
  Task {
    do {
      if args[0] == "--download" {
        for key in ["Model", "TDT"] {
          try await Models.check(key, download: true) { print(key, Int($0 * 100), "%") }
        }
      } else if args[0] == "--download-qwen" {
        try await Models.check("Qwen", download: true)
      } else if args[0] == "--download-ultra" {
        try await Models.check("Ultra", download: true)
      } else if args[0] == "--gpu-replay" {
        try await SecondPass.benchmark(Array(args.dropFirst()))
      } else if args[0] == "--download-v2" {
        try await Models.check("English", download: true)
      } else if args[0] == "--replay" {
        try await replay(Array(args.dropFirst()))
      } else if args[0] == "--visual-bench" {
        try await VisualBench.run()
      } else if args[0] == "--check" {
        try await Tests.check()
      } else if args[0] == "--score" {
        for log in args.dropFirst() {
          print(log)
          try Tests.score(log)
        }
      } else {
        throw Fault("Unknown option")
      }
      exit(0)
    } catch {
      print(error)
      exit(1)
    }
  }
  dispatchMain()
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { App() }
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
