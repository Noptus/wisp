import AppKit

/// All routes are finite. A probe may repeat, a side effect may not.
enum GoalRoute: Equatable {
  case open(String)
  case tile(String)
  case select(Int, info: Bool)
  case visit(URL)
  case badges(String, OverlayMode)
  case video(String, Int)
  case shortcut(Key)
  case nudge(Int)

  static func steps(_ goal: Goal) throws -> [GoalRoute] {
    switch goal {
    case .workspace(let left, let right):
      guard Parser.apps.contains(left), Parser.apps.contains(right), left != right else {
        throw Fault("Choose two different applications")
      }
      return [.open(left), .tile("left"), .open(right), .tile("right")]
    case .downloads(let count, let info):
      guard (1...10).contains(count) else { throw Fault("Invalid file count") }
      return [.open("downloads"), .select(count, info: info)]
    case .browse(let site, let mode):
      guard let host = Parser.sites[site], let url = URL(string: "https://www." + host + "/"),
        [.buttons, .numbers, .grid, .links].contains(mode)
      else { throw Fault("Site unavailable") }
      return [.visit(url), .badges(host, mode)]
    case .search(let site, let query, let ordinal):
      let base: String
      let key: String
      switch site {
      case "youtube": (base, key) = ("https://www.youtube.com/results", "search_query")
      case "wikipedia": (base, key) = ("https://en.wikipedia.org/wiki/Special:Search", "search")
      case "google": (base, key) = ("https://www.google.com/search", "q")
      case "github": (base, key) = ("https://github.com/search", "q")
      default: throw Fault("Site unavailable")
      }
      guard !query.isEmpty, query.count <= 120, !Parser.sensitive(query),
        var components = URLComponents(string: base)
      else { throw Fault("Check your search") }
      components.queryItems = [URLQueryItem(name: key, value: query)]
      components.percentEncodedQuery = components.percentEncodedQuery?.replacingOccurrences(
        of: "+", with: "%2B")
      guard let url = components.url else { throw Fault("Check your search") }
      guard let ordinal else { return [.visit(url)] }
      guard site == "youtube", (1...10).contains(ordinal) else { throw Fault("Invalid video") }
      return [.visit(url), .video(query, ordinal)]
    }
  }

  static func check() throws {
    let phrase = "Search YouTube for C++ and open the second video"
    let plan = Parser.parse(phrase)
    guard plan.count == 1, case .goal(let goal) = plan.first,
      case .search("youtube", "c++", 2) = goal,
      case .visit(let url) = try steps(goal).first, VideoResults.verifiedPage(url, query: "c++"),
      try steps(goal).last == .video("c++", 2), !plan[0].replayable,
      Parser.parse("open youtube and search for cats and then close tab").isEmpty,
      Parser.parse("type search youtube for cats") == [.type("search youtube for cats", false)],
      Parser.parse("search for cats") == [.type("cats", true)],
      try steps(.workspace(left: "safari", right: "notes")) == [
        .open("safari"), .tile("left"), .open("notes"), .tile("right"),
      ],
      try steps(.downloads(count: 3, info: true)) == [.open("downloads"), .select(3, info: true)]
    else { throw Fault("Invalid goal route") }
  }
}

extension AX {
  /// Only inspect the active document URL. Do not scrape text or address bar values.
  static func pageURL(_ window: AXUIElement) -> URL? {
    func url(_ ref: AXUIElement, _ key: String) -> URL? {
      guard let data = get(ref, key) else { return nil }
      return (data as? URL) ?? (data as? String).flatMap { URL(string: $0) }
    }
    if let page = url(window, "AXDocument"), page.scheme == "https" { return page }
    let start = now()
    var stack = [window]
    var cursor = 0
    while cursor < stack.count, cursor < 160, now() - start < 0.18 {
      let node = stack[cursor]
      cursor += 1
      guard safe(node), get(node, "AXHidden") as? Bool != true else { continue }
      let role = string(node, "AXRole")
      if role == "AXWebArea" { return url(node, "AXURL") }
      if ["AXTextField", "AXTextArea", "AXStaticText", "AXButton"].contains(role) { continue }
      let children =
        (get(node, "AXVisibleChildren") as? [AXUIElement])
        ?? (get(node, "AXChildren") as? [AXUIElement]) ?? []
      stack.append(contentsOf: children.prefix(200 - stack.count))
    }
    return nil
  }

  /// Refuse Get Info unless Finder exposes exactly the requested selection.
  static func selectedFiles(_ window: AXUIElement, match files: [URL]) -> Bool {
    let requested = Set(files.map { $0.standardizedFileURL })
    let start = now()
    var queue = [window]
    var position = 0
    while position < queue.count, now() - start < 0.24 {
      let node = queue[position]
      position += 1
      guard safe(node), get(node, "AXHidden") as? Bool != true else { continue }
      for attribute in ["AXSelectedChildren", "AXSelectedRows"] {
        guard let selection = get(node, attribute) as? [AXUIElement],
          selection.count == requested.count
        else { continue }
        let ids = selection.compactMap { item -> URL? in
          guard safe(item), let raw = get(item, "AXURL") else { return nil }
          let url = (raw as? URL) ?? (raw as? String).flatMap { URL(string: $0) }
          return url?.isFileURL == true ? url?.standardizedFileURL : nil
        }
        if Set(ids) == requested { return true }
      }
      let children =
        (get(node, "AXVisibleChildren") as? [AXUIElement])
        ?? (get(node, "AXChildren") as? [AXUIElement]) ?? []
      queue.append(contentsOf: children.prefix(240 - queue.count))
    }
    return false
  }
}

extension Engine {
  /// Only an explicit launch can change applications during a goal.
  func pursue(_ goal: Goal) async throws {
    try await pursue(GoalRoute.steps(goal), title: goal.title)
  }

  func pursue(_ route: [GoalRoute], title: String, origin: AXUIElement? = nil) async throws {
    let version = serial
    let deadline = now() + 24
    var expected = front
    var pinned: AXUIElement? = origin
    var destination: URL?
    let screen = (NSScreen.screens.first { $0.frame.flipped.contains(pointer) } ?? NSScreen.main)?
      .visibleFrame.flipped
    func verify() throws {
      try Task.checkCancellation()
      guard serial == version, front == expected else { throw Fault("Application changed") }
      guard now() < deadline else { throw Fault("Task timed out") }
    }
    for (i, step) in route.enumerated() {
      try verify()
      notify("Step \(i+1) of \(route.count)", title)
      switch step {
      case .shortcut, .nudge:
        let pid = expected
        guard browser(pid), let window = pinned else {
          throw Fault("Use a browser for this command")
        }
        if i > 0 { try await Task.sleep(for: .milliseconds(220)) }
        guard await background({ AX.window(pid) == window && AX.safeFocus(pid) }) else {
          throw Fault("Browser window changed")
        }
        try verify()
        if case .shortcut(let key) = step {
          guard TaskPlan.keyPhrases[key] != nil, Motor.key(key, pid: pid) else {
            throw Fault("Unsupported shortcut")
          }
          if key == .back { context.back() }
        } else if case .nudge(let direction) = step {
          let point = pointer
          guard await background({ AX.hit(point, pid: pid) != nil && AX.window(pid) == window }),
            point == pointer
          else {
            throw Fault("Move the pointer over the browser")
          }
          try verify()
          motor.begin(0, 0, direction, true)
        }
        await index.clear()
      case .open(let name):
        try await execute(.launch(name))
        try Task.checkCancellation()
        expected = front
        pinned = try await readyWindow(expected)
      case .tile(let side):
        let pid = expected
        guard let screen, let window = pinned else { throw Fault("Window missing") }
        try await cancellable {
          guard AX.window(pid) == window else { throw Fault("Window changed") }
          try AX.tile(pid, side: side, displays: [screen], expected: window)
        }
        let _: Bool = try await Readiness.wait(seconds: 1.6, timeout: "Couldn’t fit the window") {
          try verify()
          return await background {
            guard AX.window(pid) == window, let actual = AX.rect(window),
              abs(actual.width - screen.width / 2) < 35,
              abs(actual.minX - (side == "left" ? screen.minX : screen.midX)) < 35
            else { return nil }
            return true
          }
        }
      case .select(let count, let info):
        let files = try await selectPDFs(count)
        try verify()
        if info {
          let pid = expected
          let selection: AXUIElement = try await Readiness.wait(
            seconds: 3, timeout: "Couldn’t verify selection. Check Finder."
          ) {
            try verify()
            return await background {
              guard let w = AX.window(pid), AX.selectedFiles(w, match: files), AX.safeFocus(pid)
              else { return nil }
              return w
            }
          }
          try verify()
          guard AX.window(pid) == selection, Motor.key(.info, pid: pid) else {
            throw Fault("Selection changed")
          }
        }
      case .visit(let url):
        defer {
          if launching == version {
            launching = nil
            openingBrowser = nil
          }
        }
        let opened = try await BrowserLaunch.open(url, prefer: expected) { id in
          launching = version
          openingBrowser = id
        }
        destination = url
        expected = opened.processIdentifier
        try verify()
        await index.clear()
      case .badges(let host, let mode):
        let pid = expected
        guard let requested = destination, let hostname = requested.host,
          hostname == host || hostname == "www." + host || hostname == "en." + host
        else { throw Fault("Missing browser route") }
        func pageWindow() async -> AXUIElement? {
          await background {
            guard let window = AX.window(pid), let page = AX.pageURL(window),
              BrowserLaunch.matches(page, requested: requested)
            else { return nil }
            return window
          }
        }
        let window: AXUIElement = try await Readiness.wait(
          seconds: 8, timeout: "Couldn’t verify the new page"
        ) {
          try verify()
          guard let matched = await pageWindow() else { return nil }
          if mode == .grid { return matched }
          let list = try await self.index.list(pid, refresh: true)
          return list.contains {
            mode == .links
              ? $0.role == "AXLink" : mode == .buttons ? $0.role.contains("Button") : true
          } ? matched : nil
        }
        guard await pageWindow() == window else { throw Fault("Page changed") }
        try verify()
        activateScene(SceneKey(pid: pid, window: CFHash(window)))
        context.touched = now()
        try await show(mode)
        try verify()
        guard await pageWindow() == window else { throw Fault("Page changed") }
        return
      case .video(let query, let ordinal):
        try await openVideo(query: query, ordinal: ordinal, pid: expected)
        return
      }
      try verify()
    }
    notify("Done", title)
  }

  private func readyWindow(_ pid: pid_t) async throws -> AXUIElement {
    try await Readiness.wait(seconds: 4, timeout: "No active window") {
      guard front == pid else { throw Fault("Application changed") }
      return await background {
        guard AX.allowed(pid), let window = AX.window(pid), AX.rect(window) != nil,
          AX.string(window, "AXRole") == "AXWindow",
          AX.string(window, "AXSubrole") == "AXStandardWindow",
          AX.safeFocus(pid)
        else { return nil }
        return window
      }
    }
  }

  /// Observe two stable lists before activation. A slow or reordered page never triggers a retry click.
  private func openVideo(query: String, ordinal: Int, pid: pid_t) async throws {
    var previous: URL?
    let choice: ([Target], URL, AXUIElement) = try await Readiness.wait(
      seconds: 9, timeout: "Can’t verify that video. Try Show Links."
    ) {
      guard front == pid else { throw Fault("Browser changed") }
      let list = try await self.index.list(pid, refresh: true)
      try Task.checkCancellation()
      guard
        let (found, url, window) = await background({ () -> ([Target], URL, AXUIElement)? in
          guard let w = AX.window(pid), let page = AX.pageURL(w) else { return nil }
          let results = VideoResults.ranked(list, page: page, query: query)
          guard results.count >= ordinal, let url = VideoResults.videoURL(results[ordinal - 1])
          else { return nil }
          return (results, url, w)
        })
      else {
        previous = nil
        return nil
      }
      defer { previous = url }
      return previous == url ? (found, url, window) : nil
    }
    let (results, url, window) = choice
    let target = results[ordinal - 1]
    let point = target.rect.center
    guard !target.needsConfirmation,
      await background({
        AX.window(pid) == window
          && AX.pageURL(window).map { VideoResults.verifiedPage($0, query: query) } == true
          && AX.valid(target, point: point) && VideoResults.videoURL(target) == url
      }), front == pid, !Task.isCancelled
    else { throw Fault("Video changed or needs manual selection") }
    activateScene(SceneKey(pid: pid, window: CFHash(window)))
    candidates = results
    motor.click(.single, at: point)
    context.record(target, ordered: results)
    highlight(target, brief: true)
    await index.clear()
  }
}
