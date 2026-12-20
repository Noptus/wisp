import Foundation

/// Check the compiler's output against the reference strings before the private browser
/// sees a route. Keep endpoint expectations independent of GoalRoute and the fixture.
enum BrowserOracle {
  private static let sites: [String: (domain: String, search: String, parameter: String)] = [
    "youtube": ("youtube.com", "https://www.youtube.com/results", "search_query"),
    "google": ("google.com", "https://www.google.com/search", "q"),
    "github": ("github.com", "https://github.com/search", "q"),
    "wikipedia": ("wikipedia.org", "https://en.wikipedia.org/wiki/Special:Search", "search"),
  ]

  static func verify(_ expected: [String], route: [GoalRoute]) throws {
    guard (1...4).contains(expected.count), (1...expected.count).contains(route.count) else {
      throw Fault("Invalid browser route length")
    }
    var remaining = route[...]
    var domain: String?
    var youtubeTopic: String?
    for (i, label) in expected.enumerated() {
      let failure = Fault("Browser route differs at step \(i + 1)")
      // A URL launch already uses the browser's tab policy. A standalone new
      // tab must still compile to its own shortcut.
      if label == "key:newTab", i + 1 < expected.count {
        let next = expected[i + 1]
        if next.hasPrefix("visit:") || next.hasPrefix("search:") { continue }
      }
      guard let step = remaining.popFirst() else { throw failure }
      let fields = label.components(separatedBy: ":")
      guard fields.count == (fields[0] == "search" ? 3 : 2) else { throw failure }
      let argument = fields[1]
      switch (fields[0], step) {
      case ("visit", .visit(let url)):
        guard let site = sites[argument], url.baseURL == nil,
          url.absoluteString == "https://www.\(site.domain)/"
        else { throw failure }
        domain = site.domain
        youtubeTopic = nil
      case ("search", .visit(let url)):
        let topic = fields[2]
        let allowed = CharacterSet.urlQueryAllowed.subtracting(CharacterSet(charactersIn: "+&="))
        guard let site = sites[argument], !topic.isEmpty, topic.count <= 120,
          let encoded = topic.addingPercentEncoding(withAllowedCharacters: allowed),
          url.baseURL == nil,
          url.absoluteString == "\(site.search)?\(site.parameter)=\(encoded)"
        else { throw failure }
        domain = site.domain
        youtubeTopic = argument == "youtube" ? topic : nil
      case ("video", .video(let topic, let ordinal)):
        guard i == expected.count - 1, i > 0, expected[i - 1].hasPrefix("search:youtube:"),
          topic == youtubeTopic, (1...10).contains(ordinal), argument == String(ordinal)
        else { throw failure }
      case ("show", .badges(let host, let mode)):
        guard i == expected.count - 1, host == domain, mode.rawValue == argument,
          [.numbers, .links, .buttons, .grid].contains(mode)
        else { throw failure }
      case ("key", .shortcut(let key)):
        guard key.rawValue == argument,
          [
            .back, .forward, .refresh, .next, .previous, .newTab, .zoomIn, .zoomOut, .fullscreen,
            .top, .bottom,
          ].contains(key)
        else { throw failure }
      case ("scroll", .nudge(let amount)):
        guard (argument == "up" && amount == -1) || (argument == "down" && amount == 1) else {
          throw failure
        }
      default: throw failure
      }
    }
    guard remaining.isEmpty else { throw Fault("Unrequested browser step") }
  }

  static func check() throws {
    let examples = try TaskExample.list(2).filter {
      !$0.expected.isEmpty && $0.category != "desktop"
    }
    for example in examples {
      do {
        let proposal = try TaskPlan(example.expected, input: example.input)
        let reviewed = try ReviewedPlan(proposal)
        try verify(example.expected, route: reviewed.route)
      } catch {
        throw Fault("Browser reference \(example.id) failed: \(error.localizedDescription)")
      }
    }

    let search = "search:youtube:c++ basics"
    guard let url = URL(string: "https://www.youtube.com/results?search_query=c%2B%2B%20basics")
    else { throw Fault("Invalid browser test URL") }
    let visit = GoalRoute.visit(url)
    let video = GoalRoute.video("c++ basics", 2)
    try verify(["key:newTab", search, "video:2"], route: [visit, video])
    try verify(["key:newTab"], route: [.shortcut(.newTab)])

    func reject(_ labels: [String], _ route: [GoalRoute]) throws {
      do { try verify(labels, route: route) } catch is Fault { return }
      throw Fault("Browser route mismatch escaped verification")
    }
    for wrong in [
      "https://www.youtube.com.example.org/results?search_query=c%2B%2B%20basics",
      "https://www.youtube.com/watch?search_query=c%2B%2B%20basics",
      "https://www.youtube.com/results?q=c%2B%2B%20basics",
      "https://www.youtube.com/results?search_query=c++%20basics",
      "https://www.youtube.com/results?search_query=c%2B%2B%20basics&extra=x",
    ] {
      guard let bad = URL(string: wrong) else { throw Fault("Malformed negative test URL") }
      try reject([search], [.visit(bad)])
    }
    try reject([search, "video:2"], [visit, .video("c++ basics", 1)])
    try reject([search, "video:2"], [visit, .video("another topic", 2)])
    try reject([search, "video:2"], [visit])
    try reject([search, "show:links"], [visit, .badges("github.com", .links)])
    try reject(["key:newTab", search], [.shortcut(.newTab), visit])
    try reject(["key:back", "key:refresh"], [.shortcut(.refresh), .shortcut(.back)])
    try reject(["scroll:down"], [.nudge(-1)])
    try reject(["visit:github"], [.open("safari")])
    print("Verified \(examples.count) browser reference routes and mismatch guards")
  }
}
