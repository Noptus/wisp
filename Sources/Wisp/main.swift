import AppKit

signal(SIGPIPE, SIG_IGN)
let args = Array(CommandLine.arguments.dropFirst())
if args.first == "--model-info" {
  print(LocalPlanner.appleDescription)
  print("Qwen3 1.7B · MLX", LocalPlanner.mlxReady ? "installed" : "unavailable")
  exit(0)
}
if args.first == "--browser-test" || args.first == "--task-bench"
  || (Bundle.main.bundleIdentifier == "org.noptus.WispTasks"
    && !["--check", "--tasks", "--text"].contains(args.first ?? ""))
{
  let bench = MainActor.assumeIsolated { TaskBenchDelegate() }
  let app = NSApplication.shared
  app.setActivationPolicy(.regular)
  app.delegate = bench
  withExtendedLifetime(bench) { app.run() }
  exit(0)
}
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
  let live = args[0] == "--text" && args.last == "--execute"
  if live { NSApplication.shared.setActivationPolicy(.prohibited) }
  Task {
    do {
      if ["--tasks", "--text"].contains(args[0]) {
        try await PlannerCommand.run(args)
      } else if args[0] == "--download" {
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
  if live { NSApplication.shared.run() }
  dispatchMain()
}
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { App() }
app.setActivationPolicy(.accessory)
app.delegate = delegate
app.run()
