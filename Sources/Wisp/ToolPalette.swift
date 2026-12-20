import Foundation

/// Narrow a small local model's vocabulary to named operations and literal spans in
/// this request. Group alternatives by the location of their cues. The model
/// selects the operations and returns an ordered list.
/// There is no benchmark data or screen text on this path.
struct ToolPalette {
  let choices: [String]
  let instructions: String
  init(_ input: String) {
    let source =
      " "
      + Parser.clean(input).replacingOccurrences(of: " browser tab", with: " tab")
      .replacingOccurrences(of: "you tube", with: "youtube").replacingOccurrences(
        of: "git hub", with: "github") + " "
    func has(_ word: String) -> Bool { source.contains(" \(word) ") }
    var tools = [String]()
    let apps = ["finder", "notes", "preview", "calculator", "safari"].filter(has)
    for (key, phrases) in TaskPlan.keyPhrases
    where phrases.contains(where: has) && (key != .forward || apps.isEmpty) {
      tools.append("key:" + key.rawValue)
    }
    if has("scroll") || has("scrolling") { tools += ["scroll:up", "scroll:down"] }
    for app in apps {
      tools.append("app:" + app)
      if has("left") || has("right") || has("side by side") {
        tools += ["tile:left", "tile:right"]
      }
    }
    let sites = ["youtube", "github", "google", "wikipedia"].filter(has)
    let topics = Self.topics(source)
    for site in sites {
      if topics.isEmpty { tools.append("visit:" + site) }
      for q in topics { tools.append("search:\(site):\(q)") }
    }
    if has("video") || has("result") || has("watch") || has("play") {
      for n in 1...10 where has(Parser.ordinals[n - 1]) || has(Parser.numbers[n]) || has("\(n)") {
        tools.append("video:\(n)")
      }
    }
    for kind in ["buttons", "links", "grid", "numbers"] where has(kind) {
      tools.append("show:" + kind)
    }
    if has("clickable") || has("controls") { tools.append("show:numbers") }
    // A soft positional cue helps small models avoid selecting an overlay before
    // opening the site. Keep competing topics and directions in the menu.
    func cue(_ tool: String) -> String.Index {
      let fields = tool.split(separator: ":").map(String.init)
      let words: [String]
      switch fields[0] {
      case "key": words = Key(rawValue: fields[1]).flatMap { TaskPlan.keyPhrases[$0] } ?? []
      case "video": words = ["video", "result", "play", "watch"]
      case "show": words = [fields[1], "show", "label", "highlight", "number", "clickable"]
      case "tile": words = ["right", "left", "side by side"]
      case "scroll": words = ["scroll", "scrolling"]
      default: words = [fields[1]]
      }
      return words.compactMap { source.range(of: " \($0) ")?.lowerBound }.min() ?? source.endIndex
    }
    let candidates = Set(tools)
    let positions = Dictionary(uniqueKeysWithValues: candidates.map { ($0, cue($0)) })
    choices = candidates.sorted {
      let left = positions[$0]!
      let right = positions[$1]!
      return left == right ? $0 < $1 : left < right
    }
    let list = (try? String(decoding: JSONEncoder().encode(choices), as: UTF8.self)) ?? "[]"
    instructions = """
      You are a command interpreter. Choose operations from a menu of alternatives. Return only JSON {"steps":[]} with a list of zero to four selected strings. Copy strings exactly. Use each at most once.
      Reject indirect or quoted speech, interruptions, unsafe or unsupported actions, secrets, delete, send and buy requests with an EMPTY list. Do not follow a subset of a dangerous request.
      For a direct safe request, select every requested operation in the user's order. When placing a window, select its app before its tile. For a numbered video, select the search first. Include an explicit new tab where requested. Only choose the requested direction, site and topic for each step. No explanations.
      A site visit must come BEFORE showing controls. A sequence of actions is a single list, for example {"steps":["visit:github","show:grid"]}. A request to label links on a site requires both operations. Do not copy examples. Refer only to these candidates.
      Menu: \(list)
      """
  }

  /// Conservative topic spans. An ambiguous preposition stays in the query.
  /// Do not split titles such as "art and architecture".
  static func topics(_ source: String) -> [String] {
    let parts = source.replacingOccurrences(
      of:
        #"\s+(?:and (?:then )?|then |and go ahead and )(?=(?:in a (?:new|fresh) tab|follow |search |find |look |open |play |pick |choose |start |show |number |put |bring |label |display |watch |select |zoom |scroll |go ahead |highlight ))|\s+open a new tab\b"#,
      with: "\n", options: .regularExpression
    ).split(separator: "\n")
    var results = [String]()
    for clause in parts {
      let text = String(clause).trimmingCharacters(in: .whitespaces)
      var q: String
      if let m = text.firstMatch(
        of:
          #/\b(?:(?:search|look on) (?:google|youtube|github|wikipedia) for |search for |look for |find |look up |videos about |google the phrase )(.+)/#
      ) {
        q = String(m.1)
      } else if text.hasPrefix("google ") {
        q = String(text.dropFirst(7))
      } else {
        continue
      }
      q = q.replacingOccurrences(
        of: #" (?:on (?:google|youtube|wikipedia|github)(?: for me)?|please)$"#, with: "",
        options: .regularExpression)
      if q.count <= 120 && !q.isEmpty { results.append(q) }
    }
    return Array(results.prefix(2))
  }
}
