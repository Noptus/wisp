import AppKit

extension Action {
  var code: String {
    switch self {
    case .target(let q, let g): return "target:\(q):\(g.rawValue)"
    case .number(let n, let g): return "number:\(n):\(g.rawValue)"
    case .relative(let q, let g): return "relative:\(q):\(g.rawValue)"
    case .click(let g): return "click:" + g.rawValue
    case .show(let m): return "show:" + m.rawValue
    case .key(let k): return "key:" + k.rawValue
    case .motion(let x, let y, let small): return "motion:\(x),\(y)" + (small ? ":small" : "")
    case .scroll(let d, let small): return "scroll:\(d)" + (small ? ":small" : "")
    case .speed(let v): return "speed:\(v)"
    case .precision(let on): return "precision:\(on)"
    case .window(let s): return "window:" + s
    case .launch(let s): return "launch:" + s
    case .website(let s): return "website:" + s
    case .type(let s, let enter): return (enter ? "search:" : "type:") + s
    case .repeatLast(let n): return "repeat:\(n)"
    case .pdf(let n): return "pdf:\(n)"
    default: return category
    }
  }
}

enum Tests {
  static func verify(_ condition: Bool, _ what: String) throws {
    if !condition { throw Fault("Failed: " + what) }
  }
  static func expected() throws -> [String: String] {
    let data = try String(contentsOfFile: "Benchmarks/commands.tsv", encoding: .utf8)
    return Dictionary(
      uniqueKeysWithValues: data.split(separator: "\n").map { row in
        let parts = row.components(separatedBy: "\t")
        return (parts[0], parts[1])
      })
  }
  static func code(_ s: String) -> String {
    let plan = Parser.parse(s)
    return plan.isEmpty ? "none" : plan.map(\.code).joined(separator: "|")
  }
  static func score(_ path: String) throws {
    let truth = try expected()
    var hits = 0
    var commands = 0
    var background = 0
    var falseAlarms = 0
    var wrong = 0
    let rows = try String(contentsOfFile: path, encoding: .utf8).components(separatedBy: "\n")
    for r in rows where r.hasPrefix("clip\t") {
      let cols = r.components(separatedBy: "\t")
      guard cols.count >= 3, let expected = truth[cols[1]] else { throw Fault("Unexpected clip") }
      let codes = cols[2].components(separatedBy: " | ").map(code)
      let result = codes.allSatisfy { $0 == "none" } ? "none" : codes.joined(separator: "|")
      if expected == "none" {
        background += 1
        if result != "none" { falseAlarms += 1 }
      } else {
        commands += 1
        if result == expected { hits += 1 } else if result != "none" { wrong += 1 }
      }
      if result != expected { print("miss", cols[1], "→", cols[2], "→", result) }
    }
    try verify(commands > 0, "empty replay")
    print(
      "Exact command plans \(hits)/\(commands), wrong nonempty \(wrong), background activations \(falseAlarms)/\(background)"
    )
  }
  static func fixture(_ name: String, _ x: Int, _ y: Int) -> Target {
    Target(pid: 7, name: name, role: "AXLink", rect: CGRect(x: x, y: y, width: 160, height: 24))
  }
  static func checkVoiceApproval() throws {
    let first = Approval(pid: 11, operation: .teach("", ""), presentedAt: 100)
    let next = Approval(pid: 11, operation: .teach("", ""), presentedAt: 101)
    let packet = Microphone.Frame(samples: [], arrival: 100.15, lag: 120)
    var source = SpeechSource()
    // The callback arrived after presentation, but the first chunk began earlier.
    source.begin(11, capturedAt: packet.captureStart(bufferedSamples: 640), approval: first)
    try verify(source.takeApprovalID() == nil, "pre-prompt audio")
    source.begin(11, approval: first)
    try verify(source.takeApprovalID() == nil, "no voice timestamp")
    source.begin(11, capturedAt: 100.5)
    try verify(!first.permits(source.takeApprovalID(), in: 11, at: 101), "no prompt at onset")
    source.begin(11, capturedAt: packet.captureStart(bufferedSamples: 320), approval: first)
    try verify(source.accepts(11, text: "confirm"), "partial recognition")
    let id = source.takeApprovalID()
    try verify(first.permits(id, in: 11, at: 101), "same approval from speech to final")
    try verify(source.takeApprovalID() == nil, "voice binding consumed once")
    try verify(!next.permits(id, in: 11, at: 102), "replaced prompt in same app")
    try verify(!first.permits(id, in: 12, at: 101), "wrong foreground app")
    try verify(!first.permits(id, in: 11, at: 112), "expired before final")
    source.begin(11, capturedAt: 101, approval: first)
    source.changed()
    try verify(source.takeApprovalID() == nil, "away and back invalidates approval")
    source.begin(11, capturedAt: 101, approval: first)
    source.begin(11)
    try verify(source.takeApprovalID() == nil, "new session invalidates approval")
  }
  @MainActor static func check() async throws {
    try verify(Hotkeys.checkRightShiftGesture(), "tap Right Shift, reject typing and chords")
    try verify(
      Parser.parse("Open 5. In a new tab.") == [.number(5, .newTab)]
        && Parser.parse("Pause. Listening.") == [.pause]
        && Parser.parse("Click. Confirm action.") != [.confirm], "bounded continuation punctuation")
    try BrowserLaunch.check()
    try TaskPlan.check()
    try ReviewedPlan.check()
    try BrowserOracle.check()
    try TaskScore.check()
    try verify(try TaskExample.list(2).count == 100, "planner tasks")
    try Goal.check()
    try VideoResults.check()
    try GoalRoute.check()
    try await Readiness.check()
    print("Goal routing, URL validation, readiness and cancellation passed")
    try checkPracticeRun()
    try checkPracticeReport()
    print("50-command practice and report tests passed")
    let truth = try expected()
    var latencies = [Double]()
    var errors = 0
    for (utterance, expected) in truth {
      for i in 0..<20 {
        let t = now()
        let result = Parser.parse(utterance)
        latencies.append((now() - t) * 1000)
        let actual = result.isEmpty ? "none" : result.map(\.code).joined(separator: "|")
        if i == 0 && actual != expected {
          print(utterance, actual, expected)
          errors += 1
        }
      }
    }
    print("Commands", truth.count - errors, "/", truth.count)
    report("Routing", latencies)
    let a = fixture("First page", 0, 10)
    let b = fixture("Second page", 0, 60)
    let c = fixture("Third page", 0, 120)
    var context = Context()
    var memory = SessionMemory()
    let key = SceneKey(pid: 7, window: 1)
    let (index, all) = Ranking.ordinal("second result", [a, b])!
    context.record(all[index], ordered: all)
    context.movement = .scroll(-1, false)
    context.speed = 1.5
    memory.save(context, for: key, time: 12)
    try verify(
      memory.restore(SceneKey(pid: 7, window: 2), time: 13).recent.isEmpty, "window isolation")
    try verify(
      memory.restore(SceneKey(pid: 8, window: 1), time: 14).recent.isEmpty, "app isolation")
    context = memory.restore(key, time: 15)
    context.back()
    try verify(
      context.resolve("other one", in: [a, b]).first?.name == a.name,
      "second result, Back, other one")
    try verify(context.resolve("one below", in: [a, b, c]).first?.name == c.name, "below")
    try verify(
      context.movement == .scroll(-1, false) && context.speed == 1.5, "return and continue")
    try verify(context.resolve("it", in: [a, c]).isEmpty, "stale target")
    try verify(context.resolve("it", in: [b, b]).count == 2, "ambiguous")
    let moved = fixture("Second page", 120, 80)
    try verify(
      context.resolve("it", in: [a, moved]).first?.rect == moved.rect, "reacquire after layout")
    try verify(
      context.resolve("further", in: [a, b, c]).isEmpty, "movement never selects a neighbor")
    try verify(context.resolve("other one", in: [a, c]).isEmpty, "missing reference")
    try verify(
      Action.scroll(1, false).needsScene && Action.key(.zoomIn).needsScene,
      "attach movement to scene")
    var origin = SpeechSource()
    origin.begin(11)
    try verify(origin.accepts(11, text: "click") && !origin.accepts(12, text: "click"), "origin")
    origin.changed()
    try verify(
      !origin.accepts(11, text: "confirm action"), "reject stale confirmation after switching back")
    try verify(origin.accepts(12, text: "stop"), "stop across activation")
    try verify(memory.restore(key, time: 160).recent.isEmpty, "expiry")
    try checkVoiceApproval()
    try verify(
      Parser.parse("scroll to the comments") == [.comments] && AX.isComments("1,237 Comments"),
      "bounded comments")
    let query = "Search for Café whisper mouse."
    try verify(
      Parser.preservingText(
        Parser.parse(query), original: query, spellings: ["whisper mouse": "WhisperMouse"]) == [
          .type("Café WhisperMouse", true)
        ], "typed spelling and accents")
    try verify(
      Parser.parse("type coffee and then click") == [.type("coffee and then click", false)],
      "dictation is literal")
    try verify(!Parser.validSpelling("code 123456"), "reject sensitive spelling")
    try verify(
      Parser.parse("stow", aliases: ["stow": "stop"]) == [.stop], "learn a stop correction")
    try verify(Parser.parse("stop", aliases: ["stop": "click"]) == [.stop], "reserved interrupts")
    try verify(
      Parser.parse("hey", aliases: ["hey": "confirm action"]).isEmpty, "no confirmation via alias")
    try verify(!Action.click(.single).replayable && !Action.confirm.replayable, "no stale click")
    for name in [
      "Buy", "Send", "Delete", "Transfer", "Change Security", "Submit", "Post", "Pay now",
    ] {
      try verify(fixture(name, 0, 0).needsConfirmation, "gated " + name)
    }
    for text in [
      "click", "confirm action", "click send", "open Safari", "type hi",
      "when I say home open Safari", "scroll down and slower", "seven",
    ] {
      try verify(
        !SecondPass.safeRepair(text, grid: false, moving: false), "restrict secondary transcripts")
    }
    try verify(
      Parser.earlyInterrupt("cancel", active: false) == nil
        && Parser.earlyInterrupt("cancel", active: true) == .stop, "early stop when active")
    try verify(
      !SecondPass.needsRepair(
        "Cancel the order.", corrected: "cancel the order", aliases: [:], pcm: [0.1]),
      "do not shorten background dialogue")
    try verify(SecondPass.safeRepair("stop", grid: false, moving: true), "GPU stop")
    try verify(SecondPass.safeRepair("seven", grid: true, moving: false), "GPU grid digit")
    try verify(
      Parser.corrected("to", numbered: true, moving: false, french: false) == "two",
      "grid homophone")
    try verify(
      Parser.corrected("to", numbered: false, moving: false, french: false) == "to",
      "contextual only")
    try verify(
      Parser.corrected("affiche la grille", numbered: false, moving: false, french: true)
        == "show grid", "French")
    func withTarget(_ s: String, moving: Bool = false) -> [Action] {
      Parser.parse(
        Parser.corrected(s, numbered: false, moving: moving, french: false, correctingTarget: true))
    }
    try verify(
      withTarget("Know the one above.") == [.relative("one above", .single)]
        && withTarget("Know the one below.") == [.relative("one below", .single)],
      "relative correction after a target")
    try verify(
      Parser.parse("Know the one below.").isEmpty
        && withTarget("Know the one below.", moving: true).isEmpty
        && withTarget("Know the one below me").isEmpty && withTarget("Know click").isEmpty
        && withTarget("Yeah").isEmpty && withTarget("Okay").isEmpty
        && withTarget("Know the other one and click").isEmpty, "no broad homophone substitutions")
    let display = CGRect(x: -1920, y: -240, width: 1920, height: 1080)
    let cell = display.cell(6).cell(2).cell(9)
    try verify(display.contains(cell) && cell.center.x < 0, "negative display origin")
    var list = (0..<180).map { fixture("Open item \($0)", $0 * 10, 20) }
    list.append(fixture("Settings", 10, 70))
    var cached = [Double]()
    for _ in 0..<100 {
      let t = now()
      let matches = Ranking.matches("setings", list)
      cached.append((now() - t) * 1000)
      try verify(matches.count == 1 && matches[0].name == "Settings", "fuzzy ranking")
    }
    report("Cached ranking, 181 simulated controls", cached)
    try verify(
      Ranking.matches("settings", Array(repeating: list.last!, count: 2)).count == 2,
      "duplicate label")
    let motor = Motor(simulate: true)
    var stops = [Double]()
    for _ in 0..<300 {
      motor.begin(1, 1, 0, false)
      motor.click(.drag, at: .zero)
      let t = now()
      motor.stop()
      stops.append((now() - t) * 1000)
      try verify(!motor.active, "drag release")
    }
    report("Motor cancellation, simulated events", stops)
    let engine = Engine()
    var stale = 0
    for _ in 0..<100 {
      let version = engine.serial
      let late = Task { @MainActor in
        _ = await background { Thread.sleep(forTimeInterval: 0.001) }
        if !Task.isCancelled && engine.serial == version { stale += 1 }
      }
      engine.work = late
      await Task.yield()
      engine.cancel()
      await late.value
    }
    try verify(stale == 0, "delayed inference after stop")
    print("100 cancellation races passed")
    try verify(errors == 0, "routing")
  }
}
