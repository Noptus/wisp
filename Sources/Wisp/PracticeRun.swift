import Foundation

struct PracticeTrial: Identifiable {
  let id: Int
  let expected: String
  let heard: String
  let original: String?
  let matched: Bool
  let elapsedMS: Double?
  let source: String
  let skipped: Bool
}

/// One in-memory run. Score the routed action plan, so "2" and "two" agree.
struct PracticeRun {
  static let prompts: [String] = [
    "Stop", "Click", "Two", "Six", "Seven",
    "Nine", "Show grid", "Show numbers", "Move left", "Scroll down",
    "Faster", "Slower", "There", "Double click", "Go back",
    "Open Safari", "Go to YouTube", "Select the search bar",
    "Search for the history of the Roman Empire", "Open the second video",
    "No, the other one", "Full screen", "Skip forward a little", "Pause", "Play",
    "Scroll down to the comments", "A little further", "Stop", "Show links",
    "Open five in a new tab",
    "Previous tab", "Click the blue button", "No, the one below",
    "Move slightly to the right", "There",
    "Click", "Go diagonally down right", "Half speed", "Freeze", "Right click",
    "Open Finder", "Go to Downloads", "Select the three most recent PDFs",
    "Put this window on the left", "Open Preview on the right",
    "Show grid", "Six", "Two", "Nine", "Click",
  ]

  private(set) var rows: [PracticeTrial] = []
  private(set) var falseStarts = 0

  init() {}

  // Recreate the scene implied by the preceding prompts even if recognition missed a step.
  // Never send the expected word to a decoder.
  var correctingTarget: Bool {
    guard let last = rows.last, last.matched else { return false }
    if case .target = Parser.parse(last.expected).last { return true }
    return false
  }
  var gridActive: Bool {
    for row in rows.reversed() {
      switch Parser.parse(row.expected).first {
      case .number: continue
      case .show(.grid): return true
      default: return false
      }
    }
    return false
  }
  var moving: Bool {
    for row in rows.reversed() {
      switch Parser.parse(row.expected).first {
      case .speed: continue
      case .motion(_, _, false), .scroll(_, false), .comments: return true
      default: return false
      }
    }
    return false
  }

  var complete: Bool { rows.count == Self.prompts.count }
  var next: String? { complete ? nil : Self.prompts[rows.count] }
  var matched: Int { rows.filter(\.matched).count }
  var canRejectNoise: Bool { rows.last?.skipped == false }
  var falseStartSummary: String { "\(falseStarts) false start\(falseStarts == 1 ? "" : "s")" }

  /// Skips count toward progress. Timing covers all measured attempts, including misses.
  var summary: String {
    var parts = [
      "\(matched)/\(rows.count) matched", "\(rows.filter(\.skipped).count) skipped",
      falseStartSummary,
    ]
    let times = rows.compactMap(\.elapsedMS).sorted()
    if let worst = times.last {
      func quantile(_ p: Double) -> Double {
        times[Int(ceil(p * Double(times.count))) - 1]
      }
      parts.append(
        String(format: "p50 %.0f · p95 %.0f · max %.0f ms", quantile(0.5), quantile(0.95), worst))
    }
    return parts.joined(separator: " · ")
  }

  mutating func record(
    heard: String, plan: [Action], elapsedMS: Double?, source: String, original: String? = nil
  ) {
    guard let expected = next else { return }
    // Either version can contain fragments of a private utterance. Discard both together.
    let redact = Parser.sensitive(heard) || original.map(Parser.sensitive) == true
    let time = elapsedMS.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
    rows.append(
      PracticeTrial(
        id: rows.count + 1, expected: expected, heard: redact ? "[redacted]" : heard,
        original: redact ? nil : original,
        matched: !redact && !plan.isEmpty && plan == Parser.parse(expected),
        elapsedMS: time, source: source, skipped: false))
  }

  mutating func skip() {
    guard let expected = next else { return }
    rows.append(
      PracticeTrial(
        id: rows.count + 1, expected: expected, heard: "", original: nil, matched: false,
        elapsedMS: nil, source: "", skipped: true))
  }

  mutating func undo() {
    _ = rows.popLast()
  }

  /// Keep only a count. Neither transcript, score nor latency survives rejection.
  mutating func rejectNoise() {
    guard canRejectNoise else { return }
    undo()
    falseStarts += 1
  }
}

extension Tests {
  static func checkPracticeRun() throws {
    let prompts = PracticeRun.prompts
    try verify(prompts.count == 50, "practice length")
    var run = PracticeRun()
    run.undo()
    run.rejectNoise()
    try verify(run.falseStarts == 0 && !run.canRejectNoise, "empty practice noise rejection")
    try verify(run.rows.isEmpty && !run.complete && run.next == "Stop", "practice start")
    run.record(heard: "Stop", plan: [.stop], elapsedMS: 999, source: "TDT")
    run.rejectNoise()
    run.record(heard: "noise", plan: [], elapsedMS: 888, source: "GPU", original: "raw")
    run.rejectNoise()
    try verify(
      run.rows.isEmpty && run.matched == 0 && run.next == "Stop" && run.falseStarts == 2
        && run.summary == "0/0 matched · 0 skipped · 2 false starts",
      "rejected matches and misses restore prompt and remove timings")
    run.record(heard: "Freeze", plan: [.stop], elapsedMS: 210, source: "GPU", original: "Free")
    try verify(
      run.matched == 1 && run.rows.first?.original == "Free", "practice action equivalence")
    run.record(heard: "Double click", plan: [.click(.double)], elapsedMS: 435, source: "TDT")
    try verify(run.next == "Two" && run.matched == 1, "practice miss advances once")
    run.skip()
    run.rejectNoise()
    try verify(!run.canRejectNoise && run.falseStarts == 2, "manual skip is not noise")
    try verify(run.rows.last?.skipped == true && run.next == "Six", "practice skip")
    try verify(run.summary.contains("p50 210 · p95 435 · max 435 ms"), "practice timing")
    run.undo()
    try verify(run.falseStarts == 2, "ordinary undo leaves false starts unchanged")
    run.record(heard: "2", plan: Parser.parse("2"), elapsedMS: nil, source: "TDT")
    try verify(run.rows.last?.id == 3 && run.matched == 2, "practice retry")
    run.record(heard: "My password", plan: [], elapsedMS: -1, source: "TDT", original: "private")
    run.record(heard: "private", plan: [], elapsedMS: .nan, source: "GPU", original: "Code 123456")
    try verify(
      run.rows.suffix(2).allSatisfy {
        $0.heard == "[redacted]" && $0.original == nil && $0.elapsedMS == nil
      },
      "practice discards both versions of sensitive input")
    run = PracticeRun()
    try verify(run.falseStarts == 0, "new run clears false starts")
    for (index, prompt) in prompts.enumerated() {
      let plan = Parser.parse(prompt)
      try verify(
        !plan.isEmpty && !plan.contains(.pause) && !plan.contains(.confirm)
          && !Parser.sensitive(prompt),
        "practice prompt \(index + 1)")
      try verify(run.next == prompt, "practice order")
      if index == 10 || index == 12 { try verify(run.moving, "continuous movement context") }
      if index == 13 { try verify(!run.moving, "stopped context") }
      if (46...49).contains(index) { try verify(run.gridActive, "grid context") }
      run.record(heard: prompt, plan: plan, elapsedMS: nil, source: "test")
      try verify(run.rows.last?.id == index + 1, "practice numbering")
    }
    run.skip()
    run.record(heard: "late", plan: [], elapsedMS: nil, source: "test")
    try verify(
      run.complete && run.next == nil && run.matched == 50 && run.rows.count == 50, "practice limit"
    )
    run.undo()
    try verify(
      !run.complete && run.next == prompts.last && run.matched == 49, "undo after completion")
    run.record(heard: "Click", plan: [.click(.single)], elapsedMS: 100, source: "TDT")
    run.rejectNoise()
    try verify(
      !run.complete && run.next == prompts.last && run.matched == 49 && run.falseStarts == 1,
      "reject noise after completion")
  }
}
