import AppKit

/// Exercise the production router and event driver on fixed commands in our own window.
/// A physical event, loss of focus or mismatched replay aborts the remaining actions.
@MainActor final class ControlLab: NSObject {
  let engine = Engine()
  let keys = Hotkeys()
  let text = NSTextField()
  let scroll = NSScrollView()
  let window: NSWindow
  var hits = 0
  var issue = ""
  var interrupted = false
  var times = [String: [Double]](), voiceTimes = [Double](), combined = [Double]()
  var voice: LabVoice?
  var clips: URL?
  let button = NSButton()

  init(_ w: NSWindow) {
    window = w
    super.init()
  }
  @objc private func received() {
    hits += 1
    button.title = "Settings"
    button.needsDisplay = true
    window.displayIfNeeded()
  }
  private func focused() throws {
    guard !interrupted, window.isKeyWindow, front == getpid() else {
      throw Fault("Practice window lost focus or manual input took over")
    }
    guard issue.isEmpty else { throw Fault(issue) }
  }
  private func command(_ phrase: String, name: String? = nil, until: () -> Bool) async throws {
    try focused()
    var utterance = phrase
    var voiceMS: Double?
    if let voice, let clips {
      let result = try await voice.replay(phrase, directory: clips)
      guard Parser.parse(result.text) == Parser.parse(phrase) else {
        throw Fault("Replay mismatch")
      }
      utterance = result.text
      voiceMS = result.ms
    }
    try focused()
    let started = now()
    engine.accept(utterance, aliases: [:])
    while !until() {
      try focused()
      if now() - started > 1.8 { throw Fault("No expected UI change for \(phrase)") }
      try await Task.sleep(for: .milliseconds(2))
    }
    window.displayIfNeeded()
    let elapsed = (now() - started) * 1000
    times[name ?? phrase, default: []].append(elapsed)
    if let voiceMS {
      combined.append(voiceMS + elapsed)
      voiceTimes.append(voiceMS)
      print(
        String(
          format: "Synthetic %@ recognition %.1f UI %.1f combined %.1f ms", phrase, voiceMS,
          elapsed, voiceMS + elapsed))
    }
    try focused()
  }
  private func exercise() async throws {
    text.stringValue = ""
    window.makeFirstResponder(nil)
    let initial = hits
    try await command("click Settings") { self.hits == initial + 1 }
    try await command("select the search bar") { self.text.currentEditor() != nil }
    try await command("type local voice control") { self.text.stringValue == "local voice control" }
    guard hits == initial + 1, text.stringValue == "local voice control" else {
      throw Fault("Duplicate command")
    }
    window.makeFirstResponder(nil)
    let point = window.convertToScreen(scroll.frame).flipped.center
    engine.motor.move(to: point)
    try await Task.sleep(for: .milliseconds(60))
    try focused()
    guard pointer.distance(point) < 3, await background({ AX.hit(point, pid: getpid()) != nil })
    else {
      throw Fault("Pointer outside test area")
    }
    let top = scroll.contentView.bounds.origin.y
    engine.motor.scale = 1
    try await command("scroll down") { self.scroll.contentView.bounds.minY > top }
    let scrolled = scroll.contentView.bounds.minY
    try await command("faster") {
      self.engine.motor.scale > 1 && self.scroll.contentView.bounds.minY > scrolled
    }
    try await command("stop", name: "stop scroll") { !self.engine.motor.active }
    try await Task.sleep(for: .milliseconds(75))
    let resting = scroll.contentView.bounds.minY
    try await Task.sleep(for: .milliseconds(80))
    guard scroll.contentView.bounds.minY == resting else {
      throw Fault("Unexpected scroll after stop")
    }
    engine.motor.scale = 1
    engine.motor.speed = 70
    try await command("move right") { pointer.x > point.x + 0.1 }
    try await command("stop", name: "stop pointer") { !self.engine.motor.active }
    try await Task.sleep(for: .milliseconds(70))
    let stopped = pointer
    try await Task.sleep(for: .milliseconds(75))
    guard pointer.distance(stopped) < 1, hits == initial + 1, stopped.x > point.x else {
      throw Fault("Unexpected pointer movement or duplicate action")
    }
    let original = window.frame
    guard let screen = window.screen else { throw Fault("No screen") }
    let expected = screen.visibleFrame
    try await command("move window left") {
      abs(self.window.frame.minX - expected.minX) < 5
        && abs(self.window.frame.width - expected.width / 2) < 5
    }
    try focused()
    window.setFrame(original, display: true)
    await engine.index.clear()
  }
  func run(clips: URL?) async throws {
    let saved = pointer
    let frame = window.frame
    defer {
      engine.forget()
      if !interrupted, front == getpid() { engine.motor.move(to: saved) }
      window.setFrame(frame, display: true)
    }
    window.styleMask.insert(.resizable)
    let view = NSView(frame: window.contentView!.bounds)
    window.contentView = view
    button.title = "Settings"
    button.frame = CGRect(x: 24, y: 270, width: 180, height: 44)
    button.target = self
    button.action = #selector(received)
    text.placeholderString = "Search"
    text.setAccessibilityLabel("Search")
    text.frame = CGRect(x: 230, y: 278, width: 320, height: 26)
    scroll.frame = CGRect(x: 24, y: 25, width: 520, height: 215)
    scroll.hasVerticalScroller = true
    let document = NSTextView(frame: CGRect(x: 0, y: 0, width: 500, height: 12000))
    document.isEditable = false
    document.isSelectable = false
    document.string = (1...500).map { "Local test line \($0)" }.joined(separator: "\n")
    scroll.documentView = document
    view.addSubview(button)
    view.addSubview(text)
    view.addSubview(scroll)
    window.displayIfNeeded()
    engine.owner = getpid()
    engine.notify = { [weak self] title, message in
      if title == "Stopped" && !message.isEmpty || title.contains("confirm") {
        self?.issue = title + " " + message
      }
    }
    keys.takeover = { [weak self] in
      self?.interrupted = true
      self?.engine.cancel()
    }
    keys.rightShiftTap = keys.takeover
    keys.press = { [weak self] id, down in if id == 0 && down { self?.keys.takeover?() } }
    _ = keys.install(0)
    keys.watch()
    guard keys.registered(0) else {
      throw Fault("Emergency shortcut unavailable. Quit the menu app first.")
    }
    print(keys.rightShiftStatus)
    try await Task.sleep(for: .milliseconds(140))
    for _ in 0..<5 { try await exercise() }
    print(
      "Fixed text commands 45/45, button callbacks \(hits)/5, scroll and pointer stable after stop")
    for key in times.keys.sorted() { report("Text to state · " + key, times[key]!) }
    if let clips {
      let decoder = LabVoice()
      try await decoder.warm()
      self.clips = clips
      voice = decoder
      try await exercise()
      print("Synthetic replay through native controls 9/9")
      report("Synthetic speech end to final", voiceTimes)
      report("Synthetic speech end to UI state", combined)
    }
  }
}
