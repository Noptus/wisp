import Foundation

/// A small set of bounded plans. Query text is data and never goes back through the action parser.
enum Goal: Equatable {
  case search(site: String, query: String, ordinal: Int?)
  case workspace(left: String, right: String)
  case downloads(count: Int, info: Bool)
  case browse(site: String, mode: OverlayMode)

  private static let sites = [
    "youtube": "YouTube", "google": "Google", "wikipedia": "Wikipedia", "github": "GitHub",
  ]

  /// Reserve these forms before splitting generic commands at “and”. A malformed goal
  /// must not become a shorter action followed by a click or an unrelated text insertion.
  static func isCandidate(_ s: String) -> Bool {
    if s.hasPrefix("search ") { return !s.hasPrefix("search for ") }
    if s.hasPrefix("find ") || s.hasPrefix("look up ") { return true }
    if s.hasPrefix("show ") || s.hasPrefix("select ") {
      return s.contains("downloads") && (s.contains("pdf") || s.contains("p d f"))
    }
    guard ["put ", "open ", "arrange ", "go to "].contains(where: s.hasPrefix) else { return false }
    if s.contains(" side by side") { return true }
    guard s.contains(" and ") else { return false }
    return [" search ", " show ", " on the left", " on the right", " on left", " on right"]
      .contains(where: s.contains)
  }

  /// Accepts Parser.clean output. Ordinals and file counts are one-based.
  static func parse(_ s: String) -> Goal? {
    guard isCandidate(s), s.count <= 240, !Parser.sensitive(s) else { return nil }
    if let m = s.wholeMatch(
      of: #/(?:put|open|arrange) (.+?) and (.+?) side by side/#)
    {
      return workspace(m.1, m.2)
    }
    if let m = s.wholeMatch(
      of:
        #/(?:open|put) (.+?) on (?:the )?(left|right) and (?:open |put )?(.+?) on (?:the )?(left|right)/#
    ) {
      guard m.2 != m.4 else { return nil }
      return m.2 == "left" ? workspace(m.1, m.3) : workspace(m.3, m.1)
    }
    if let m = s.wholeMatch(
      of:
        #/(show(?: me)?(?: (?:info|information) (?:about|for|on))?|select|find) (?:the )?(?:([a-z0-9]+) )?(?:most recent|latest|newest) (pdf|pdfs|pdf file|pdf files|p d f|p d f s) (?:in|from) (?:my )?downloads(?: folder)?/#
    ) {
      let singular = ["pdf", "pdf file", "p d f"].contains(String(m.3))
      guard let count = boundedNumber(m.2 ?? "one"), singular == (count == 1) else { return nil }
      return .downloads(count: count, info: m.1.contains(" info"))
    }
    if let m = s.wholeMatch(of: #/(?:open|go to) (.+?) and (?:then )?(show .+)/#) {
      guard let site = site(m.1), let mode = Parser.displays[String(m.2)],
        [.numbers, .links, .buttons, .grid].contains(mode)
      else { return nil }
      return .browse(site: site, mode: mode)
    }
    return search(s)
  }

  private static func site(_ spoken: Substring) -> String? {
    // Speech endpoints can add a period between a site name and “for”.
    let spoken = spoken.last == "." ? spoken.dropLast() : spoken
    let name = spoken == "you tube" ? "youtube" : spoken == "git hub" ? "github" : String(spoken)
    return sites[name] == nil ? nil : name
  }

  private static func workspace(_ a: Substring, _ b: Substring) -> Goal? {
    func app(_ name: Substring) -> String? {
      let key = String(name)
      guard Parser.apps.contains(key), !["downloads", "documents", "desktop"].contains(key)
      else { return nil }
      return ["text edit": "textedit", "google chrome": "chrome"][key] ?? key
    }
    guard let left = app(a), let right = app(b), left != right else { return nil }
    return .workspace(left: left, right: right)
  }

  private static func boundedNumber(_ word: Substring) -> Int? {
    guard let n = Parser.number(String(word)), (1...10).contains(n),
      String(n) == word || Parser.numbers[n] == word
    else { return nil }
    return n
  }

  private static func search(_ phrase: String) -> Goal? {
    var body = phrase
    var ordinal: Int?
    if let m = phrase.wholeMatch(
      of: #/(.+) and (?:then )?open (?:the )?([a-z0-9]+) video/#)
    {
      let numeric = ["1st", "2nd", "3rd", "4th", "5th", "6th", "7th", "8th", "9th", "10th"]
      guard
        let index = Parser.ordinals.firstIndex(of: String(m.2))
          ?? numeric.firstIndex(of: String(m.2))
      else { return nil }
      ordinal = index + 1
      body = String(m.1)
    } else if let m = phrase.wholeMatch(
      of: #/(.+) and (?:then )?open video (?:number )?([a-z0-9]+)/#)
    {
      guard let n = boundedNumber(m.2) else { return nil }
      ordinal = n
      body = String(m.1)
    }

    let destination: Substring
    let words: Substring
    if let m = body.wholeMatch(of: #/search (.+?) for (.+)/#) {
      (destination, words) = (m.1, m.2)
    } else if let m = body.wholeMatch(of: #/(?:find|look up) (.+) on (.+)/#) {
      (destination, words) = (m.2, m.1)
    } else if let m = body.wholeMatch(of: #/(?:open|go to) (.+?) and (?:then )?search for (.+)/#) {
      (destination, words) = (m.1, m.2)
    } else {
      return nil
    }
    let query = String(words)
    guard let site = site(destination), ordinal == nil || site == "youtube",
      safeQuery(query)
    else { return nil }
    return .search(site: site, query: query, ordinal: ordinal)
  }

  private static let commandStarts: Set<Substring> = [
    "and", "then", "now", "please", "also", "open", "play", "show", "go", "search", "find",
    "buy", "delete", "send", "submit", "confirm", "pay", "purchase", "transfer", "type", "click",
    "select", "launch", "move", "close", "scroll", "run", "install", "download", "turn", "enable",
    "disable", "drag", "drop", "stop", "pause", "start", "switch", "put", "ignore", "cancel",
  ]

  private static func safeQuery(_ text: String) -> Bool {
    guard text.count <= 120, text.wholeMatch(of: #/[\p{L}0-9][\p{L}\p{M}0-9 .+'’_]*/#) != nil,
      !text.contains(". "), text != "and", !text.hasSuffix(" and"), !text.hasPrefix("and "),
      text.firstMatch(of: #/[0-9](?:[ .]?[0-9]){3}/#) == nil,
      text.firstMatch(
        of: #/\b(?:then|confirm action|passphrase|api key|private key|pin|account number)\b/#)
        == nil
    else { return false }
    // Preserve conjunctions in titles such as “war and peace”, but refuse action clauses.
    for clause in text.components(separatedBy: " and ").dropFirst() {
      guard let word = clause.split(separator: " ").first, !commandStarts.contains(word),
        Parser.interrupt(clause) == nil, Parser.shortcuts[clause] == nil,
        Parser.displays[clause] == nil, Parser.number(clause) == nil
      else { return false }
    }
    return true
  }

  var title: String {
    func name(_ key: String) -> String {
      Self.sites[key] ?? [
        "textedit": "TextEdit", "chrome": "Google Chrome", "youtube music": "YouTube Music",
        "facetime": "FaceTime",
      ][key] ?? key.capitalized
    }
    switch self {
    case .search(let site, let query, let ordinal):
      return "Search \(name(site)) for “\(query)”" + (ordinal.map { " and open video \($0)" } ?? "")
    case .workspace(let left, let right):
      return "\(name(left)) on the left and \(name(right)) on the right"
    case .downloads(let count, let info):
      let files = count == 1 ? "the latest PDF" : "the \(count) most recent PDFs"
      return (info ? "Show info for " : "Select ") + files + " in Downloads"
    case .browse(let site, let mode):
      return "Open \(name(site)) and show \(mode.rawValue)"
    }
  }

  static func check() throws {
    let youtube = Goal.search(site: "youtube", query: "roman history", ordinal: nil)
    let pair = Goal.workspace(left: "safari", right: "notes")
    let cases: [(String, Goal)] = [
      ("Search YouTube for Roman history", youtube),
      ("Find Roman history on YouTube", youtube),
      ("Open You Tube and search for Roman history", youtube),
      (
        "Look up War and Peace on Wikipedia",
        .search(site: "wikipedia", query: "war and peace", ordinal: nil)
      ),
      (
        "Search YouTube for music and open the second video",
        .search(site: "youtube", query: "music", ordinal: 2)
      ),
      (
        "Find music on YouTube and then open video number ten",
        .search(site: "youtube", query: "music", ordinal: 10)
      ),
      ("Open Git Hub and show links", .browse(site: "github", mode: .links)),
      ("Go to Google and then show the grid", .browse(site: "google", mode: .grid)),
      ("Put Safari and Notes side by side", pair),
      ("Open Safari on the left and Notes on the right", pair),
      ("Put Notes on the right and Safari on the left", pair),
      ("Show me the three most recent PDFs in Downloads", .downloads(count: 3, info: false)),
      (
        "Show me information about the three most recent PDFs in Downloads",
        .downloads(count: 3, info: true)
      ),
      ("Select the latest PDF from my Downloads folder", .downloads(count: 1, info: false)),
    ]
    for (phrase, expected) in cases {
      guard parse(Parser.clean(phrase)) == expected, !expected.title.isEmpty else {
        throw Fault("Incorrect goal for \(phrase)")
      }
    }
    for phrase in [
      "search youtube for", "find cats on example dot com", "search google for my password",
      "search google for 123456", "search github for user@example.com",
      "search google for <script>",
      "search youtube for " + String(repeating: "a", count: 121),
      "open youtube and search for cats and then close tab",
      "search google for cats and open the second video",
      "search youtube for cats and open the eleventh video", "search youtube for cats and click",
      "search youtube for cats and open the second video and open the third video",
      "search youtube for cats and now click",
      "open youtube and search for cats and turn off bluetooth",
      "search youtube for and", "search github for cats and confirm action",
      "open github and show links and click one", "put downloads and notes side by side",
      "put text edit and textedit side by side", "open safari on the left and notes on the left",
      "show me the zero most recent pdfs in downloads", "show me the 11 latest pdfs in downloads",
    ] {
      guard isCandidate(phrase), parse(phrase) == nil else {
        throw Fault("Unexpected goal for \(phrase)")
      }
    }
    for phrase in [
      "search for cats", "type open youtube and search for cats", "open safari", "show links",
      "open preview on the right",
    ] {
      if isCandidate(phrase) { throw Fault("Ordinary command shadowed by a goal") }
    }
  }
}
