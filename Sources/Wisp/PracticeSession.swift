import AVFoundation
import AppKit
import FluidAudio
import SwiftUI

/// Only typed plans reach the scorecard. No reference to the automation engine.
@MainActor final class PracticeSession: NSObject, NSWindowDelegate, ObservableObject {
  var closed: () -> Void = {}
  var inputChanged: () -> Void = {}
  private var shuttingDown = false
  @Published private(set) var consented = false
  @Published var run = PracticeRun()
  @Published var status = "Loading speech models…"
  @Published var level: Float = 0
  @Published var input = ""
  @Published var devices: [AVCaptureDevice] = []
  @Published var ready = false
  @Published var active = false
  @Published var recording = false
  @Published var gpuReady = false
  @Published var report: URL?
  @Published var saveError = ""
  @Published var partial = ""
  @Published var pendingPermission = false
  @Published var review = false
  private var reportInput = ""
  private let prefs =
    UserDefaults.standard.persistentDomain(forName: "org.noptus.WhisperMouse") ?? [:]
  private let gpu = SecondPass()
  private var window: NSWindow!
  private var model: StreamingEouAsrManager?
  private var tdt: AsrManager?
  private var mic: Microphone?
  private var task: Task<Void, Never>?
  private var generation = 0
  private var session = 0
  private var earliest = 0.0
  private var timer: Timer?
  private var lastPacket = 0.0
  private var lastAnswer = 0.0
  private var pressure: DispatchSourceMemoryPressure?
  static var directory: URL { home.appendingPathComponent("Practice", isDirectory: true) }

  func open() {
    refreshDevices()
    let w = NSWindow(
      contentRect: NSRect(x: 0, y: 0, width: 780, height: 630),
      styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
    window = w
    w.delegate = self
    w.title = "WhisperMouse Practice"
    w.isReleasedWhenClosed = false
    w.contentView = NSHostingView(rootView: PracticeView(test: self))
    w.center()
    w.makeKeyAndOrderFront(nil)
    NSApp.activate(ignoringOtherApps: true)
    NotificationCenter.default.addObserver(
      self, selector: #selector(changedDevice), name: AVCaptureDevice.wasDisconnectedNotification,
      object: nil)
    NotificationCenter.default.addObserver(
      self, selector: #selector(changedDevice), name: AVCaptureDevice.wasConnectedNotification,
      object: nil)
    let workspace = NSWorkspace.shared.notificationCenter
    NotificationCenter.default.addObserver(
      self, selector: #selector(locked), name: NSApplication.didHideNotification, object: NSApp)
    for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification]
    {
      workspace.addObserver(self, selector: #selector(locked), name: name, object: nil)
    }
    pressure = DispatchSource.makeMemoryPressureSource(
      eventMask: [.warning, .critical], queue: .main)
    pressure?.setEventHandler { [weak self] in
      self?.gpuReady = false
      self?.gpu.cancel()
    }
    pressure?.resume()
    Task {
      do {
        try await Models.check()
        try await Models.check("TDT")
        model = try await Models.warm()
        tdt = try await Models.tdt()
        guard !shuttingDown else { return }
        ready = true
        status = "Ready"
        guard SecondPass.installed, prefs["gpuSpeech"] as? Bool != false else { return }
        try await Models.check("Qwen")
        guard !shuttingDown else { return }
        _ = try await gpu.read([], numbers: false)
        gpuReady = true
      } catch {
        if !ready { status = error.localizedDescription }
      }
    }
  }
  func present() {
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  func toggle() {
    if active {
      pause()
      return
    }
    guard !shuttingDown else { return }
    present()
    if consented && !run.complete { start() }
  }
  func windowWillClose(_ notification: Notification) {
    shuttingDown = true
    NotificationCenter.default.removeObserver(self)
    NSWorkspace.shared.notificationCenter.removeObserver(self)
    pause()
    pressure?.cancel()
    gpu.cancel()
    window?.contentView = nil
    window = nil
    closed()
  }
  func windowDidMiniaturize(_ notification: Notification) { locked() }
  @objc private func locked() { if active || pendingPermission { pause() } }
  @objc nonisolated private func changedDevice() { Task { @MainActor in self.refreshDevices() } }
  func refreshDevices() {
    devices = Microphone.inputs
    if input.isEmpty && run.rows.isEmpty {
      let chosen = prefs["device"] as? String ?? ""
      input =
        devices.first(where: { $0.uniqueID == chosen })?.uniqueID
        ?? AVCaptureDevice.default(for: .audio)?.uniqueID ?? ""
    }
    if !devices.contains(where: { $0.uniqueID == input }) {
      pause("Reconnect your microphone")
    }
  }

  func start() {
    guard !shuttingDown, !active, ready, !pendingPermission, !run.complete, saveError.isEmpty,
      let source = devices.first(where: { $0.uniqueID == input }),
      let model, let tdt
    else { return }
    consented = true
    review = false
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
      guard AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined else {
        status = "Allow WhisperMouse under Privacy & Security → Microphone"
        return
      }
      pendingPermission = true
      status = "Waiting for microphone permission"
      let version = session
      AVCaptureDevice.requestAccess(for: .audio) { granted in
        Task { @MainActor in
          guard self.session == version else { return }
          self.pendingPermission = false
          if granted { self.start() } else { self.status = "Microphone permission needed" }
        }
      }
      return
    }
    let previous = task
    let capture = Microphone()
    mic = capture
    reportInput = source.localizedName
    active = true
    inputChanged()
    recording = false
    status = "Starting microphone…"
    lastPacket = now()
    lastAnswer = now()
    earliest = now() + 0.35
    session += 1
    let version = session
    let adaptive = prefs["adaptive"] as? Bool ?? true
    let silence = Int(prefs["silence"] as? Double ?? 320)
    let threshold = Float(prefs["threshold"] as? Double ?? 0.0015)
    let gpu = self.gpu
    capture.start(input)
    timer?.invalidate()
    timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.active else { return }
        if now() - self.lastPacket > 8 {
          self.pause("No input. Check your microphone.")
        } else if now() - self.lastAnswer > 90 {
          self.pause("Paused after 90 seconds of inactivity")
        }
      }
    }
    task = Task.detached(priority: .userInitiated) { [weak self] in
      await previous?.value
      guard !Task.isCancelled else { return }
      let decoder = StreamDecoder(model, continuous: true, ms: silence)
      decoder.finalizer = tdt
      decoder.adaptive = adaptive
      decoder.voiceThreshold = threshold
      decoder.allowRepair = true
      var buffer = [Float]()
      var token = -1
      var meter = 0.0
      do {
        for try await packet in capture.frames {
          try Task.checkCancellation()
          buffer += packet.samples
          while buffer.count >= 320 {
            let frame = Array(buffer.prefix(320))
            buffer.removeFirst(320)
            let at = packet.arrival - max(0, packet.lag) / 1000 - Double(buffer.count) / 16000
            guard let gate = await self?.gate(version, at: at) else { continue }
            if token != gate {
              token = gate
              await model.reset()
              decoder.resetUtterance()
            }
            if now() - packet.arrival > 1 { throw Fault("Input fell behind. Resume when ready.") }
            let final = try await decoder.feed(frame)
            if now() - meter > 0.08 {
              meter = now()
              await self?.updateMeter(version, token, decoder.level, decoder.text)
            }
            guard let final else { continue }
            // Ignore very short energy spikes. A missed word can be marked explicitly.
            guard !final.isEmpty || decoder.lastVoicedMS >= 160 else { continue }
            let end = at - decoder.lastPause / 1000
            let samples = decoder.repairSamples
            decoder.repairSamples = []
            guard let request = await self?.evaluate(version, token, final, end, samples) else {
              continue
            }
            try Task.checkCancellation()
            var answer: String?
            do { answer = try await gpu.read(samples, numbers: request) } catch { answer = nil }
            try Task.checkCancellation()
            await self?.finishRepair(version, token, final, answer, end)
          }
        }
      } catch {
        if !Task.isCancelled { await self?.failed(version, error.localizedDescription) }
      }
    }
  }

  private func gate(_ version: Int, at: Double) -> Int? {
    guard active, session == version else { return nil }
    lastPacket = now()
    guard at >= earliest else { return nil }
    if !recording {
      recording = true
      status = "Speak now"
    }
    return generation
  }
  private func updateMeter(_ version: Int, _ token: Int, _ volume: Float, _ text: String) {
    guard active, version == session, generation == token else { return }
    level = volume
    partial = text
  }
  private func failed(_ version: Int, _ reason: String) { if session == version { pause(reason) } }
  private var numbered: Bool {
    // Match the number-overlay vocabulary, without telling the recognizer which number to expect.
    guard let prompt = run.next, case .number = Parser.parse(prompt).first else { return false }
    return true
  }
  private var aliases: [String: String] { prefs["aliases"] as? [String: String] ?? [:] }
  private func corrected(_ text: String) -> String {
    Parser.corrected(
      text, numbered: numbered, moving: run.moving, french: prefs["french"] as? Bool ?? false,
      correctingTarget: run.correctingTarget)
  }
  private func evaluate(
    _ version: Int, _ token: Int, _ text: String, _ end: Double, _ samples: [Float]
  ) -> Bool? {
    guard active, version == session, generation == token else { return nil }
    let raw = corrected(text)
    if Parser.interrupt(Parser.clean(raw)) == .pause {
      pause()
      return nil
    }
    if gpuReady && SecondPass.needsRepair(text, corrected: raw, aliases: aliases, pcm: samples) {
      status = "Checking speech…"
      return numbered
    }
    record(text, original: nil, end: end)
    return nil
  }
  private func finishRepair(
    _ version: Int, _ token: Int, _ text: String, _ answer: String?, _ end: Double
  ) {
    guard active, version == session, generation == token else { return }
    if let answer, now() - end < 2.0 {
      let candidate = corrected(answer)
      if SecondPass.safeRepair(candidate, grid: run.gridActive, moving: run.moving),
        aliases[Parser.clean(candidate)] == nil
      {
        if Parser.interrupt(Parser.clean(candidate)) == .pause {
          pause()
          return
        }
        record(answer, original: text, end: end)
        return
      }
    }
    record(text, original: nil, end: end)
  }
  private func record(_ text: String, original: String?, end: Double) {
    let plan = Parser.parse(corrected(text), aliases: aliases)
    let elapsed = (now() - end) * 1000
    run.record(
      heard: text, plan: plan, elapsedMS: (0...6000).contains(elapsed) ? elapsed : nil,
      source: original == nil ? "TDT" : "Qwen", original: original)
    advance()
  }
  func skip() {
    guard !run.complete, active else { return }
    run.skip()
    advance()
  }
  func undo() {
    guard !run.rows.isEmpty else { return }
    run.undo()
    review = false
    advance()
  }
  func rejectNoise(lastID: Int?) {
    // Recognition may have advanced while the user was pressing the button.
    guard !pendingPermission, run.canRejectNoise, run.rows.last?.id == lastID else { return }
    run.rejectNoise()
    review = false
    advance()
    if !saveError.isEmpty { status = "Retry saving to remove the transcript from the report" }
  }
  private func advance() {
    generation += 1
    recording = false
    partial = ""
    level = 0
    lastAnswer = now()
    earliest = lastAnswer + 0.55
    if run.complete {
      pause("Test complete")
      review = true
    } else {
      status = active ? "Next command…" : "Paused"
    }
    save()
  }
  func save() {
    do {
      if let report {
        try PracticeReport.update(run, input: reportInput, at: report)
      } else {
        report = try PracticeReport.save(run, input: reportInput, directory: Self.directory)
      }
      saveError = ""
    } catch {
      saveError = error.localizedDescription
      pause("Couldn’t save report")
    }
  }
  func pause(_ reason: String = "Paused") {
    session += 1
    generation += 1
    timer?.invalidate()
    pendingPermission = false
    recording = false
    active = false
    inputChanged()
    task?.cancel()
    mic?.stop()
    mic = nil
    partial = ""
    level = 0
    status = reason
  }
  func reset() {
    pause()
    run = PracticeRun()
    consented = false
    review = false
    report = nil
    saveError = ""
    status = "Ready"
  }
}
