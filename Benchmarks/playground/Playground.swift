import AppKit
import WebKit

// Standalone build, no microphone, FluidAudio, hotkey monitor or desktop event driver.
func now() -> Double { ProcessInfo.processInfo.systemUptime }
struct Fault: Error, CustomStringConvertible {
  let description: String
  init(_ text: String) { description = text }
}

private struct Item: Decodable {
  let name, role: String
  let x, y, width, height: Double
  var target: Target {
    Target(
      pid: getpid(), name: name, role: role,
      rect: CGRect(x: x, y: y, width: width, height: height))
  }
}

@main @MainActor
struct Playground {
  let view: WKWebView
  let folder = URL(fileURLWithPath: "Benchmarks/playground", isDirectory: true)
  var checks = 0
  var activations = 0
  var timings = [Double]()
  var layouts = Set<[String]>()

  static func main() {
    let app = NSApplication.shared
    app.setActivationPolicy(.prohibited)
    Task { @MainActor in
      do {
        var demo = Playground()
        try await demo.run()
        exit(0)
      } catch {
        fputs("Playground failed: \(error)\n", stderr)
        exit(1)
      }
    }
    app.run()
  }

  init() {
    let config = WKWebViewConfiguration()
    config.websiteDataStore = .nonPersistent()
    view = WKWebView(frame: CGRect(x: 0, y: 0, width: 1160, height: 960), configuration: config)
  }

  func read<T: Decodable>(_ expression: String) async throws -> T {
    guard let value = try await view.evaluateJavaScript("JSON.stringify(\(expression))") as? String
    else {
      throw Fault("No response to \(expression)")
    }
    return try JSONDecoder().decode(T.self, from: Data(value.utf8))
  }

  func list() async throws -> [Target] {
    let rows: [Item] = try await read("testPage.visible()")
    return rows.map(\.target).sorted { ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX) }
  }

  func waitFor(_ expression: String, _ expected: String) async throws {
    for _ in 0..<120 {
      let actual: String = try await read(expression)
      if actual == expected { return }
      try await Task.sleep(nanoseconds: 20_000_000)
    }
    throw Fault("Timeout waiting for \(expected)")
  }

  mutating func check(_ matches: Bool, _ problem: String) throws {
    guard matches else { throw Fault(problem) }
    checks += 1
  }

  mutating func activate(_ p: CGPoint, _ expected: String, move: Bool = false) async throws {
    let start = now()
    let id: String = try await read("testPage.activate(\(p.x),\(p.y),\(move))")
    let elapsed = (now() - start) * 1000
    try check(id == expected, "Expected \(expected), saw \(id)")
    if !move {
      activations += 1
      timings.append(elapsed)
    }
  }

  func resolve(_ phrase: String) async throws -> [Target] {
    guard case .target(let q, _) = Parser.parse(phrase).first else {
      throw Fault("Unexpected intent for \(phrase)")
    }
    return Ranking.matches(q, try await list())
  }

  mutating func click(_ phrase: String, _ expected: String, move: Bool = false) async throws {
    let matches = try await resolve(phrase)
    guard matches.count == 1, let t = matches.first else {
      throw Fault("\(matches.count) matches for \(phrase)")
    }
    try await activate(t.rect.center, expected, move: move)
  }

  // Feed actual final transcripts from offline audio replay into isolated navigation.
  // Never interpolate a transcript in JavaScript or send a command to another app.
  mutating func speechTrial(_ path: String, voice: Int) async throws {
    let rows = try String(contentsOfFile: path, encoding: .utf8)
      .split(separator: "\n").map { $0.components(separatedBy: "\t") }.filter {
        $0.first == "clip" && $0.count >= 3
      }
    func heard(_ phrase: String) throws -> String {
      let matches = rows.filter { $0[1] == phrase }
      guard matches.indices.contains(voice) else { throw Fault("Missing replay for \(phrase)") }
      let text = matches[voice][2]
      guard !text.isEmpty, !text.contains(" | ") else {
        throw Fault("Missing or split command \(phrase)")
      }
      return text
    }
    func plan(_ phrase: String) throws -> [Action] { Parser.parse(try heard(phrase)) }
    let ids: [String] = try await read("testPage.begin(\(100 + voice))")
    try await click(heard("select the search bar"), "query")
    let query = try heard("search for the history of the Roman Empire")
    let typed = Parser.preservingText(Parser.parse(query), original: query, spellings: [:])
    guard case .type(let text, true) = typed.first,
      text.lowercased() == "the history of the roman empire",
      try plan("confirm action") == [.confirm]
    else { throw Fault("Invalid spoken search or approval") }
    let browser = view
    let _: Void = try await withCheckedThrowingContinuation { continuation in
      browser.callAsyncJavaScript(
        "if(document.activeElement.id !== 'query') throw Error('No focus'); document.activeElement.value = query; document.querySelector('form').requestSubmit();",
        arguments: ["query": text], in: nil, in: .page
      ) { result in
        continuation.resume(with: result.map { _ in () })
      }
    }
    let submitted: Bool = try await read("testPage.submitted()")
    try check(submitted, "Spoken query failed")
    let choice = try await resolve(heard("click the second result"))
    guard let target = choice.first,
      let (_, ordered) = Ranking.ordinal("second result", try await list())
    else { throw Fault("No ordinal match") }
    var context = Context()
    context.record(target, ordered: ordered)
    try await activate(target.rect.center, ids[1])
    try await waitFor("testPage.current()", ids[1])
    try check(
      try plan("scroll down") == [.scroll(1, false)] && plan("faster") == [.speed(1.5)]
        && plan("stop") == [.stop], "Motion speech")
    let reached: Bool = try await read("testPage.comments()")
    try check(reached, "Scroll to comments")
    try check(try plan("go back") == [.key(.back)], "Back")
    _ = try await view.evaluateJavaScript("history.back()")
    try await waitFor("testPage.current()", "collection")
    context.back()
    guard case .relative(let correction, _) = try plan("no, the other one").first,
      case .number(let n, _) = try plan("two").first
    else { throw Fault("No spoken correction") }
    let choices = context.resolve(correction, in: try await list())
    try check(choices.count == 3 && n == 2, "Corrected selection")
    try await activate(choices[n - 1].rect.center, ids[2])
    try await waitFor("testPage.current()", ids[2])
    _ = try await view.evaluateJavaScript("history.back()")
    try await waitFor("testPage.current()", "collection")
    try check(try plan("show links") == [.show(.links)], "Spoken link filter")
    let links = try await list().filter { $0.role == "AXLink" }
    try check(links.count == 4, "Link list")
    try await activate(links[n - 1].rect.center, ids[1])
    try await waitFor("testPage.current()", ids[1])
    try check(try plan("pause listening") == [.pause], "Pause")
    _ = try await view.evaluateJavaScript("history.back()")
    try await waitFor("testPage.current()", "collection")
  }

  mutating func trial(_ seed: Int) async throws {
    let keys: [String] = try await read("testPage.begin(\(seed))")
    layouts.insert(keys)
    try check(keys.count == 4, "Wrong number of links")
    try await click("Select the search bar", "query")
    let focused: Bool = try await read(#"document.activeElement.id === "query""#)
    try check(focused, "Focus didn't reach input")
    _ = try await view.evaluateJavaScript("document.querySelector('input').value = 'Roman Empire'")
    try await click("Click Search button", "search-results")
    let submitted: Bool = try await read("testPage.submitted()")
    try check(submitted, "Form didn't update list")

    let results = try await list()
    let chosen = try await resolve("Open the second result")
    guard let second = chosen.first, let (_, ordered) = Ranking.ordinal("second result", results)
    else {
      throw Fault("No second result")
    }
    var context = Context()
    context.record(second, ordered: ordered)
    try await activate(second.rect.center, keys[1])
    try await waitFor("testPage.current()", keys[1])
    let scrolled: Bool = try await read("testPage.comments()")
    try check(scrolled, "Comments out of view")
    try await click("Click related story", "related")
    try await waitFor(
      "location.hash !== '#\(keys[1].dropFirst(5))' ? 'changed' : 'same'", "changed")
    _ = try await view.evaluateJavaScript("history.back()")
    try await waitFor("testPage.current()", keys[1])
    _ = try await view.evaluateJavaScript("history.back()")
    try await waitFor("testPage.current()", "collection")
    context.back()
    let alternatives = context.resolve("other one", in: try await list())
    try check(alternatives.count == 3, "Lost candidates on Back")
    try await activate(alternatives[0].rect.center, keys[0])
    try await waitFor("testPage.current()", keys[0])
    _ = try await view.evaluateJavaScript("history.back()")
    try await waitFor("testPage.current()", "collection")

    let plays = try await resolve("Click play")
    try check(plays.count == 2, "Did not surface duplicate labels")
    guard case .number(let n, _) = Parser.parse("Two").first, n == 2 else {
      throw Fault("Number selection")
    }
    try await activate(
      plays[n - 1].rect.center, keys[1].replacingOccurrences(of: "read-", with: "play-"))
    let disabled = try await resolve("Click unavailable")
    let blocked: Bool = try await read("testPage.disabled()")
    try check(disabled.isEmpty && blocked, "Disabled control received a click")
    let count: Int = try await read("Number(document.querySelector('output').dataset.count)")
    try await click("Click Catch", "blocked", move: true)
    let after: Int = try await read("Number(document.querySelector('output').dataset.count)")
    try check(count == after, "Stale activation")
    try await click("Click Catch", "slider")
    try await click("Click Pin", "pin")
    try await click("Click Help", "help")
    try await click("Click Close", "close")
    try await click("Click Theme", "theme")
    let xy: [Double] = try await read("testPage.square()")
    try await activate(CGPoint(x: xy[0], y: xy[1]), "canvas-square")
    let scrollOK: Bool = try await read("testPage.scrolled()")
    try check(scrollOK, "Reading list didn't scroll")
    try await click("Click Tools", "tools")
    try await click("Click Filter by", "filters")
    try await click("Click Oldest", "oldest")
    let reverse: [String] = try await read("testPage.reordered()")
    try check(reverse == keys.reversed(), "Results weren't reordered")
    try await click("Open the second result", keys[2])
    try await waitFor("testPage.current()", keys[2])
    _ = try await view.evaluateJavaScript("history.back()")
    try await waitFor("testPage.current()", "collection")
  }

  mutating func run() async throws {
    let n = Int(CommandLine.arguments.dropFirst().first ?? "12") ?? 12
    guard (1...100).contains(n) else { throw Fault("Expected 1 to 100 trials") }
    view.loadFileURL(folder.appendingPathComponent("index.html"), allowingReadAccessTo: folder)
    for _ in 0..<250 where view.isLoading { try await Task.sleep(nanoseconds: 20_000_000) }
    try await waitFor("typeof start", "function")
    _ = try await view.evaluateJavaScript(
      String(contentsOf: folder.appendingPathComponent("probe.js"), encoding: .utf8))
    if let log = ProcessInfo.processInfo.environment["SPEECH_REPLAY"] {
      for voice in 0..<2 { try await speechTrial(log, voice: voice) }
      print(
        "Two synthetic speech workflows passed, \(checks) checks, \(activations) verified activations"
      )
      checks = 0
      activations = 0
      timings.removeAll()
    }
    for i in 1...n {
      let seed = i * 48271
      do { try await trial(seed) } catch { throw Fault("Seed \(seed), \(error)") }
    }
    try check(n == 1 || layouts.count > 1, "No layout variation")
    print(
      "\(n) trials, \(layouts.count) unique orders, \(checks) checks, \(activations) verified activations"
    )
    let values = timings.sorted()
    func percentile(_ p: Double) -> Double { values[Int(ceil(p * Double(values.count))) - 1] }
    print(
      String(
        format: "WebKit synthetic event dispatch and receipt (ms) p50 %.3f  p95 %.3f  max %.3f",
        percentile(0.5), percentile(0.95), percentile(1)))
  }
}
