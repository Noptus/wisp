import Foundation

/// Interpret only links in an already visible, verified search page. Titles are
/// untrusted display text, never commands. No requests, redirects or URL expansion.
enum VideoResults {
  private static func value(
    _ url: URL, path: String, key: String, extras: Set<String>
  ) -> String? {
    guard url.baseURL == nil, url.absoluteString.utf8.count <= 8192,
      var parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.scheme?.lowercased() == "https",
      let host = parts.percentEncodedHost?.lowercased(),
      host == "www.youtube.com" || host == "youtube.com",
      parts.user == nil, parts.password == nil, parts.port == nil,
      parts.percentEncodedPath == path, parts.fragment == nil,
      let raw = parts.percentEncodedQuery
    else { return nil }
    // Form encoding uses "+" for space. Decode %2B only after replacing literal pluses.
    parts.percentEncodedQuery = raw.replacingOccurrences(of: "+", with: "%20")
    guard let items = parts.queryItems else { return nil }
    var seen = Set<String>()
    var result: String?
    for item in items {
      guard seen.insert(item.name).inserted, let text = item.value,
        text.rangeOfCharacter(from: .controlCharacters) == nil
      else { return nil }
      if item.name == key { result = text } else if !extras.contains(item.name) { return nil }
    }
    return result
  }

  static func verifiedPage(_ page: URL, query: String) -> Bool {
    guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
    return value(page, path: "/results", key: "search_query", extras: ["sp", "hl", "gl"]) == query
  }

  private static func videoID(_ url: URL) -> String? {
    guard let id = value(url, path: "/watch", key: "v", extras: ["pp", "si", "feature"]),
      id.utf8.count == 11,
      id.utf8.allSatisfy({
        switch $0 {
        case 45, 48...57, 65...90, 95, 97...122: return true
        default: return false
        }
      })
    else { return nil }
    return id
  }

  static func checkedVideo(_ url: URL) -> Bool { videoID(url) != nil }

  /// Read again immediately before dispatch. A retained AX object can change its destination.
  static func videoURL(_ target: Target) -> URL? {
    guard target.role == "AXLink", let ref = target.ref, let raw = AX.get(ref, "AXURL"),
      let url = (raw as? URL) ?? (raw as? String).flatMap({ URL(string: $0) }),
      checkedVideo(url)
    else { return nil }
    return url
  }

  static func ranked(_ list: [Target], page: URL, query: String) -> [Target] {
    ranked(list, page: page, query: query, destination: videoURL)
  }

  private static func likelyResult(_ target: Target) -> Bool {
    let box = target.rect
    guard target.role == "AXLink", box.minX.isFinite, box.minY.isFinite,
      box.width.isFinite, box.width >= 96, (16...420).contains(box.height),
      box.width >= box.height * 1.25
    else { return false }
    let label = target.name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard label.contains(where: \.isLetter), !label.contains("#shorts"),
      !["ad", "ads", "sponsored", "advertisement", "shorts", "menu"].contains(
        label.prefix(while: \.isLetter).description)
    else { return false }
    return ![
      "more actions", "action menu", "watch later", "add to queue", "play all",
      "show more", "save to playlist", "video options",
    ].contains(label)
  }

  static func ranked(
    _ list: [Target], page: URL, query: String, destination: (Target) -> URL?
  ) -> [Target] {
    guard verifiedPage(page, query: query) else { return [] }
    let ordered = list.filter(likelyResult).sorted {
      ($0.rect.minY, $0.rect.minX) < ($1.rect.minY, $1.rect.minX)
    }
    var seen = Set<String>()
    var results = [Target]()
    for item in ordered {
      if Task.isCancelled { return [] }
      guard let url = destination(item), let id = videoID(url), seen.insert(id).inserted
      else { continue }
      results.append(item)
    }
    return results
  }

  static func check() throws {
    let root = "https://www.youtube.com"
    let page = URL(string: root + "/results?search_query=rome+history")!
    let query = "rome history"
    let watch = root + "/watch?v="
    let first = "Z9_-abcdefg"
    let second = "x1234567890"
    guard verifiedPage(page, query: query),
      verifiedPage(URL(string: root + "/results?search_query=C%2B%2B%20tips")!, query: "C++ tips"),
      !verifiedPage(page, query: "rome"),
      !verifiedPage(URL(string: page.absoluteString + "&search_query=other")!, query: query),
      !verifiedPage(
        URL(string: root + ".example/results?search_query=rome+history")!, query: query),
      checkedVideo(URL(string: watch + first + "&pp=ygU=")!)
    else { throw Fault("YouTube search identity") }
    for text in [
      "http://youtube.com/watch?v=" + first, root + ".example/watch?v=" + first,
      root + "@example.org/watch?v=" + first, "https://user@youtube.com/watch?v=" + first,
      root + ":8080/watch?v=" + first, root + "/shorts/" + first,
      root + "/redirect?q=" + watch + first, watch + "tooShort", watch + first + "x",
      watch + "1234567890!", watch + first + "&v=" + second, watch + first + "&list=PL123",
    ] {
      if let url = URL(string: text), checkedVideo(url) { throw Fault("Unsafe YouTube link") }
    }
    func link(_ name: String, _ y: Int, _ width: Int = 240, _ role: String = "AXLink") -> Target {
      Target(pid: 1, name: name, role: role, rect: CGRect(x: 0, y: y, width: width, height: 24))
    }
    let items = [
      link("Second result", 180), link("Menu", 5), link("Bad origin", 10),
      link("Sponsored · Offer", 20), link("Short clip #Shorts", 30), link("Icon", 40, 35),
      link("Press me", 50, 180, "AXButton"), link("12:45", 60), link("First result", 80),
      link("Repeated title", 90), link("Missing URL", 100), link("Short video", 110),
    ]
    func fixture(_ item: Target) -> URL? {
      switch item.name {
      case "Bad origin": return URL(string: root + ".example/watch?v=" + second)
      case "Short video": return URL(string: root + "/shorts/" + second)
      case "First result": return URL(string: watch + first)
      case "Repeated title": return URL(string: watch + first + "&pp=other")
      case "Missing URL": return nil
      default: return URL(string: watch + second)
      }
    }
    guard
      ranked(items, page: page, query: query, destination: fixture).map(\.name)
        == ["First result", "Second result"],
      ranked(items, page: page, query: "other", destination: fixture).isEmpty
    else { throw Fault("YouTube visible result ordering") }
  }
}
