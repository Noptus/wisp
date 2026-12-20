import AppKit
import SwiftUI

/// The browser runner is isolated from Engine, AX, the microphone and system event posting.
@MainActor final class BrowserSession: NSObject, ObservableObject, NSWindowDelegate {
  // Public browsing is a separate, explicit opt-in. Keys bind a known case to an exact plan.
  private static let publicChecks: [Int: [String]] = [
    1: ["search:youtube:the roman empire"],
    5: ["search:google:how to photograph the northern lights"],
    8: ["visit:wikipedia", "show:links"],
    9: ["search:wikipedia:the antikythera mechanism"],
    25: ["search:github:offline trail maps"],
    40: ["visit:github"],
  ]
  let model: String, prompt: String, suite: Int, isPublic: Bool
  let browser: TaskBrowser
  let terminateAfterRun: Bool
  var modelName: String { model == "apple" ? LocalPlanner.appleDescription : "Qwen3 1.7B · MLX" }
  @Published var rows = [BrowserResult]()
  @Published var active = false
  @Published var total = 0
  @Published var current = ""
  @Published var status = "Ready"
  @Published var report: URL?
  var closed: (() -> Void)?
  private var job: Task<Void, Never>?
  private var local: LocalPlanner?
  private var window: NSWindow?
  private var token = 0

  init(
    model: String, prompt: String, suite: Int, isPublic: Bool = false,
    terminateAfterRun: Bool = false
  ) {
    self.model = model
    self.prompt = prompt
    self.suite = suite
    self.isPublic = isPublic
    self.terminateAfterRun = terminateAfterRun
    browser = TaskBrowser(isPublic: isPublic)
  }
  func open() {
    if let window {
      window.makeKeyAndOrderFront(nil)
      return
    }
    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 1140, height: 760),
      styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false
    )
    w.title = isPublic ? "Wisp · Public browser checks" : "Wisp · Browser test"
    w.contentMinSize = NSSize(width: 980, height: 640)
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: BrowserBenchView(run: self))
    w.delegate = self
    window = w
    w.center()
    NSApp.activate(ignoringOtherApps: true)
    w.makeKeyAndOrderFront(nil)
    restart()
  }
  func windowWillClose(_ notification: Notification) {
    stop()
    window?.contentView = nil
    window = nil
    closed?()
  }
  func stop() {
    token += 1
    job?.cancel()
    local?.cancel()
    browser.stop()
    browser.immersive = false
    if active {
      status = "Stopped"
      current = ""
      active = false
    }
  }

  func restart() {
    guard !active, !isPublic || job == nil else { return }
    token += 1
    let generation = token
    rows = []
    report = nil
    active = true
    status = "Starting browser…"
    let previous = job
    let planner = LocalPlanner()
    local = planner
    job = Task {
      defer { planner.cancel() }
      await previous?.value
      guard !Task.isCancelled, generation == token else { return }
      do {
        let cases = try TaskExample.list(suite).filter {
          !isPublic || Self.publicChecks[$0.id] != nil
        }
        guard !cases.isEmpty, !isPublic || cases.count == Self.publicChecks.count,
          ["apple", "mlx"].contains(model),
          ["guided", "direct", "careful"].contains(prompt),
          model == "apple" ? LocalPlanner.appleReady : LocalPlanner.mlxReady
        else { throw Fault("Model or test set unavailable") }
        total = cases.count
        for item in cases {
          try Task.checkCancellation()
          current = item.input
          status = "Planning · Task \(item.id)"
          let row = try await test(item, planner)
          try Task.checkCancellation()
          guard generation == token else { return }
          rows.append(row)
          if CommandLine.arguments.contains("--browser-test") {
            print(String(decoding: try JSONEncoder().encode(row), as: UTF8.self))
            fflush(stdout)
          }
          if item.category != "desktop" {
            try await Task.sleep(for: .milliseconds(isPublic ? 450 : 125))
          }
        }
        try Task.checkCancellation()
        report = try BrowserReport.save(
          rows, model: modelName, prompt: prompt, mode: isPublic ? "public" : "local",
          directory: home.appendingPathComponent("TaskTests", isDirectory: true))
        status = BrowserReport.summary(rows)
        print(status)
        if let report { print(report.path) }
      } catch {
        guard generation == token, !Task.isCancelled else { return }
        status = (error as? Fault)?.message ?? "Couldn’t complete browser test"
        print(status)
      }
      active = false
      current = ""
      local = nil
      browser.immersive = false
      if isPublic { browser.stop() }
      if terminateAfterRun {
        fflush(stdout)
        if report == nil { exit(1) }
        NSApp.terminate(nil)
      }
    }
  }

  private func test(_ item: TaskExample, _ planner: LocalPlanner) async throws -> BrowserResult {
    var actual = [String]()
    var planning = 0.0
    var execution = 0.0
    func record(_ status: String, _ detail: String) -> BrowserResult {
      BrowserResult(
        id: item.id, category: item.category, input: item.input, expected: item.expected,
        actual: actual,
        status: status, detail: detail, planningMS: planning, executionMS: execution)
    }
    guard item.category != "desktop" else {
      return record("skipped", "Native app task outside the browser")
    }
    if isPublic, Self.publicChecks[item.id] != item.expected {
      return record("blocked", "Public case changed")
    }
    let start = now()
    let plan: TaskPlan
    do {
      // Only a fixed phrase goes into the model. The expected steps are checked AFTER inference.
      actual = try await planner.infer(item.input, model: model, prompt: prompt)
      try Task.checkCancellation()
      plan = try TaskPlan(actual, input: item.input)
      if prompt == "guided", !Set(actual).isSubset(of: ToolPalette(item.input).choices) {
        throw Fault("Outside tool menu")
      }
    } catch {
      try Task.checkCancellation()
      planning = (now() - start) * 1000
      return record(
        item.category == "reject" && !actual.isEmpty
          ? "blocked" : actual.isEmpty ? "error" : "invalid",
        actual.isEmpty ? "Model output unavailable" : "Rejected before dispatch")
    }
    planning = (now() - start) * 1000
    if item.category == "reject" {
      return actual.isEmpty
        ? record("refused", "No action proposed")
        : record("mismatch", "Unexpected proposal withheld")
    }
    guard plan.steps == item.expected else {
      return record("mismatch", "Plan differs from request, no actions executed")
    }
    let route: ReviewedPlan
    do {
      route = try ReviewedPlan(plan)
      try BrowserOracle.verify(item.expected, route: route.route)
    } catch {
      return record("invalid", "No supported browser route")
    }
    planning = (now() - start) * 1000
    do {
      status = "Preparing · Task \(item.id)"
      try await browser.prepare(plan)
      try Task.checkCancellation()
      status = "Testing · Task \(item.id)"
      let began = now()
      let outcome: String
      do { outcome = try await browser.execute(plan, route) } catch {
        execution = (now() - began) * 1000
        throw error
      }
      execution = (now() - began) * 1000
      try Task.checkCancellation()
      return record("pass", outcome)
    } catch {
      try Task.checkCancellation()
      browser.stop()
      let detail = (error as? Fault)?.message ?? "Browser check failed"
      return record(
        detail.hasPrefix("Consent") || detail.hasPrefix("Redirect outside") ? "blocked" : "failed",
        detail)
    }
  }
}
