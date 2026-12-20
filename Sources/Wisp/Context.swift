import AppKit

/// Only immutable descriptions survive a window switch. Never retain a live AX handle in memory here.
struct Bookmark {
  let name: String, role: String, box: CGRect
  init(_ t: Target) {
    name = t.name
    role = t.role
    box = t.rect
  }
  func reacquire(_ fresh: [Target]) -> [Target] {
    guard !name.isEmpty else { return [] }
    let same = fresh.filter { $0.name == name && $0.role == role }
    return same.sorted { $0.rect.center.distance(box.center) < $1.rect.center.distance(box.center) }
  }
}
struct SceneKey: Hashable {
  let pid: pid_t
  let window: CFHashCode
  static func read(_ pid: pid_t) -> SceneKey? {
    guard let w = AX.window(pid) else { return nil }
    return SceneKey(pid: pid, window: CFHash(w))
  }
}
struct Context {
  var recent = [Bookmark]()
  var alternatives = [Bookmark]()
  var navigation = [(Bookmark, [Bookmark])]()
  var movement: Action?
  var previous: Action?
  var speed = 1.0
  var touched = now()
  mutating func record(_ item: Target, ordered: [Target]) {
    guard !item.visual else { return }
    recent = Array((recent + [Bookmark(item)]).suffix(6))
    alternatives = Array(ordered.prefix(64)).map(Bookmark.init)
    if item.role == "AXLink" {
      navigation.append((Bookmark(item), alternatives))
      navigation = Array(navigation.suffix(4))
    }
  }
  mutating func back() {
    if let (target, options) = navigation.popLast() {
      recent = Array((recent + [target]).suffix(6))
      alternatives = options
    }
  }
  func resolve(_ phrase: String, in list: [Target]) -> [Target] {
    if phrase == "further" { return [] }
    let options = alternatives.flatMap { $0.reacquire(list).prefix(1) }
    switch phrase {
    case "first one": return Array(alternatives.prefix(1)).flatMap { $0.reacquire(list) }
    case "second one": return alternatives.count >= 2 ? alternatives[1].reacquire(list) : []
    case "it", "that", "that button again", "that channel":
      return recent.last?.reacquire(list) ?? []
    default: break
    }
    guard let origin = recent.last else { return [] }
    let found = origin.reacquire(list)
    if found.count > 1 { return found }
    guard let t = found.first else { return [] }
    if phrase == "other one" {
      let others = options.filter { $0.rect != t.rect }
      if !others.isEmpty { return others }
    }
    let sameRole = list.filter { $0.role == t.role }
    return Ranking.neighbor(phrase, from: t, items: sameRole).map { [$0] } ?? []
  }
}
struct SessionMemory {
  private var entries = [SceneKey: Context]()
  let expiry = 120.0
  mutating func save(_ value: Context, for key: SceneKey?, time: Double = now()) {
    guard let key else { return }
    var copy = value
    copy.touched = time
    entries[key] = copy
    if entries.count > 6, let oldest = entries.min(by: { $0.value.touched < $1.value.touched })?.key
    {
      entries.removeValue(forKey: oldest)
    }
  }
  mutating func restore(_ key: SceneKey?, time: Double = now()) -> Context {
    entries = entries.filter { time - $0.value.touched < expiry }
    guard let key else { return Context() }
    return entries[key] ?? Context()
  }
}

extension Ranking {
  static func ordinal(_ text: String, _ list: [Target]) -> (Int, [Target])? {
    guard let i = Parser.ordinals.firstIndex(where: { text.hasPrefix($0 + " ") }) else {
      return nil
    }
    let category = String(text.dropFirst(Parser.ordinals[i].count + 1))
    var items = list.filter { t in
      switch category {
      case "link", "result", "video": return t.role == "AXLink"
      case "button": return t.role.contains("Button")
      default: return score(t.label, category) > 0
      }
    }
    if ["result", "video"].contains(category) {
      let broad = items.filter { $0.rect.width > 120 && !$0.name.isEmpty }
      if broad.count > i { items = broad }
      var seen = Set<String>()
      items = items.filter { seen.insert($0.label).inserted }
    }
    return (i, items)
  }
}
extension AX {
  /// A bounded query for section headings. Static content never enters the command parser.
  static func commentsVisible(_ pid: pid_t) -> Bool {
    guard let w = window(pid), let bounds = rect(w) else { return false }
    let start = now()
    var queue = [w]
    var i = 0
    while i < queue.count && now() - start < 0.24 {
      if Task.isCancelled { return false }
      let e = queue[i]
      i += 1
      let role = string(e, "AXRole")
      if role == "AXHeading" || role == "AXStaticText" {
        guard let r = rect(e), bounds.contains(r.center), safe(e) else { continue }
        let name = role == "AXStaticText" ? string(e, "AXValue") : title(e)
        if isComments(name), let top = hit(r.center, pid: pid),
          CFEqual(top, e) || element(top, "AXParent").map({ CFEqual($0, e) }) == true
        {
          return true
        }
      }
      if ["AXTextField", "AXTextArea", "AXStaticText", "AXButton"].contains(role) { continue }
      let children =
        (get(e, "AXVisibleChildren") as? [AXUIElement]) ?? (get(e, "AXChildren") as? [AXUIElement])
        ?? []
      queue.append(contentsOf: children.prefix(max(0, 1000 - queue.count)))
    }
    return false
  }
  static func isComments(_ text: String) -> Bool {
    Parser.clean(text).range(
      of: #"^([0-9. ]+ )?comments( \([0-9 ]+\))?$"#, options: .regularExpression) != nil
  }
}
