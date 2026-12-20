import AVFoundation
import AppKit
import FluidAudio
import ServiceManagement
import SwiftUI

@MainActor final class App: NSObject, NSApplicationDelegate, ObservableObject, NSMenuDelegate {
  let engine = Engine(), keys = Hotkeys(), prefs = UserDefaults.standard
  private var item: NSStatusItem!
  var window: NSWindow?
  private var mic: Microphone?
  private var test: PracticeSession?
  let bench = TaskBenchSession()
  private var worker: Task<Void, Never>?
  private var preload: Task<Void, Never>?
  private var timeout: Timer?
  private var exitSignal: DispatchSourceSignal?
  private var pressure: DispatchSourceMemoryPressure?
  var session = 0
  let second = SecondPass()
  var gpuReady = false
  var gpuLoad: Task<Void, Never>?
  var gpuCorrection: Task<Void, Never>?
  var gpuTimer: Task<Void, Never>?
  @Published var gpuState = "GPU speech idle"
  private var lastSpeech = now()
  private var lastMic = now()
  private var level = 0.0, lastHUD = 0.0
  private var messageUntil = 0.0
  private var previous: NSRunningApplication?
  private var sleepTime = Date.distantPast
  private(set) var source = SpeechSource()
  private var inputDelay = 0.0
  private var speechEnded = 0.0
  private var micLag = 0.0
  private var wakeSession = false
  private var pressed = false
  private var suppressFinal = false
  private var inputID = ""
  private var stream: StreamingEouAsrManager?
  private var accurate: AsrManager?
  @Published var live = false
  @Published var continuous = false
  @Published var practice = false
  @Published var model = "Checking speech models…"
  @Published var progress = 0.0
  @Published var state = "Paused"
  @Published var detail = ""
  @Published var heard = ""
  @Published var timing = ""
  @Published var micStatus = ""
  @Published var recognizerTiming = ""
  @Published var lastFinal = ""
  private var micStart = 0.0
  private var firstFrame = false
  private var lastMeter = 0.0
  @Published var hotkeysReady = true
  @Published var permission = false
  @Published var microphone = false
  @Published var screen = false
  @Published var devices = [AVCaptureDevice]()
  @Published var ready = false
  @Published var busy = false
  @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
  @Published var tab = 0
  @Published var aliases = [String: String]()
  @Published var spellings = [String: String]()
  @Published var practiceStep = 0
  @Published var drill = false
  @Published var missed = 0
  @Published var coaching = ""
  var exercises: [String] {
    drill
      ? [
        "Stop", "Click", "Two", "Six", "Seven", "Nine", "Show grid", "Show numbers",
        "Move left", "Scroll down", "Faster", "Slower", "There", "Double click", "Go back",
      ]
      : ["Show grid", "Six", "Stop"]
  }
  var expectingNumber: Bool {
    guard practice, practiceStep < exercises.count else { return false }
    if case .number = Parser.parse(exercises[practiceStep]).first { return true }
    return false
  }
  func resetPractice(drill: Bool) {
    halt()
    self.drill = drill
    practiceStep = 0
    missed = 0
    coaching = ""
  }
  @Published var pronounced = ""
  @Published var written = ""
  @Published var phrase = ""
  @Published var command = ""
  @Published var settingsError = ""
  var started = now()
  func applicationDidFinishLaunching(_ notification: Notification) {
    prefs.register(defaults: [
      "speed": 440.0, "scroll": 300.0, "ramp": 0.36, "silence": 320.0, "timeout": 180.0,
      "transcript": true, "tdt": true, "gpuSpeech": SecondPass.installed, "adaptive": true,
      "threshold": 0.0015, "rightShift": true,
    ])
    aliases = prefs.dictionary(forKey: "aliases") as? [String: String] ?? [:]
    spellings = prefs.dictionary(forKey: "spellings") as? [String: String] ?? [:]
    item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.menu = NSMenu()
    item.menu?.delegate = self
    icon()
    keys.rightShiftEnabled = prefs.bool(forKey: "rightShift")
    keys.rightShiftTap = { [weak self] in self?.toggleSession() }
    keys.press = { [weak self] id, down in
      guard let self else { return }
      if let test = self.test {
        if down && id == 0 { test.pause() }
        if down && (id == 2 || id == 3) { test.toggle() }
        return
      }
      switch id {
      case 0: if down { self.halt() }
      case 1:
        if down && !self.pressed {
          self.pressed = true
          self.begin(false)
        } else if !down {
          self.pressed = false
          if !self.continuous { self.release() }
        }
      case 2, 3: if down { self.toggleSession() }
      default: break
      }
    }
    keys.takeover = { [weak self] in
      guard let self else { return }
      if !self.practice
        && (self.live || self.engine.automation || self.worker != nil || self.gpuCorrection != nil)
      {
        self.halt()
      }
    }
    engine.notify = { [weak self] s, d in self?.show(s, d) }
    engine.pause = { [weak self] in self?.halt() }
    engine.report = { [weak self] elapsed in
      self?.timing = String(format: "Dispatch %.1f ms", elapsed)
      if let self, self.state == "Acting" { self.show(self.live ? "Listening" : "Ready", "") }
    }
    engine.saveAlias = { [weak self] k, v in self?.add(k, v) }
    register()
    diagnose()
    previous = NSWorkspace.shared.frontmostApplication
    let wc = NSWorkspace.shared.notificationCenter
    wc.addObserver(
      self, selector: #selector(changed), name: NSWorkspace.didActivateApplicationNotification,
      object: nil)
    wc.addObserver(
      self, selector: #selector(sleeping), name: NSWorkspace.willSleepNotification, object: nil)
    wc.addObserver(
      self, selector: #selector(waking), name: NSWorkspace.didWakeNotification, object: nil)
    wc.addObserver(
      self, selector: #selector(locked), name: NSWorkspace.sessionDidResignActiveNotification,
      object: nil)
    for event in [
      AVCaptureDevice.wasDisconnectedNotification, AVCaptureDevice.wasConnectedNotification,
      AVCaptureSession.runtimeErrorNotification,
    ] {
      NotificationCenter.default.addObserver(
        self, selector: #selector(audioChanged), name: event, object: nil)
    }
    pressure = DispatchSource.makeMemoryPressureSource(
      eventMask: [.warning, .critical], queue: .main)
    pressure?.setEventHandler { [weak self] in
      guard let self else { return }
      self.engine.ground.cancel()
      if self.engine.planner != nil { self.engine.cancel() }
      self.bench.stop()
      self.stopRepair()
      if !self.live && self.worker == nil { self.unload() }
    }
    pressure?.resume()
    signal(SIGTERM, SIG_IGN)
    exitSignal = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
    exitSignal?.setEventHandler { NSApp.terminate(nil) }
    exitSignal?.resume()
    if args.contains("--practice50") {
      openPracticeTest()
      return
    }
    load()
    if !prefs.bool(forKey: "introduced") || args.contains("--settings") {
      settings()
      prefs.set(true, forKey: "introduced")
    }
  }
  func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool
  {
    settings()
    return true
  }
  func applicationWillTerminate(_ notification: Notification) {
    halt()
    engine.ground.cancel()
    stopRepair()
  }
  @objc func changed() {
    let next = NSWorkspace.shared.frontmostApplication
    engine.changedApp(previous)
    if next?.processIdentifier != getpid() { previous = next }
    if !practice {
      source.changed()
      gpuCorrection?.cancel()
      gpuCorrection = nil
    }
  }
  @objc func locked() {
    wakeSession = false
    halt()
  }
  @objc func sleeping() {
    wakeSession = live && continuous
    sleepTime = Date()
    halt()
  }
  @objc func waking() {
    let resume = wakeSession
    wakeSession = false
    let version = session
    Task {
      try? await Task.sleep(nanoseconds: 1_500_000_000)
      guard version == session else { return }
      diagnose()
      if !ready { load() }
      if resume
        && (0..<prefs.double(forKey: "timeout")).contains(Date().timeIntervalSince(sleepTime))
        && !devices.isEmpty
      {
        begin(true)
      }
    }
  }
  @objc nonisolated func audioChanged(_ note: Notification) {
    let name = note.name
    DispatchQueue.main.async { [weak self] in
      guard let self else { return }
      self.devices = Microphone.inputs
      guard self.live else { return }
      if !self.devices.contains(where: { $0.uniqueID == self.inputID })
        || name == AVCaptureSession.runtimeErrorNotification
      {
        self.halt()
        self.show("Mic unavailable", "Reconnect and start a new session")
      }
    }
  }
  func register() {
    keys.f6Enabled = prefs.bool(forKey: "f6")
    hotkeysReady = keys.install(prefs.integer(forKey: "hotkey"))
  }
  func diagnose() {
    permission = AXIsProcessTrusted()
    microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
    screen = CGPreflightScreenCaptureAccess()
    devices = Microphone.inputs
    keys.watch()
  }
  func requestMic() {
    if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
      AVCaptureDevice.requestAccess(for: .audio) { _ in DispatchQueue.main.async { self.diagnose() }
      }
    } else {
      privacy("Microphone")
    }
  }
  func privacy(_ kind: String) {
    if kind == "Accessibility" && !permission {
      let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
      _ = AXIsProcessTrustedWithOptions(options)
    } else if kind == "ScreenCapture" && !screen {
      _ = CGRequestScreenCaptureAccess()
    }
    if let url = URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_" + kind)
    {
      NSWorkspace.shared.open(url)
    }
  }
  func load(download: Bool = false) {
    guard test == nil, !busy, !live else { return }
    let useTDT = prefs.bool(forKey: "tdt")
    if !useTDT { stopRepair() }
    ready = false
    busy = true
    progress = 0
    model = download ? "Downloading and verifying…" : "Verifying local files…"
    stream = nil
    accurate = nil
    preload = Task {
      do {
        for (i, key) in (useTDT ? ["Model", "TDT"] : ["Model"]).enumerated() {
          try await Models.check(key, download: download) { fraction in
            DispatchQueue.main.async { self.progress = (Double(i) + fraction) / (useTDT ? 2 : 1) }
          }
        }
        model = "Warming local speech…"
        let asr = try await Models.warm()
        if useTDT { accurate = try await Models.tdt() }
        stream = asr
        ready = true
        prepareRepair()
        model = useTDT ? "Realtime + TDT ready" : "Realtime ready"
        if args.contains("--diagnostics") {
          print(
            "ready ms", (now() - started) * 1000, "AX", permission, "mic", microphone, "screen",
            screen, "hotkeys", hotkeysReady)
          fflush(stdout)
        }
      } catch { model = error.localizedDescription }
      busy = false
    }
  }
  func unload() {
    if live || busy { return }
    ready = false
    stream = nil
    accurate = nil
    stopRepair()
    model = "Unloaded · choose Load to warm speech"
  }
  func icon() {
    let live = self.live || test?.active == true
    item.button?.image = NSImage(
      systemSymbolName: live ? "waveform.circle.fill" : "waveform.circle",
      accessibilityDescription: "WhisperMouse")
    item.button?.contentTintColor = live ? .systemGreen : nil
    item.button?.toolTip = "WhisperMouse • " + (live ? "Listening" : model)
  }
  func menuNeedsUpdate(_ menu: NSMenu) {
    menu.removeAllItems()
    func add(_ text: String, _ selector: Selector?) {
      let entry = menu.addItem(withTitle: text, action: selector, keyEquivalent: "")
      entry.target = self
    }
    if let test {
      if test.active { add("Pause test", #selector(halt)) }
      add("Show 50-command test…", #selector(settings))
      add("Quit WhisperMouse", #selector(quit))
      return
    }
    add(
      live
        ? "● Listening" : "Hold " + Hotkeys.choices[prefs.integer(forKey: "hotkey")] + " to talk",
      nil)
    let key = keys.rightShiftEnabled ? "Right Shift" : "⌃⌥C"
    add((live ? "Pause listening    " : "Start conversation    ") + key, #selector(toggleSession))
    add("Emergency stop    ⌃⌥Esc", #selector(halt))
    menu.addItem(.separator())
    if !ready { add(model, nil) }
    if prefs.bool(forKey: "monitor") { add(timing, nil) }
    add("50-command test…", #selector(openPracticeTest))
    add(
      bench.active ? "Show browser task test…" : "Test 50 browser tasks…", #selector(openTaskBench))
    add("Settings…", #selector(settings))
    add("Quit WhisperMouse", #selector(quit))
  }
  @objc func quit() { NSApp.terminate(nil) }
  @objc func openTaskBench() {
    guard test == nil else { return }
    if !bench.active { halt() }
    bench.open(automatic: true)
  }
  @objc func openPracticeTest() {
    if let test {
      test.present()
      return
    }
    guard !busy else {
      show("Preparing speech", "Try again shortly")
      return
    }
    halt()
    window?.orderOut(nil)
    unload()
    let practiceWindow = PracticeSession()
    test = practiceWindow
    practiceWindow.inputChanged = { [weak self] in self?.icon() }
    practiceWindow.closed = { [weak self] in
      guard let self else { return }
      self.test = nil
      self.icon()
      self.settings()
      self.load()
    }
    practiceWindow.open()
  }
  @objc func settings() {
    if let test {
      test.present()
      return
    }
    diagnose()
    if window == nil {
      let w = NSWindow(
        contentRect: NSRect(x: 0, y: 0, width: 580, height: 558),
        styleMask: [.titled, .closable, .miniaturizable], backing: .buffered, defer: false)
      w.title = "WhisperMouse"
      w.contentView = NSHostingView(rootView: Settings(app: self))
      w.isReleasedWhenClosed = false
      w.center()
      window = w
    }
    NSApp.activate(ignoringOtherApps: true)
    window?.makeKeyAndOrderFront(nil)
  }
  func show(_ title: String, _ message: String) {
    state = title
    detail = message
    messageUntil = now() + (title.contains("confirm action") ? 12 : 2.3)
    refreshHUD()
  }
  func refreshHUD() {
    lastHUD = now()
    engine.overlay.status(state, detail, live: live, level: level)
  }
  func add(_ k: String, _ value: String) {
    let key = Parser.clean(k)
    guard !key.isEmpty, key.count <= 60, Parser.interrupt(key) == nil, key != "confirm action",
      !Parser.aliasPlan(Parser.clean(value)).isEmpty
    else { return }
    aliases[key] = value
    prefs.set(aliases, forKey: "aliases")
  }
  func remove(_ k: String) {
    aliases.removeValue(forKey: k)
    prefs.set(aliases, forKey: "aliases")
  }
  func spell(_ phrase: String, as written: String?) {
    guard Parser.validSpelling(phrase) else { return }
    if let written, !Parser.validSpelling(written) { return }
    spellings[phrase.lowercased()] = written
    prefs.set(spellings, forKey: "spellings")
  }
  @objc func toggleSession() {
    if let test {
      test.toggle()
      return
    }
    if live || engine.running || engine.motor.active { halt() } else { begin(true) }
  }
  func begin(_ conversation: Bool) {
    guard !bench.active, test == nil else { return }
    guard keys.registered(0), conversation || keys.registered(1) else {
      show(
        "Shortcut conflict",
        keys.registered(0) ? "Change your talk shortcut" : "Emergency stop unavailable")
      return
    }
    if live {
      halt()
      pressed = !conversation
    }
    guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
      settings()
      requestMic()
      return
    }
    guard let stream, ready else {
      if !busy { load() }
      show("Preparing speech", "Try again when ready")
      return
    }
    if !practice && !AXIsProcessTrusted() {
      settings()
      show("Enable Accessibility", "Or try practice mode")
      return
    }
    if !practice && !permission { diagnose() }
    if !practice && NSApp.isActive {
      window?.orderOut(nil)
      NSApp.hide(nil)
    }
    prepareRepair()
    engine.motor.speed = prefs.double(forKey: "speed")
    engine.motor.scrollSpeed = prefs.double(forKey: "scroll")
    engine.motor.ramp = prefs.double(forKey: "ramp")
    session += 1
    let version = session
    let prior = worker
    let finalizer = accurate
    prior?.cancel()
    let input = Microphone()
    let uid = prefs.string(forKey: "device") ?? ""
    inputID = uid.isEmpty ? AVCaptureDevice.default(for: .audio)?.uniqueID ?? "" : uid
    mic = input
    live = true
    continuous = conversation
    heard = ""
    suppressFinal = false
    lastSpeech = now()
    lastMic = now()
    level = 0
    icon()
    show("Starting microphone", conversation ? "Conversation" : "Hold to talk")
    let silence = Int(prefs.double(forKey: "silence"))
    let allowRepair = prefs.bool(forKey: "gpuSpeech") && SecondPass.installed
    let adaptive = prefs.bool(forKey: "adaptive")
    let threshold = Float(prefs.double(forKey: "threshold"))
    micStart = now()
    inputDelay = 0
    micLag = 0
    speechEnded = 0
    source.begin(front)
    firstFrame = false
    micStatus = "Starting microphone…"
    lastFinal = ""
    lastMeter = 0
    input.start(uid)
    worker = Task.detached(priority: .userInitiated) { [weak self] in
      await prior?.value
      if Task.isCancelled { return }
      await stream.reset()
      let decoder = StreamDecoder(stream, continuous: conversation, ms: silence)
      decoder.finalizer = finalizer
      decoder.adaptive = adaptive
      decoder.allowRepair = allowRepair
      decoder.voiceThreshold = threshold
      do {
        var lastMeter = 0.0
        var previous = ""
        var buffer = [Float]()
        for try await frame in input.frames {
          try Task.checkCancellation()
          // Process predictable 20 ms frames even when Bluetooth delivers larger packets.
          if now() - frame.arrival > 1 { throw Fault("Microphone fell behind. Please restart.") }
          buffer += frame.samples
          while buffer.count >= 320 {
            let pcm = Array(buffer.prefix(320))
            buffer.removeFirst(320)
            let previousVoice = decoder.voice
            let final = try await decoder.feed(pcm)
            if previousVoice == 0 && decoder.voice > 0 {
              let capturedAt = frame.captureStart(bufferedSamples: buffer.count + pcm.count)
              await self?.newSpeech(version, capturedAt: capturedAt)
            }
            let tailMs = Double(buffer.count) / 16
            let endTime = frame.arrival - (frame.lag + tailMs + decoder.lastPause) / 1000
            if decoder.text != previous || now() - lastMeter > 0.09 || final != nil {
              lastMeter = now()
              previous = decoder.text
              await self?.receive(
                version, decoder.text, Double(decoder.level), final, frame.lag, decoder.lastPause,
                decoder.lastFlush, final != nil ? decoder.repairSamples : [], endTime)
              if final != nil { decoder.repairSamples = [] }
            }
          }
        }
        if !buffer.isEmpty && !conversation { _ = try await decoder.feed(buffer) }
        try Task.checkCancellation()
        let result = conversation ? "" : try await decoder.finalize()
        await self?.finished(version, result, nil, decoder.repairSamples, decoder.lastFlush)
      } catch {
        if !Task.isCancelled { await self?.finished(version, "", error.localizedDescription) }
      }
    }
    timeout?.invalidate()
    timeout = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
      Task { @MainActor in
        guard let self, self.live else { return }
        if now() - self.lastSpeech > self.prefs.double(forKey: "timeout")
          || now() - self.lastMic > 6
        {
          self.halt()
          self.micStatus = "Input or speech timed out"
          self.show("Paused", "Session timed out")
        }
      }
    }
  }
  func newSpeech(_ version: Int, capturedAt: Double?) {
    guard version == session else { return }
    gpuCorrection?.cancel()
    gpuCorrection = nil
    if engine.planner != nil { engine.cancel() }
    source.begin(front, capturedAt: capturedAt, approval: engine.pending)
    heard = ""
    if practice { lastFinal = "" }
  }
  func receive(
    _ version: Int, _ partial: String, _ amplitude: Double, _ final: String?, _ lag: Double,
    _ pause: Double, _ flush: Double, _ pcm: [Float], _ endTime: Double
  ) {
    guard version == session else { return }
    lastMic = now()
    level = amplitude
    if !firstFrame {
      firstFrame = true
      inputDelay = (now() - micStart) * 1000
      micStatus = String(format: "Input ready in %.0f ms", inputDelay)
    }
    micLag = max(0, min(300, lag))
    if now() - lastMeter > 0.3 {
      lastMeter = now()
      micStatus = String(
        format: "%.0f dB  ·  capture %.0f ms", 20 * log10(max(level, 0.000001)), lag)
    }
    if final != nil {
      speechEnded = endTime
      recognizerTiming = String(format: "%.0f ms pause  ·  %.0f ms recognition", pause, flush)
    }
    if let final {
      if (!final.isEmpty || !pcm.isEmpty)
        && (!suppressFinal || Parser.interrupt(Parser.clean(final)) == .pause)
      {
        resolveSpeech(final, pcm: pcm)
      }
      suppressFinal = false
    } else if !partial.isEmpty && heard != partial {
      heard = partial
      lastSpeech = now()
      if !practice, let signal = Parser.earlyInterrupt(partial, active: engine.automation) {
        if suppressFinal && signal == .stop { return }
        suppressFinal = true
        if signal == .pause {
          halt()
          return
        }
        engine.accept("stop", aliases: [:])
      } else if !practice && !suppressFinal && source.accepts(front, text: partial) {
        engine.partial(partial)
      }
    }
    if state == "Starting microphone"
      || (now() > messageUntil && engine.pending == nil && !engine.running)
    {
      state = practice ? "Practice" : "Listening"
      detail = ""
    }
    if now() > messageUntil && !partial.isEmpty && !engine.running
      && prefs.bool(forKey: "transcript")
      && engine.pending == nil
    {
      detail = partial
    }
    if live && now() - lastHUD > 0.075 { refreshHUD() }
  }
  func normalizeSpeech(_ text: String) -> String {
    let correcting =
      !practice && engine.pending == nil && !engine.context.recent.isEmpty
      && engine.owner == front && now() - engine.context.touched < 20
    return Parser.corrected(
      text,
      numbered: !engine.grid.isEmpty || !engine.choices.isEmpty || expectingNumber,
      moving: engine.motor.active, french: prefs.bool(forKey: "french"),
      correctingTarget: correcting)
  }
  func route(_ text: String) {
    let raw = normalizeSpeech(text)
    if continuous && speechEnded > 0 {
      let elapsed = (now() - speechEnded) * 1000
      if (0...5000).contains(elapsed) {
        recognizerTiming += String(format: "  ·  %.0f ms to plan", elapsed)
      }
    }
    heard = text
    lastFinal = text
    lastSpeech = now()
    if practice {
      let command = Parser.parse(raw, aliases: aliases)
      if practiceStep < exercises.count && command != [.pause] {
        let prompt = exercises[practiceStep]
        if command == Parser.parse(prompt) {
          practiceStep += 1
          coaching = "Matched “" + prompt + "”"
        } else {
          missed += 1
          coaching = "Try “" + prompt + "” again or save a correction."
        }
      }
      if command == [.pause] {
        halt()
        return
      }
      show(
        command.isEmpty ? "Try again" : "Practice",
        prefs.bool(forKey: "transcript") ? text : "Recognized")
      return
    }
    guard source.accepts(front, text: raw) else {
      show("App changed", "Repeat the command")
      return
    }
    show("Acting", prefs.bool(forKey: "transcript") ? raw : "")
    engine.accept(raw, aliases: aliases, approvalID: source.takeApprovalID())
  }
  func finished(
    _ version: Int, _ final: String, _ failure: String?, _ pcm: [Float] = [], _ flush: Double = 0
  ) {
    guard version == session else { return }
    mic?.stop()
    mic = nil
    worker = nil
    timeout?.invalidate()
    live = false
    icon()
    if !continuous && firstFrame {
      recognizerTiming = String(
        format: "%.0f ms mic startup  ·  %.0f ms recognition", inputDelay, flush)
    }
    if let failure {
      micStatus = failure
      engine.cancel()
      show("Paused", failure)
    } else if !firstFrame {
      micStatus = "Input wasn’t ready. Wait for Listening, then speak."
      show("Try again", micStatus)
    } else if (!final.isEmpty || !pcm.isEmpty)
      && (!suppressFinal || Parser.interrupt(Parser.clean(final)) == .pause)
    {
      resolveSpeech(final, pcm: pcm)
    } else {
      show("Ready", suppressFinal ? "Stopped" : "No speech detected")
    }
  }
  func release() {
    guard live else { return }
    // Give Bluetooth packets already in flight a chance to arrive before flushing.
    mic?.stop(tail: max(0.105, (micLag + 45) / 1000))
    timeout?.invalidate()
    show("Finishing", "")
  }
  @objc func halt() {
    bench.stop()
    test?.pause()
    engine.forget()
    gpuCorrection?.cancel()
    gpuCorrection = nil
    session += 1
    worker?.cancel()
    if let ending = worker {
      let v = session
      Task {
        await ending.value
        if v == session { worker = nil }
      }
    }
    mic?.stop()
    mic = nil
    timeout?.invalidate()
    live = false
    continuous = false
    pressed = false
    heard = ""
    level = 0
    lastFinal = ""
    micStatus = ""
    icon()
    show("Paused", "")
  }
}
