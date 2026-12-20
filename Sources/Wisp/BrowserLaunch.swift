import AppKit
import Security

/// Launch exactly one approved route. Acceptance by Launch Services identifies
/// the browser, not the document it eventually displays.
enum BrowserLaunch {
  private static let safari = "com.apple.Safari"
  private static let browsers: Set<String> = [
    safari, "com.apple.SafariTechnologyPreview", "com.google.Chrome", "company.thebrowser.Browser",
    "org.mozilla.firefox", "com.brave.Browser", "com.microsoft.edgemac", "ai.perplexity.comet",
    "com.vivaldi.Vivaldi",
  ]

  static func isBrowser(_ pid: pid_t) -> Bool {
    guard pid > 0, let app = NSRunningApplication(processIdentifier: pid), !app.isTerminated,
      let id = app.bundleIdentifier
    else { return false }
    return browsers.contains(id)
  }

  private static let homepages: Set<String> = [
    "https://www.youtube.com/", "https://www.google.com/", "https://www.wikipedia.org/",
    "https://www.github.com/", "https://www.apple.com/",
  ]
  private static let searches = [
    "https://www.youtube.com/results": "search_query",
    "https://en.wikipedia.org/wiki/Special:Search": "search",
    "https://www.google.com/search": "q",
    "https://github.com/search": "q",
  ]

  private static func approved(_ url: URL) -> Bool {
    guard url.baseURL == nil, url.absoluteString.utf8.count <= 2048 else { return false }
    if homepages.contains(url.absoluteString) { return true }
    let base = String(url.absoluteString.prefix { $0 != "?" })
    guard let key = searches[base],
      let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
      parts.fragment == nil, let items = parts.queryItems, items.count == 1,
      items[0].name == key, let value = items[0].value, value.count <= 120,
      value.wholeMatch(of: #/[\p{L}0-9][\p{L}\p{M}0-9 .+'’_]*/#) != nil,
      var canonical = URLComponents(string: base)
    else { return false }
    // Require the precise encoding from GoalRoute, including literal pluses in C++.
    canonical.queryItems = items
    canonical.percentEncodedQuery = canonical.percentEncodedQuery?.replacingOccurrences(
      of: "+", with: "%2B")
    return canonical.string == url.absoluteString
  }

  /// Validate the local executable's signed identifier before disclosing a query.
  /// Skip the potentially large resource catalog and prohibit certificate network traffic.
  private static func verified(_ app: URL, id: String) async -> Bool {
    guard browsers.contains(id), app.isFileURL, app.pathExtension == "app",
      Bundle(url: app)?.bundleIdentifier == id
    else { return false }
    let anchor = id.hasPrefix("com.apple.") ? "anchor apple" : "anchor apple generic"
    let rule = "identifier \"\(id)\" and \(anchor)"
    var requirement: SecRequirement?
    var code: SecStaticCode?
    let flags: SecCSFlags = [.noNetworkAccess, SecCSFlags(rawValue: kSecCSDoNotValidateResources)]
    guard SecRequirementCreateWithString(rule as CFString, [], &requirement) == errSecSuccess,
      let requirement, SecStaticCodeCreateWithPath(app as CFURL, [], &code) == errSecSuccess,
      let code
    else { return false }
    return SecStaticCodeCheckValidity(code, flags, requirement) == errSecSuccess
  }

  /// A same-host page can be an unrelated document or an old search.
  static func matches(_ page: URL, requested: URL) -> Bool {
    guard approved(requested), page.scheme == "https", page.port == nil, page.user == nil,
      page.password == nil,
      let host = requested.host?.lowercased(), let current = page.host?.lowercased(),
      current == host || current == "www." + host || "www." + current == host
    else { return false }
    if requested.query == nil { return page.path.isEmpty || page.path == "/" }
    guard
      let topic = URLComponents(url: requested, resolvingAgainstBaseURL: false)?.queryItems?.first,
      let expected = topic.value
    else { return false }
    if host == "www.youtube.com" { return VideoResults.verifiedPage(page, query: expected) }
    if host == "en.wikipedia.org", page.path.hasPrefix("/wiki/") {
      let article = String(page.path.dropFirst(6)).replacingOccurrences(of: "_", with: " ")
      if Parser.clean(article) == expected { return true }
    }
    guard page.path == requested.path,
      var parts = URLComponents(url: page, resolvingAgainstBaseURL: false),
      let raw = parts.percentEncodedQuery
    else { return false }
    parts.percentEncodedQuery = raw.replacingOccurrences(of: "+", with: "%20")
    return parts.queryItems?.filter({ $0.name == topic.name }) == [topic]
  }

  @MainActor static func open(
    _ url: URL, prefer pid: pid_t, willActivate: (String) -> Void = { _ in }
  ) async throws -> NSRunningApplication {
    try Task.checkCancellation()
    guard approved(url) else { throw Fault("Unsupported browser destination") }
    let workspace = NSWorkspace.shared
    guard let origin = workspace.frontmostApplication, origin.processIdentifier == pid else {
      throw Fault("Application changed")
    }

    let target: URL
    let id: String
    let reuse = isBrowser(pid)
    if reuse {
      guard let app = origin.bundleURL, let identifier = origin.bundleIdentifier,
        await verified(app, id: identifier)
      else { throw Fault("Couldn’t verify this browser") }
      (target, id) = (app, identifier)
    } else if let scheme = URL(string: "https://example.invalid/"),
      let app = workspace.urlForApplication(toOpen: scheme),
      let identifier = Bundle(url: app)?.bundleIdentifier, await verified(app, id: identifier)
    {
      (target, id) = (app, identifier)
    } else {
      guard let app = workspace.urlForApplication(withBundleIdentifier: safari),
        await verified(app, id: safari)
      else { throw Fault("Open a supported browser first") }
      (target, id) = (app, safari)
    }

    try Task.checkCancellation()
    guard workspace.frontmostApplication?.processIdentifier == pid, !origin.isTerminated else {
      throw Fault("Application changed")
    }
    let config = NSWorkspace.OpenConfiguration()
    config.activates = true
    willActivate(id)
    let opened = try await workspace.open([url], withApplicationAt: target, configuration: config)
    guard opened.bundleIdentifier == id, !reuse || opened.processIdentifier == pid,
      opened.bundleURL?.resolvingSymlinksInPath().path == target.resolvingSymlinksInPath().path
    else { throw Fault("Browser changed") }
    // Wait for activation only. Never resend a URL or force the browser back to the front.
    for _ in 0..<60 {
      try Task.checkCancellation()
      let current = workspace.frontmostApplication?.processIdentifier
      guard !opened.isTerminated,
        current == nil || current == pid || current == opened.processIdentifier
      else { throw Fault("Application changed") }
      if current == opened.processIdentifier && opened.isActive { return opened }
      try await Task.sleep(for: .milliseconds(50))
    }
    throw Fault("Browser did not come forward")
  }

  static func check() throws {
    guard browsers.contains("ai.perplexity.comet"), browsers.contains("com.vivaldi.Vivaldi"),
      !browsers.contains("ai.perplexity.comet.helper")
    else { throw Fault("Browser identity") }
    let query = URL(string: "https://www.youtube.com/results?search_query=the%20roman%20empire")!
    guard
      matches(
        URL(string: "https://www.youtube.com/results?search_query=the+roman+empire")!,
        requested: query),
      !matches(
        URL(string: "https://www.youtube.com/results?search_query=another")!, requested: query),
      !matches(
        URL(string: "https://github.com/settings")!,
        requested: URL(string: "https://www.github.com/")!)
    else { throw Fault("Wrong destination") }
    for text in homepages.union([
      "https://www.youtube.com/results?search_query=the%20roman%20empire",
      "https://www.google.com/search?q=c%2B%2B", "https://github.com/search?q=swift",
      "https://en.wikipedia.org/wiki/Special:Search?search=history",
    ]) {
      guard let url = URL(string: text), approved(url) else { throw Fault("Missing browser route") }
    }
    for text in [
      "http://www.youtube.com/", "file:///tmp/test", "javascript:alert(1)",
      "https://www.youtube.com.example.org/", "https://www.youtube.com@evil.example/",
      "https://user:pass@www.youtube.com/", "https://www.youtube.com:443/",
      "https://www.youtube.com/redirect?q=elsewhere", "https://www.google.com/search?q=",
      "https://www.google.com/search?q=x&q=y", "https://www.google.com/search?q=x#here",
      "https://www.google.com/search?q=a%0Ab", "https://www.google.com/search?q=a%26b",
      "https://github.com/search?query=swift", "https://www.youtube.com/results?search_query=x&v=y",
    ] {
      if let url = URL(string: text), approved(url) { throw Fault("Unsafe browser route") }
    }
  }
}
