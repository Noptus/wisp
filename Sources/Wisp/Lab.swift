import AVFoundation
import AppKit
import ScreenCaptureKit
import SwiftUI

/// Explicit, local diagnostics. No audio, text fields or user windows are recorded.
@MainActor final class Lab: NSObject, NSApplicationDelegate {
  private var window: NSWindow!
  private var response = 0.0
  private var activated = ""
  private var button: NSButton!
  func applicationDidFinishLaunching(_ notification: Notification) {
    Task { @MainActor in
      do {
        if args.contains("--render-onboarding") {
          try await render()
        } else if args.contains("--mic-test") {
          try await microphone()
        } else {
          try await desktop()
        }
        fflush(stdout)
        exit(0)
      } catch {
        print("Diagnostic stopped", error.localizedDescription)
        fflush(stdout)
        exit(1)
      }
    }
  }
  func render() async throws {
    let model = App()
    model.ready = true
    let view = NSHostingView(rootView: Settings(app: model))
    let size = NSSize(width: 580, height: 558)
    let bounds = NSRect(origin: .zero, size: size)
    window = NSWindow(contentRect: bounds, styleMask: .borderless, backing: .buffered, defer: false)
    window.appearance = NSAppearance(named: .darkAqua)
    window.contentView = view
    window.center()
    window.orderBack(nil)
    defer { window.orderOut(nil) }
    view.appearance = NSAppearance(named: .darkAqua)
    window.displayIfNeeded()
    try await Task.sleep(nanoseconds: 350_000_000)
    view.layoutSubtreeIfNeeded()
    guard #available(macOS 14.4, *) else { throw Fault("Rendering needs macOS 14.4") }
    let content = try await SCShareableContent.currentProcess
    guard
      let w = content.windows.first(where: {
        $0.windowID == CGWindowID(window.windowNumber)
          && $0.owningApplication?.processID == getpid()
      })
    else { throw Fault("No settings window") }
    let config = SCStreamConfiguration()
    config.width = 580
    config.height = 558
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: SCContentFilter(desktopIndependentWindow: w), configuration: config)
    let rep = NSBitmapImageRep(cgImage: image)
    try rep.representation(using: .png, properties: [:])?.write(
      to: URL(fileURLWithPath: "docs/onboarding.png"))
  }
  func microphone() async throws {
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
      throw Fault("Microphone approval missing")
    }
    let mic = Microphone()
    let start = now()
    defer { mic.stop() }
    let hud = Overlay()
    hud.status("Testing microphone", "3 seconds · no commands", live: true, level: 0)
    let timer = Task {
      try? await Task.sleep(nanoseconds: 6_000_000_000)
      if !Task.isCancelled { mic.stop() }
    }
    defer { timer.cancel() }
    mic.start(UserDefaults.standard.string(forKey: "device") ?? "")
    var lags = [Double]()
    var intervals = [Double]()
    var first = 0.0
    var last = 0.0
    for try await frame in mic.frames {
      if first == 0 { first = frame.arrival }
      if last > 0 { intervals.append((frame.arrival - last) * 1000) }
      lags.append(frame.lag)
      last = frame.arrival
      if last - first > 3 { break }
    }
    guard !lags.isEmpty else { throw Fault("No audio frames") }
    print("First buffer ms", (first - start) * 1000)
    report("Capture frame timestamp to callback (end)", lags)
    report("Packet interval", intervals)
  }
  @objc func pressed(_ sender: NSButton) {
    activated = sender.title
    sender.state = sender.state == .on ? .off : .on
    window.displayIfNeeded()
    response = now()
  }
  func desktop() async throws {
    let pid = getpid()
    let trusted = AXIsProcessTrusted()
    let screen = CGPreflightScreenCaptureAccess()
    print("WhisperMouse test window · AX", trusted, "Screen", screen)
    window = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 580, height: 360), styleMask: [.titled, .closable],
      backing: .buffered, defer: false)
    window.title = "WhisperMouse · isolated controls"
    window.isReleasedWhenClosed = false
    let labels = [
      "Settings", "Library", "Projects", "Play", "Pause", "Section", "Articles", "Close sidebar",
      "Next", "Preview", "Explore", "Home",
    ].shuffled()
    for (i, title) in labels.enumerated() {
      let item = NSButton(title: title, target: self, action: #selector(pressed))
      item.frame = CGRect(x: 18 + (i % 3) * 182, y: 22 + (i / 3) * 81, width: 176, height: 54)
      item.setButtonType(.pushOnPushOff)
      window.contentView?.addSubview(item)
      if title == "Library" { button = item }
    }
    window.center()
    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    defer { window.orderOut(nil) }
    try await Task.sleep(nanoseconds: 420_000_000)
    guard trusted, front == pid else {
      throw Fault("Test window needs Accessibility and foreground focus")
    }
    let index = Index()
    var lookup = [Double]()
    var cached = [Double]()
    var dispatch = [Double]()
    var redraw = [Double]()
    var capture = [Double]()
    for _ in 0..<20 {
      try Task.checkCancellation()
      guard front == pid else { throw Fault("Focus changed") }
      let t = now()
      let list = try await index.list(pid, refresh: true)
      lookup.append((now() - t) * 1000)
      let start = now()
      let fresh = try await index.list(pid)
      let matches = Ranking.matches("library", fresh)
      cached.append((now() - start) * 1000)
      guard matches.count == 1, let target = matches.first, let ref = target.ref, target.pid == pid,
        list.count >= 12
      else { throw Fault("Local AX target missing") }
      let valid = await background { AX.valid(target, point: target.rect.center) }
      guard valid, front == pid else { throw Fault("Target moved") }
      response = 0
      activated = ""
      let before = now()
      let ok = await background { AXUIElementPerformAction(ref, "AXPress" as CFString) == .success }
      dispatch.append((now() - before) * 1000)
      for _ in 0..<50 where response == 0 { try await Task.sleep(nanoseconds: 5_000_000) }
      guard ok, activated == "Library", response > 0 else { throw Fault("Wrong button") }
      redraw.append((response - t) * 1000)
    }
    print("Activated expected target 20/20")
    report("Live AX cold traversal", lookup)
    report("Live AX cached with ranking", cached)
    report("AXPress dispatch", dispatch)
    report("Lookup through AppKit displayIfNeeded", redraw)
    if screen {
      for _ in 0..<10 {
        let t = now()
        let shot = try await Snapshot.capture(pid)
        guard shot.pid == pid else { throw Fault("Test screen changed") }
        capture.append((now() - t) * 1000)
      }
      report("ScreenCaptureKit isolated window", capture)
    }
  }
}
