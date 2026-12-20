import AppKit
import SwiftUI

struct TaskBenchResult: Identifiable {
  let model: String
  let prompt: String
  let target: Int
  var rows = [TaskScore]()
  var report: URL?
  var error = ""
  var state = "Queued"
  var id: String { model + "-" + prompt }
  var modelName: String { model == "apple" ? "Apple" : "Qwen3 MLX" }
  var title: String { "\(modelName) · \(prompt.capitalized)" }
  var passed: Int { rows.filter(\.passed).count }
  // Partial results should never outrank a complete run by default.
  var rank: Int { rows.count == target ? passed : -1 }
  var p50: Double { percentile(0.50) }
  var p95: Double { percentile(0.95) }
  var maximum: Double { percentile(1) }
  private func percentile(_ fraction: Double) -> Double {
    let times = rows.map(\.ms).filter { $0.isFinite && $0 >= 0 }.sorted()
    guard !times.isEmpty else { return .infinity }
    return times[Int(ceil(fraction * Double(times.count))) - 1]
  }
}

@MainActor final class TaskBenchSession: NSObject, ObservableObject, NSWindowDelegate {
  @Published var model = LocalPlanner.appleReady ? "apple" : "mlx" {
    didSet { if oldValue != model { resetResults() } }
  }
  @Published var prompt = "guided" {
    didSet { if oldValue != prompt { resetResults() } }
  }
  @Published var suite = 0 {
    didSet { if oldValue != suite { resetResults() } }
  }
  @Published var status = "Ready"
  @Published var active = false
  @Published private(set) var runs = [TaskBenchResult]()
  @Published private(set) var selectedID: String?
  @Published var sortOrder = [
    KeyPathComparator(\TaskBenchResult.rank, order: .reverse),
    KeyPathComparator(\TaskBenchResult.p50),
  ]
  @Published var current = ""
  @Published private var sessionError = ""
  @Published var failuresOnly = false
  var appleReady: Bool { LocalPlanner.appleReady }
  var mlxReady: Bool { LocalPlanner.mlxReady }
  var total: Int { suite == 2 ? 100 : 50 }
  var comparing: Bool { runs.count > 1 }
  @Published var confirmWeb = false
  @Published var browserRun: BrowserSession?
  var canTestBrowser: Bool {
    !(active && comparing) && (model == "apple" ? appleReady : mlxReady)
  }
  func browserTest(isPublic: Bool = false) {
    if let browserRun {
      browserRun.open()
      return
    }
    guard canTestBrowser else { return }
    stop()
    let test = BrowserSession(
      model: model, prompt: prompt, suite: isPublic ? 2 : suite, isPublic: isPublic)
    browserRun = test
    test.closed = { [weak self] in self?.browserRun = nil }
    test.open()
  }
  var canCompare: Bool { browserRun == nil && !(active && comparing) && (appleReady || mlxReady) }
  var leaderboard: [TaskBenchResult] { runs.sorted(using: sortOrder) }
  var reviewed: TaskBenchResult? {
    guard comparing else { return runs.first }
    return runs.first { $0.id == selectedID }
  }
  var rows: [TaskScore] { reviewed?.rows ?? [] }
  var report: URL? { reviewed?.report }
  var error: String { sessionError.isEmpty ? (reviewed?.error ?? "") : sessionError }
  var tested: Int { runs.reduce(0) { $0 + $1.rows.count } }
  var planned: Int { total * max(1, runs.count) }
  func review(_ id: String?) {
    selectedID = id
    failuresOnly = false
  }
  var ready: Bool { browserRun == nil && !active && (model == "apple" ? appleReady : mlxReady) }
  var summary: String { TaskScore.summary(rows) }
  private var worker: Task<Void, Never>?
  private var planner: LocalPlanner?
  private var window: NSWindow?
  private var generation = 0
  var busy: Bool { active || browserRun?.active == true }
  var visible: Bool { window != nil }
  private func resetResults() {
    guard !active else { return }
    runs = []
    review(nil)
    status =
      ready
      ? "Ready"
      : model == "mlx"
        ? "Install Qwen3 with scripts/planner.sh" : "Apple’s on-device model is unavailable"
    sessionError = ""
  }
  func open(automatic: Bool) {
    if let browserRun {
      browserRun.open()
      return
    }
    if window == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 840, height: 650),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
      w.title = "WhisperMouse · Command planner"
      w.contentView = NSHostingView(rootView: TaskBenchView(run: self))
      w.isReleasedWhenClosed = false
      w.delegate = self
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
    if automatic && ready { start() } else if !active && !ready { resetResults() }
  }
  func windowWillClose(_ notification: Notification) {
    stop()
    window?.contentView = nil
    window = nil
  }
  func stop() {
    browserRun?.stop()
    guard active else { return }
    generation += 1
    worker?.cancel()
    planner?.cancel()
    planner = nil
    for i in runs.indices where runs[i].state == "Running" || runs[i].state == "Queued" {
      runs[i].state = "Stopped"
    }
    active = false
    status = "Stopped"
    current = ""
  }
  func start() {
    guard ready else { return }
    begin([TaskBenchResult(model: model, prompt: prompt, target: total)])
  }
  func compareAll() {
    guard canCompare else { return }
    let models = (appleReady ? ["apple"] : []) + (mlxReady ? ["mlx"] : [])
    let jobs = models.flatMap { model in
      ["direct", "careful", "guided"].map {
        TaskBenchResult(model: model, prompt: $0, target: total)
      }
    }
    guard !jobs.isEmpty else { return }
    stop()
    begin(jobs)
  }
  private func begin(_ jobs: [TaskBenchResult]) {
    generation += 1
    let token = generation
    let set = suite
    let previous = worker
    let local = LocalPlanner()
    planner = local
    runs = jobs
    review(nil)
    sessionError = ""
    current = ""
    active = true
    status = "Preparing local model…"
    worker = Task {
      defer {
        local.cancel()
        if token == generation {
          active = false
          planner = nil
          current = ""
          worker = nil
        }
      }
      // Share a warm planner across prompts. A replacement waits for cancelled inference to drain.
      await previous?.value
      guard generation == token, !Task.isCancelled else { return }
      let tests: [TaskExample]
      do {
        tests = try TaskExample.list(set)
      } catch {
        sessionError = error.localizedDescription
        status = "Test stopped"
        runs = []
        return
      }
      for (i, job) in jobs.enumerated() {
        guard generation == token, !Task.isCancelled else { return }
        runs[i].state = "Running"
        let progress = comparing ? "Run \(i + 1) of \(jobs.count)" : "Testing"
        status = "\(progress) · \(job.title)"
        do {
          for test in tests {
            current = test.input
            let row = try await test.score(local, model: job.model, prompt: job.prompt)
            guard generation == token, !Task.isCancelled else { return }
            runs[i].rows.append(row)
            if runs[i].rows.count == 3 && runs[i].rows.allSatisfy({ $0.actual.hasPrefix("Error") })
            {
              throw Fault("Model unavailable or failed to produce JSON")
            }
          }
          let file = try TaskScore.save(
            runs[i].rows, model: job.model, prompt: job.prompt, suite: set,
            directory: home.appendingPathComponent("TaskTests", isDirectory: true))
          runs[i].report = file
          runs[i].state = "Complete"
        } catch {
          guard generation == token, !Task.isCancelled else { return }
          runs[i].error = error.localizedDescription
          runs[i].state = "Failed"
        }
      }
      let finished = runs.filter { $0.report != nil }.count
      if comparing {
        status = "Comparison finished · \(finished) of \(jobs.count) runs complete"
      } else {
        status = finished == 1 ? "Complete · \(jobs[0].title)" : "Test stopped"
      }
    }
  }
}

/// Standalone test launch. No speech engine, global keys, permission requests or desktop automation.
@MainActor final class TaskBenchDelegate: NSObject, NSApplicationDelegate {
  let session = TaskBenchSession()
  var browser: BrowserSession?
  func applicationDidFinishLaunching(_ notification: Notification) {
    let bar = NSMenu()
    let app = NSMenu()
    app.addItem(
      withTitle: "Quit Wisp Tasks", action: #selector(NSApplication.terminate(_:)),
      keyEquivalent: "q")
    let appItem = NSMenuItem()
    bar.addItem(appItem)
    appItem.submenu = app
    let file = NSMenu(title: "File")
    file.addItem(
      withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
    let fileItem = NSMenuItem()
    bar.addItem(fileItem)
    fileItem.submenu = file
    NSApp.mainMenu = bar
    if args.first == "--browser-test" {
      let opts = Array(args.dropFirst())
      guard (4...5).contains(opts.count), let suite = Int(opts[2]), (0...2).contains(suite),
        ["apple", "mlx", "auto"].contains(opts[0]),
        ["guided", "direct", "careful"].contains(opts[1]),
        opts[3] == "local" || (opts[3] == "public" && suite == 2),
        opts.count == 4 || opts[4] == "--quit-after"
      else {
        fputs("Use --browser-test apple guided 0 local [--quit-after]\n", stderr)
        exit(1)
      }
      let model = opts[0] == "auto" ? (LocalPlanner.appleReady ? "apple" : "mlx") : opts[0]
      browser = BrowserSession(
        model: model, prompt: opts[1], suite: suite, isPublic: opts[3] == "public",
        terminateAfterRun: opts.count == 5)
      browser?.open()
    } else {
      session.open(automatic: true)
    }
  }
  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
  func applicationWillTerminate(_ notification: Notification) {
    session.stop()
    browser?.stop()
  }
}
