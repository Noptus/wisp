import Foundation

enum Gesture: String { case single, double, secondary, newTab, drag }
enum OverlayMode: String { case numbers, buttons, links, grid, window, hide, parent, more, display }
enum Key: String {
  case back, forward, next, previous, close, refresh, zoomIn, zoomOut, fullscreen, play, skip,
    rewind, louder, quieter, newTab, switchApp, info, copy, selectAll, address, find, bottom, top
}
enum Action: Equatable {
  case stop, pause, confirm, resume, drop
  case repeatLast(Int)
  case precision(Bool)
  case speed(Double)
  case motion(Int, Int, Bool)
  case scroll(Int, Bool)
  case click(Gesture)
  case key(Key)
  case window(String)
  case show(OverlayMode)
  case number(Int, Gesture)
  case target(String, Gesture)
  case relative(String, Gesture)
  case launch(String)
  case website(String)
  case type(String, Bool)
  case learn(String, String)
  case pdf(Int)
  case comments
  case goal(Goal)
}

struct Parser {
  static func clean(_ input: String) -> String {
    input.lowercased().folding(options: .diacriticInsensitive, locale: Locale(identifier: "en_US"))
      .trimmingCharacters(in: CharacterSet(charactersIn: " .?!,\n"))
      .replacingOccurrences(of: "[,-]", with: " ", options: .regularExpression)
      .split(whereSeparator: \.isWhitespace).joined(separator: " ")
  }
  static let numbers = [
    "zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten", "eleven",
    "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen", "eighteen", "nineteen",
  ]
  static func number(_ s: String) -> Int? {
    if let n = Int(s), (1...99).contains(n) { return n }
    if let n = numbers.firstIndex(of: s), n > 0 { return n }
    for (i, prefix) in [
      "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety",
    ].enumerated() {
      if s == prefix { return (i + 2) * 10 }
      if s.hasPrefix(prefix + " "),
        let j = numbers.prefix(10).firstIndex(of: String(s.dropFirst(prefix.count + 1)))
      {
        return (i + 2) * 10 + j
      }
    }
    return nil
  }
  static let ordinals = [
    "first", "second", "third", "fourth", "fifth", "sixth", "seventh", "eighth", "ninth", "tenth",
  ]
  static let shortcuts: [String: Key] = [
    "go back": .back, "back": .back, "go back to where i was": .back, "forward": .forward,
    "go forward": .forward,
    "previous tab": .previous, "last tab": .previous, "next tab": .next, "new tab": .newTab,
    "close tab": .close,
    "refresh": .refresh, "reload": .refresh, "zoom in": .zoomIn, "zoom out": .zoomOut,
    "full screen": .fullscreen, "fullscreen": .fullscreen,
    "pause": .play, "pause video": .play, "play": .play, "play video": .play, "skip forward": .skip,
    "skip forward a little": .skip, "rewind": .rewind,
    "volume up": .louder, "volume down": .quieter, "switch applications": .switchApp,
    "switch apps": .switchApp, "show me their information": .info,
    "copy": .copy, "select all": .selectAll, "address bar": .address, "find": .find,
    "scroll to the top": .top, "scroll to the bottom": .bottom,
  ]
  static let displays: [String: OverlayMode] = [
    "show grid": .grid, "show the grid": .grid, "show numbers": .numbers,
    "show clickable things": .numbers, "show buttons": .buttons,
    "show me the available buttons": .buttons, "show links": .links, "hide numbers": .hide,
    "hide grid": .hide, "back one level": .parent,
    "focus on current window": .window, "focus on the current window": .window,
    "select another display": .display,
    "next display": .display, "more numbers": .more,
  ]
  static let apps = [
    "safari", "finder", "preview", "notes", "pages", "keynote", "numbers", "textedit", "text edit",
    "calendar", "music", "chrome", "google chrome", "firefox", "arc", "mail", "maps", "downloads",
    "documents", "desktop", "calculator", "photos", "books", "reminders", "facetime", "brave",
    "youtube music", "messages", "dictionary", "freeform", "podcasts",
  ]
  static let sites = [
    "youtube": "youtube.com", "you tube": "youtube.com", "wikipedia": "wikipedia.org",
    "google": "google.com", "github": "github.com", "git hub": "github.com", "apple": "apple.com",
  ]
  static let directions: [String: (Int, Int)] = [
    "left": (-1, 0), "right": (1, 0), "up": (0, -1), "down": (0, 1), "down right": (1, 1),
    "down left": (-1, 1), "up right": (1, -1), "up left": (-1, -1),
  ]
  static func interrupt(_ s: String) -> Action? {
    switch s {
    case "stop", "there", "freeze", "cancel", "never mind", "nevermind", "stop moving",
      "stop scrolling", "stop stop", "stop stop stop":
      return .stop
    case "pause listening", "stop listening", "go to sleep": return .pause
    default: return nil
    }
  }
  static func earlyInterrupt(_ partial: String, active: Bool) -> Action? {
    guard let signal = interrupt(clean(partial)) else { return nil }
    // Never cut off background dialogue like “cancel the order” when there is no work to stop.
    return active || signal == .pause ? signal : nil
  }
  static func corrected(
    _ raw: String, numbered: Bool, moving: Bool, french: Bool,
    correctingTarget: Bool = false
  ) -> String {
    let s = clean(raw)
    // Only reinterpret an exact relative correction when a prior target exists.
    // Never strip a leading homophone from a general command or from dictation.
    if correctingTarget && !moving && s.hasPrefix("know the ") {
      let reference = String(s.dropFirst("know the ".count))
      if ["one below", "one above", "other one", "left one", "right one"].contains(reference) {
        return "no the " + reference
      }
    }
    if french, let localized = translations[s] { return localized }
    if moving
      && [
        "stock", "stock stock", "that's the one", "halt", "stopped", "stop it", "and stop",
        "please stop",
      ].contains(s)
    {
      return "stop"
    }
    if numbered,
      let digit = [
        "too": "two", "to": "two", "for": "four", "won": "one", "ate": "eight", "tree": "three",
      ][s]
    {
      return digit
    }
    return raw
  }
  static let translations = [
    "arrete": "stop", "annuler": "cancel", "stoppe": "stop", "pause ecoute": "pause listening",
    "arrete d'ecouter": "pause listening", "clique": "click", "double clic": "double click",
    "clic droit": "right click", "affiche la grille": "show grid", "montre la grille": "show grid",
    "affiche les numeros": "show numbers", "montre les boutons": "show buttons", "retour": "back",
    "plein ecran": "full screen", "plus vite": "faster", "moins vite": "slower",
    "defile vers le bas": "scroll down", "defile vers le haut": "scroll up",
    "ouvre safari": "open safari", "a gauche": "move left", "a droite": "move right", "un": "one",
    "deux": "two", "trois": "three", "quatre": "four", "cinq": "five", "six": "six",
    "sept": "seven", "huit": "eight", "neuf": "nine",
  ]
  static func parse(_ raw: String, aliases: [String: String] = [:]) -> [Action] {
    var s = clean(raw)
    guard !s.isEmpty, s.count <= 500 else { return [] }
    // Sentence boundaries inserted during a pause are only joined for these
    // specific continuations. Preserve domain names and literal text.
    if s == "pause. listening" { s = "pause listening" }
    if s == "scroll down. to the comments" { s = "scroll down to the comments" }
    if s.hasPrefix("open "), s.hasSuffix(". in a new tab") {
      s = String(s.dropLast(". in a new tab".count)) + " in a new tab"
    }
    if let interrupt = interrupt(s) { return [interrupt] }
    if s == "confirm action" { return [.confirm] }
    if s.hasPrefix("when i say ") {
      let tail = String(s.dropFirst(11))
      let words = tail.split(separator: " ")
      for i in 1...min(5, max(1, words.count)) where i < words.count {
        let key = words.prefix(i).joined(separator: " ")
        let value = words.dropFirst(i).joined(separator: " ")
        if value == "open this application" || !aliasPlan(value).isEmpty {
          guard key != "confirm action", interrupt(key) == nil else { return [] }
          return [.learn(key, value)]
        }
      }
      return []
    }
    if let alias = aliases[s] { return aliasPlan(clean(alias)) }
    if s == "showgrid" { s = "show grid" }
    if s == "showlinks" { s = "show links" }
    return plan(s)
  }
  static func aliasPlan(_ s: String) -> [Action] {
    if let signal = interrupt(s) { return [signal] }
    return plan(s)
  }
  static func plan(_ s: String) -> [Action] {
    if let goal = Goal.parse(s) { return [.goal(goal)] }
    if Goal.isCandidate(s) { return [] }
    // Words after a dictation prefix are always data, including “and then click”.
    if ["type ", "enter text ", "search for "].contains(where: s.hasPrefix) {
      return one(s).map { [$0] } ?? []
    }
    var actions = [Action]()
    let pieces = s.components(separatedBy: " and then ").flatMap {
      $0.hasPrefix("type ") || $0.hasPrefix("search for ")
        ? [$0] : $0.components(separatedBy: " and ")
    }
    guard pieces.count <= 4 else { return [] }
    for piece in pieces {
      var part = piece
      if part.hasPrefix("now ") { part = String(part.dropFirst(4)) }
      if part.hasPrefix("open "), part.hasSuffix(" on the right") || part.hasSuffix(" on the left")
      {
        let side = part.hasSuffix("right") ? "right" : "left"
        let app = String(part.dropFirst(5).dropLast(side.count + 8))
        guard apps.contains(app) else { return [] }
        actions += [.launch(app), .window(side)]
      } else if let action = one(part) {
        actions.append(action)
      } else {
        return []
      }
    }
    guard actions.count <= 4 else { return [] }
    return actions
  }
  static func one(_ s: String) -> Action? {
    if let key = shortcuts[s] { return .key(key) }
    if let mode = displays[s] { return .show(mode) }
    switch s {
    case "enter full screen": return .key(.fullscreen)
    case "click", "clic", "left click": return .click(.single)
    case "double click", "double clic": return .click(.double)
    case "right click", "right clic": return .click(.secondary)
    case "drag this", "start dragging": return .click(.drag)
    case "drop", "drop it here", "drop here": return .drop
    case "keep going", "continue": return .resume
    case "faster", "speed up": return .speed(1.5)
    case "slower", "slow down", "slow": return .speed(0.67)
    case "half speed": return .speed(0.5)
    case "precision mode": return .precision(true)
    case "normal speed", "normal mode": return .precision(false)
    case "again", "same thing", "do that again": return .repeatLast(1)
    case "do that twice": return .repeatLast(2)
    case "a little further", "go a little further", "a bit further":
      return .relative("further", .single)
    case "start scrolling", "scroll", "scroll down", "keep scrolling": return .scroll(1, false)
    case "scroll down to the comments", "scroll to comments", "scroll to the comments":
      return .comments
    case "scroll up": return .scroll(-1, false)
    case "scroll down a little": return .scroll(1, true)
    case "scroll up a little": return .scroll(-1, true)
    case "select the three most recent pdfs", "select the 3 most recent pdfs": return .pdf(3)
    default: break
    }
    for side in ["left", "right", "center", "maximize"] {
      if [
        "put this window on the " + side, "move window " + side, "move the window to the " + side,
        side + " window", side + " this window", "put this window on the " + side + " side",
      ].contains(s) {
        return .window(side)
      }
    }
    if ["left", "right", "up", "down"].contains(s) { return nil }
    var dir = s
    for word in ["move ", "go ", "diagonally ", "slightly ", "to the "] where dir.hasPrefix(word) {
      dir = String(dir.dropFirst(word.count))
    }
    let small = s.contains("slightly") || dir.hasSuffix(" a little")
    if dir.hasSuffix(" a little") { dir = String(dir.dropLast(9)) }
    if dir == "upright" { dir = "up right" }
    if dir == "downright" { dir = "down right" }
    if let (x, y) = directions[dir] { return .motion(x, y, small) }
    for prefix in ["search for ", "type ", "enter text "] where s.hasPrefix(prefix) {
      let text = String(s.dropFirst(prefix.count))
      guard !text.isEmpty, !sensitive(text) else { return nil }
      return .type(text, prefix == "search for ")
    }
    for prefix in ["open ", "go to ", "switch to ", "launch "] where s.hasPrefix(prefix) {
      let name = String(s.dropFirst(prefix.count))
      if apps.contains(name) { return .launch(name == "text edit" ? "textedit" : name) }
      if let site = sites[name] { return .website(site) }
      let domain = name.replacingOccurrences(of: " dot ", with: ".")
      if domain.range(of: #"^(?:[a-z0-9][a-z0-9-]*\.)+[a-z]{2,20}$"#, options: .regularExpression)
        != nil
      {
        return .website(domain)
      }
    }
    var q = s
    for prefix in ["no ", "i meant "] where q.hasPrefix(prefix) {
      q = String(q.dropFirst(prefix.count))
    }
    var g = Gesture.single
    if q.hasSuffix(" in a new tab") {
      q = String(q.dropLast(13))
      g = .newTab
    }
    var explicit = false
    for prefix in [
      "double click ", "right click ", "click on ", "click ", "select ", "open ", "focus ",
    ] where q.hasPrefix(prefix) {
      if prefix == "double click " { g = .double }
      if prefix == "right click " { g = .secondary }
      q = String(q.dropFirst(prefix.count))
      explicit = true
      break
    }
    if q.hasPrefix("the ") { q = String(q.dropFirst(4)) }
    if let n = number(q) { return .number(n, g) }
    if [
      "other one", "one below", "one above", "left one", "right one", "second one", "first one",
      "that button again",
    ].contains(q) || explicit && ["it", "that", "that channel"].contains(q) {
      return .relative(q, g)
    }
    guard explicit, !q.isEmpty, q.count < 96, !sensitive(q) else { return nil }
    return .target(q, g)
  }
  static func validSpelling(_ text: String) -> Bool {
    !sensitive(text) && !clean(text).isEmpty
      && text.range(of: #"^[\p{L}\p{M}\d .+'’_-]{1,60}$"#, options: .regularExpression) != nil
  }
  /// Spelling corrections apply after the grammar has selected one text action.
  /// Substitutions never go back to the command parser.
  static func preservingText(_ plan: [Action], original: String, spellings: [String: String])
    -> [Action]
  {
    guard plan.count == 1, case .type(let normalized, let submit) = plan[0] else { return plan }
    var text = normalized
    let raw = original.trimmingCharacters(in: .whitespacesAndNewlines)
    let prefixes = submit ? ["search for "] : ["type ", "enter text "]
    if let prefix = prefixes.first(where: { raw.lowercased().hasPrefix($0) }) {
      var body = String(raw.dropFirst(prefix.count))
      if body.hasSuffix(".") { body.removeLast() }
      if clean(body) == normalized { text = body }
    }
    let entries = spellings.filter { validSpelling($0.key) && validSpelling($0.value) }
    if !entries.isEmpty {
      let alternatives = entries.keys.sorted { $0.count > $1.count }
        .map(NSRegularExpression.escapedPattern).joined(separator: "|")
      if let words = try? NSRegularExpression(
        pattern: #"\b(?:"# + alternatives + #")\b"#, options: .caseInsensitive)
      {
        let copy = NSMutableString(string: text)
        for match in words.matches(in: text, range: NSRange(location: 0, length: copy.length))
          .reversed()
        {
          if let value = entries[copy.substring(with: match.range).lowercased()] {
            copy.replaceCharacters(in: match.range, with: value)
          }
        }
        text = copy as String
      }
    }
    guard text.count <= 500, !sensitive(text),
      !text.unicodeScalars.contains(where: CharacterSet.controlCharacters.contains)
    else { return [] }
    return [.type(text, submit)]
  }
  static func sensitive(_ text: String) -> Bool {
    let s = clean(text)
    if s.range(of: #"(^| )[0-9]{4,8}( |$)"#, options: .regularExpression) != nil { return true }
    return [
      "password", "passcode", "credential", "verification code", "one time", "security code",
      "authentication", "two factor", "credit card", "pin code", "recovery key", "otp", "sign in",
      "log in",
    ].contains(where: s.contains)
  }
}
