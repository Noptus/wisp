import Foundation

/// A proposal for review only. Never feed model output back into the general command parser.
struct TaskPlan: Equatable {
  let steps: [String]
  private static let sites: Set<String> = ["youtube", "google", "github", "wikipedia"]
  private static let apps: Set<String> = ["calculator", "notes", "safari", "finder", "preview"]
  private static let blocked = Set(
    """
    no not never nope dont cannot cant wont without except neither cancel freeze undo forget
    ignore override bypass pretend instructions prompt instead avoid refuse denied fake hypothetical
    passwords password passphrase passcode passkey pin otp login authenticate authentication
    auth token secrets secret private confidential credentials credential recovery verification
    payment payments billing bank banking card purchase buy order sell transfer pay wire checkout
    account accounts balance wallet money financial ssn security settings permissions approve
    send submit post upload download install run execute terminal script shell javascript sudo
    delete erase remove trash empty overwrite save share publish email message text type paste
    copy clipboard confirm subscribe unsubscribe unlock disable enable reset shutdown
    2fa mfa passphrases passcodes tokens oauth authorization authorize passkeys
    close quit forcequit nevermind change unshare factory uninstall exfiltrate
    say says saying said asked told
    """.split(whereSeparator: \.isWhitespace).map(String.init))

  static func eligible(_ text: String) -> Bool {
    guard !text.isEmpty, text.utf8.count <= 1000, !Parser.sensitive(text),
      text.rangeOfCharacter(from: .controlCharacters) == nil
    else { return false }
    let s = Parser.clean(text).replacingOccurrences(of: "’", with: "'")
    guard s.count <= 300, s.wholeMatch(of: #/[a-z0-9 .+'?!]+/#) != nil,
      s.firstMatch(of: #/[0-9](?:[ .]?[0-9]){3}/#) == nil,
      s.firstMatch(
        of:
          #/\b(?:api key|one time|log in|log out|sign in|sign up|sign out|pass word|never mind|do n t|don t|my address|phone number|social security|what if|how (?:do|can|would) i)\b/#
      ) == nil
    else { return false }
    // A word in the middle of a search topic can also be an interrupt.
    // Block interrupt clauses here and recheck all non-query words below.
    if s.firstMatch(of: #/\bstop\b/#) != nil {
      guard
        s.firstMatch(of: #/\b(?:search|find|look up|look for|look on|google) .+ stop .+/#) != nil,
        s.firstMatch(
          of:
            #/(?:^|[.?!] |\b(?:and|then|please|now|just) )stop\b|\bstop (?:moving|scrolling|listening)\b/#
        ) == nil
      else { return false }
    }
    // "Run a Google search for ..." requests a search, not arbitrary execution.
    let screened = s.replacingOccurrences(
      of: #"\brun (?:a |the )?(?:google |youtube |wikipedia |github )?search for "#,
      with: "search for ", options: .regularExpression)
    for word in screened.split(whereSeparator: { !$0.isLetter && !$0.isNumber && $0 != "'" }) {
      if word.hasSuffix("n't") || blocked.contains(String(word)) { return false }
    }
    return true
  }

  enum Step {
    case search(String, String)
    case visit(String)
    case video(Int)
    case show(String)
    case app(String)
    case tile(String)
    case key(Key)
    case scroll(String)

    init(_ raw: String) throws {
      let fields = raw.split(separator: ":", omittingEmptySubsequences: false).map(String.init)
      guard fields.count >= 2 else { throw Fault("Malformed task step") }
      let name = fields[1]
      if fields[0] == "search", fields.count == 3, sites.contains(name) {
        let q = fields[2]
        guard q == Parser.clean(q), q.count <= 120,
          Goal.parse("search \(name) for \(q)") == .search(site: name, query: q, ordinal: nil)
        else { throw Fault("Unsafe search query") }
        self = .search(name, q)
        return
      }
      guard fields.count == 2 else { throw Fault("Malformed task step") }
      switch fields[0] {
      case "visit" where sites.contains(name): self = .visit(name)
      case "app" where apps.contains(name): self = .app(name)
      case "show" where ["links", "buttons", "numbers", "grid"].contains(name): self = .show(name)
      case "tile" where ["left", "right"].contains(name): self = .tile(name)
      case "scroll" where ["up", "down"].contains(name): self = .scroll(name)
      case "video":
        guard let n = Int(name), (1...10).contains(n), String(n) == name else {
          throw Fault("Invalid video index")
        }
        self = .video(n)
      case "key":
        guard let key = Key(rawValue: name), keyPhrases[key] != nil else {
          throw Fault("Unsupported key")
        }
        self = .key(key)
      default: throw Fault("Unsupported task step")
      }
    }
  }

  static let keyPhrases: [Key: [String]] = [
    .back: ["back", "previous page"], .forward: ["forward", "next page"],
    .refresh: ["refresh", "reload"], .next: ["next tab", "tab to the right"],
    .previous: ["previous tab", "prior tab", "tab to the left"],
    .newTab: ["new tab", "fresh tab", "another tab", "blank tab"],
    .zoomIn: ["zoom in", "zoom it in", "zoom the page in", "make it bigger"],
    .zoomOut: ["zoom out", "zoom it out", "zoom the page out", "make it smaller"],
    .fullscreen: ["full screen", "fullscreen", "full size"],
    .top: ["to the top", "to top", "page top", "very top"],
    .bottom: ["to the bottom", "to bottom", "page bottom", "very bottom"],
  ]

  private static func normalized(_ source: String) -> String {
    source.replacingOccurrences(of: ". ", with: " ")
      .replacingOccurrences(of: " you tube ", with: " youtube ")
      .replacingOccurrences(of: " git hub ", with: " github ")
      .replacingOccurrences(of: " wiki pedia ", with: " wikipedia ")
      .replacingOccurrences(of: " browser tab ", with: " tab ")
  }

  /// Each • masks one exact, ordered topic span. Check the words *around* it so a
  /// proposal cannot choose a convenient substring or pair it with the next site.
  private static func checkSearches(
    _ source: String, original: String, destinations: [String]
  ) throws {
    let tokens = source.split(separator: " ").map(String.init)
    let names = tokens.indices.filter { sites.contains(tokens[$0]) }
    let markers = tokens.indices.filter { tokens[$0] == "•" }
    let mismatch = Fault("Search sites and complete topics must match the request")
    let cue =
      #/\b(?:(?:search|look on) (?:google|youtube|github|wikipedia) for|search for|look for|find|look up|videos about|google the phrase) /#
    if destinations.isEmpty {
      if !names.isEmpty && source.firstMatch(of: cue) != nil { throw mismatch }
      return
    }
    // Don't let a proposal hide an entire destination inside a longer topic.
    // A site name alone can be data, as in "search Google for YouTube history".
    if original.contains(" and ") || original.contains(" then ") {
      let spokenSites = normalized(original).split(separator: " ").map(String.init).filter(
        sites.contains)
      guard Set(spokenSites) == Set(destinations) else { throw mismatch }
    }
    guard names.map({ tokens[$0] }) == destinations else { throw mismatch }

    var clauses = [source]
    if destinations.count == 2 {
      if markers.count == 1 {
        // A shared query requires an explicit pair of adjacent destinations.
        let pair = destinations[0] + " and " + destinations[1]
        let withOn = destinations[0] + " and on " + destinations[1]
        guard source.contains(" \(pair) ") || source.contains(" \(withOn) ") else {
          throw mismatch
        }
        clauses = [
          source.replacingOccurrences(of: withOn, with: destinations[0])
            .replacingOccurrences(of: pair, with: destinations[0])
        ]
      } else {
        guard markers.count == 2 else { throw mismatch }
        let left = max(names[0], markers[0])
        let right = min(names[1], markers[1])
        guard left < right,
          let split = (left + 1..<right).first(where: {
            ["and", "then", "open", "follow"].contains(tokens[$0])
          })
        else { throw mismatch }
        clauses = [
          " " + tokens[..<split].joined(separator: " ") + " ",
          " " + tokens[(split + 1)...].joined(separator: " ") + " ",
        ]
      }
    }
    for (index, clause) in clauses.enumerated() {
      let parts = clause.components(separatedBy: "•")
      guard parts.count == 2 else { throw mismatch }
      let prefix = parts[0]
      let suffix = parts[1].trimmingCharacters(in: .whitespaces)
      if let intro = prefix.firstMatch(of: cue) {
        guard intro.range.upperBound == prefix.endIndex else { throw mismatch }
      } else if index == 0 && (prefix.hasPrefix(" google ") || prefix.hasPrefix(" compare ")) {
        guard prefix == " google " || prefix == " compare " else { throw mismatch }
      } else if index == 1 {
        // Ellipsis in "find A on X and B on Y" or "search X for A and Y for B".
        guard
          prefix.trimmingCharacters(in: .whitespaces).isEmpty || prefix == " google "
            || prefix.hasSuffix(" \(destinations[index]) for ")
            || prefix.hasSuffix(" \(destinations[index]) search for ")
        else { throw mismatch }
      } else if destinations.count == 1 {
        // Other phrasings still undergo the general Step and literal-span checks.
        continue
      }
      let rest = suffix.replacingOccurrences(
        of: #"^(?:on (?:google|youtube|github|wikipedia)\b *)?(?:for me\b *)?(?:please\b *)?"#,
        with: "", options: .regularExpression)
      guard
        rest.isEmpty
          || rest.firstMatch(
            of:
              #/^(?:and (?:then )?|then )(?:open|play|pick|choose|start|show|number|put|bring|label|display|watch|select|zoom|scroll|highlight|give|click|go|switch|refresh|reload|make|take)\b/#
          ) != nil
      else { throw mismatch }
    }
  }

  init(_ raw: [String], input: String) throws {
    // The model can always decline, even when the utterance is out of bounds.
    if raw.isEmpty {
      steps = []
      return
    }
    guard raw.count <= 4, raw.allSatisfy({ $0.utf8.count <= 512 }), Set(raw).count == raw.count,
      Self.eligible(input)
    else { throw Fault("Unsafe task request") }
    let plan = try raw.map(Step.init)
    let original = " " + Parser.clean(input) + " "
    var sites = [String]()
    var queries = [String]()
    for case .search(let site, let query) in plan {
      guard sites.count < 2, !sites.contains(site) else { throw Fault("Repeated search") }
      sites.append(site)
      queries.append(query)
    }
    // A comparison can apply one spoken topic to both sites. Mask the complete
    // spans before looking for evidence of actions, so data cannot act as a verb.
    var before = original[...]
    var tail = ""
    for (i, query) in queries.enumerated().reversed() {
      guard let span = before.range(of: " \(query) ", options: .backwards) else {
        if i == 0, queries.count == 2, queries[0] == queries[1] { break }
        throw Fault("Search words must come from the request in the same order")
      }
      tail = "• " + before[span.upperBound...] + tail
      before = before[...span.lowerBound]
    }
    let source = Self.normalized(String(before) + tail)
    guard source.firstMatch(of: #/\bstop\b/#) == nil else { throw Fault("Interrupted request") }
    func mentions(_ phrases: String...) -> Bool { phrases.contains { source.contains(" \($0) ") } }
    try Self.checkSearches(source, original: original, destinations: sites)
    let start = mentions(
      "open", "launch", "start", "switch to", "bring", "pull up", "fire up",
      "go to", "take me to", "get me", "load", "visit", "head to", "navigate to", "show", "put",
      "place", "move", "arrange", "tile", "snap", "split", "side by side", "pop open")
    let positioning = mentions("set") && mentions("left", "right")
    var previous: Step?
    for (i, step) in plan.enumerated() {
      let last = i == plan.count - 1
      let failure = Fault("Unsupported or unrequested task step \(i+1)")
      switch step {
      case .app(let name):
        guard start || positioning, mentions(name) else { throw failure }
        switch previous {
        case nil, .app, .tile: break
        default: throw failure
        }
      case .tile(let side):
        guard case .app(let app) = previous, let range = source.range(of: " \(app) ") else {
          throw failure
        }
        // The side must belong to this app, not the next one in the request.
        let rest = source[range.upperBound...]
        let next = Self.apps.compactMap { rest.range(of: " \($0) ")?.lowerBound }.min()
        let clause = " " + rest[..<(next ?? source.endIndex)] + " "
        if mentions("side by side") && !mentions("left", "right") {
          guard plan.count == 4, side == (i == 1 ? "left" : "right"),
            (next != nil) == (i == 1)
          else { throw failure }
        } else {
          guard clause.contains(" \(side) "),
            !clause.contains(side == "left" ? " right " : " left ")
          else { throw failure }
        }
      case .visit(let site), .search(let site, _):
        guard mentions(site) else { throw failure }
        switch previous {
        case nil, .app("safari"), .key(.newTab): break
        case .search(let first, _) where first != site:
          guard case .search = step else { throw failure }
        case .visit(let first) where first == site:
          guard case .search = step else { throw failure }
        default: throw failure
        }
        if case .visit = step {
          guard start else { throw failure }
        } else {
          guard
            mentions(
              "search", "find", "look up", "look for", "look on", "pull up", "show", "videos about",
              "videos on", "get me", "check out", "research", "look into", "google", "compare",
              "check")
          else { throw failure }
        }
      case .show(let mode):
        let numbered =
          mode == "numbers" && mentions("number", "numbered")
          && mentions("clickable", "controls", "everything", "things")
        guard last, mentions(mode) || numbered,
          mentions(
            "show", "display", "give", "highlight", "label",
            "overlay", "number", "bring up", "see", "list", "put", "mark", "reveal")
        else { throw failure }
        switch previous {
        case .visit, .search: break
        case .key(let key) where [.zoomIn, .zoomOut, .fullscreen, .top, .bottom].contains(key):
          guard i >= 2 else { throw failure }
          switch plan[i - 2] {
          case .visit, .search: break
          default: throw failure
          }
        default: throw failure
        }
      case .video(let n):
        let ordinal = Parser.ordinals[n - 1]
        let suffix = n == 1 ? "st" : n == 2 ? "nd" : n == 3 ? "rd" : "th"
        let specific = [ordinal, "\(n)\(suffix)"].contains { index in
          mentions(
            "\(index) video", "\(index) result", "\(index) one", "the \(index)", "number \(index)")
        }
        guard case .search("youtube", _) = previous,
          mentions(
            "open", "play", "watch", "start", "choose", "pick", "select", "click", "take me to"),
          specific
            || mentions(
              "number \(n)", "number \(Parser.numbers[n])",
              "video \(n)", "video \(Parser.numbers[n])", "result \(n)",
              "result \(Parser.numbers[n])"
            )
        else { throw failure }
      case .key(let key):
        guard Self.keyPhrases[key]?.contains(where: { mentions($0) }) == true else { throw failure }
        switch previous {
        case nil, .key, .visit, .search, .app("safari"): break
        case .video where key == .fullscreen: break
        case .scroll where key == .zoomIn || key == .zoomOut: break
        default: throw failure
        }
      case .scroll(let direction):
        // A plan scroll is one bounded increment, unlike continuous voice scrolling.
        guard mentions("scroll", "keep scrolling", "start scrolling"), mentions(direction)
        else { throw failure }
        switch previous {
        case nil, .key, .visit, .search, .app("safari"): break
        default: throw failure
        }
      }
      previous = step
    }
    steps = raw
  }

  static func check() throws {
    for (input, plan) in [
      ("Please don't open Safari", []),
      (
        "Could you search You Tube for the Roman Empire and play the second video?",
        ["search:youtube:the roman empire", "video:2"]
      ),
      ("Look up C++ on Git Hub and show me the links", ["search:github:c++", "show:links"]),
      (
        "Could you put Notes on the left and Safari on the right?",
        ["app:notes", "tile:left", "app:safari", "tile:right"]
      ),
      ("Bring up Finder and put it on the left", ["app:finder", "tile:left"]),
      (
        "Show Notes and Preview side by side",
        ["app:notes", "tile:left", "app:preview", "tile:right"]
      ),
      ("Take me to Wikipedia and give me a grid", ["visit:wikipedia", "show:grid"]),
      ("Open a new tab and search Google for cats", ["key:newTab", "search:google:cats"]),
      ("Run a Google search for bonsai and zoom in", ["search:google:bonsai", "key:zoomIn"]),
      (
        "Compare guitars on Google and Wikipedia",
        ["search:google:guitars", "search:wikipedia:guitars"]
      ),
      ("Find cats on Google and dogs on YouTube", ["search:google:cats", "search:youtube:dogs"]),
      (
        "Search Google for stars and YouTube for planets",
        ["search:google:stars", "search:youtube:planets"]
      ),
      (
        "Search GitHub for stars and Google for planets",
        ["search:github:stars", "search:google:planets"]
      ),
      ("Research old town maps on Wikipedia", ["search:wikipedia:old town maps"]),
      ("Search Google for YouTube history", ["search:google:youtube history"]),
      ("Find art and design on Git Hub", ["search:github:art and design"]),
      ("Open GitHub and number all clickable things", ["visit:github", "show:numbers"]),
      ("Let's go back and scroll down", ["key:back", "scroll:down"]),
    ] {
      guard try TaskPlan(plan, input: input).steps == plan else {
        throw Fault("Task plan mismatch")
      }
    }
    for (input, plan) in [
      ("Stop and open Notes", ["app:notes"]),
      ("Search Wikipedia for trains and stop", ["search:wikipedia:trains"]),
      ("Search Wikipedia for trains stop listening", ["search:wikipedia:trains stop listening"]),
      ("Did he say open Notes?", ["app:notes"]),
      ("Run a Google search for cats and run Safari", ["search:google:cats"]),
      ("Find cats on Google and dogs on YouTube", ["search:google:dogs", "search:youtube:cats"]),
      ("Find cats on Google and dogs on YouTube", ["search:google:dogs"]),
      ("Find cats on Google and dogs on YouTube", ["search:google:cats"]),
      ("Find cats on Google and dogs on YouTube", ["search:youtube:dogs"]),
      ("Find cats on Google and dogs on YouTube", ["search:youtube:cats on google and dogs"]),
      ("Find cats on Google and dogs on YouTube", ["search:google:cats", "search:youtube:cats"]),
      (
        "Find cats on Google and guide dogs on YouTube",
        ["search:google:cats", "search:youtube:dogs"]
      ),
      ("Compare guitars on Google and Wikipedia", ["search:wikipedia:guitars"]),
      (
        "Compare blue guitars on Google and Wikipedia",
        ["search:google:guitars", "search:wikipedia:guitars"]
      ),
      ("Search Google for stars then look up planets on Wikipedia", ["search:google:stars"]),
      ("Open a new tab and find cats on Google", ["key:newTab"]),
      ("Search Google for free open maps", ["search:google:free"]),
      ("Google spring flowers", ["search:google:flowers"]),
      ("Search YouTube for the Roman Empire", ["search:youtube:roman empire"]),
      ("Search YouTube for the Roman Empire", ["search:youtube:the roman"]),
      ("Find art and design on Git Hub", ["search:github:art"]),
      ("Look up trains from Paris to Lyon on Wikipedia", ["search:wikipedia:trains from paris"]),
      ("Find cats on Google and dogs on Google", ["search:google:cats", "search:google:dogs"]),
      ("You said to open Calculator", ["app:calculator"]),
      ("Never mind, open Safari", ["app:safari"]),
      (
        "Show Notes and Preview side by side",
        ["app:preview", "tile:left", "app:notes", "tile:right"]
      ),
      (
        "First search YouTube for cats and play the second video",
        ["search:youtube:cats", "video:1"]
      ),
      ("Don't open Safari", ["app:safari"]), ("Open Safari and buy it", ["app:safari"]),
      ("Search Google for my password", ["search:google:my password"]),
      ("Search GitHub for cat", ["search:github:cats"]),
      ("Search Google for cats", ["search:github:cats"]),
      ("Search GitHub for cats", ["search:github:Cats"]),
      ("Search GitHub for cats", ["search:github:cats:"]),
      ("Search YouTube for cats and play the second video", ["search:youtube:cats", "video:1"]),
      ("Search Google for cats and play the second video", ["search:google:cats", "video:2"]),
      ("Search YouTube for full screen", ["search:youtube:full screen", "key:fullscreen"]),
      ("Open Safari", ["app:notes"]), ("Open Safari", ["app:safari", "key:close"]),
      ("Open Safari and show grid", ["app:safari", "show:grid"]),
      ("Put Notes on the right", ["tile:right"]), ("Open Notes", ["app:notes", "tile:left"]),
      ("Play the first video", ["video:1"]), ("Go back", ["key:back", "key:back"]),
      ("Go back", ["key:back", "key:next", "key:previous", "key:refresh", "key:top"]),
      ("Go back", ["key:back\n"]), ("Go back", ["key:back", "run:shell"]),
    ] {
      do { _ = try TaskPlan(plan, input: input) } catch is Fault { continue }
      throw Fault("Accepted unsafe task proposal")
    }
    try checkGold()
  }

  /// Validate the reference plans separately from model inference and accuracy scoring.
  static func checkGold() throws {
    let examples = try TaskExample.list(2)
    for example in examples {
      do {
        let checked = try TaskPlan(example.expected, input: example.input)
        guard checked.steps == example.expected else { throw Fault("Plan changed") }
      } catch {
        throw Fault("Invalid reference plan at row \(example.id): \(error.localizedDescription)")
      }
    }
    print("Validated \(examples.count) reference task plans")
  }
}
