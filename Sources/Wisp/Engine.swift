import AppKit

enum Pending {
  case click(Target, CGPoint, Gesture)
  case submit(AXUIElement)
  case close(AXUIElement)
  case teach(String, String)
  case search(Goal, AXUIElement)
  case proposal(ReviewedPlan, AXUIElement)
}
struct Approval {
  let id = UUID()
  let pid: pid_t
  let operation: Pending
  let presentedAt: Double
  var expires: Double { presentedAt + 12 }

  init(pid: pid_t, operation: Pending, presentedAt: Double = now()) {
    self.pid = pid
    self.operation = operation
    self.presentedAt = presentedAt
  }

  func valid(_ active: pid_t, at time: Double = now()) -> Bool {
    pid == active && time > presentedAt && time < expires
  }

  func permits(_ spokenID: UUID?, in active: pid_t, at time: Double = now()) -> Bool {
    spokenID == id && valid(active, at: time)
  }
}

@MainActor final class Engine {
  let motor = Motor()
  let overlay = Overlay()
  let index = Index()
  let ground = Grounder()
  var notify: (String, String) -> Void = { _, _ in }
  var pause: () -> Void = {}
  var saveAlias: (String, String) -> Void = { _, _ in }
  var report: (Double) -> Void = { _ in }
  var usage = [String: Int]()
  var grid = [CGRect]()
  var display = 0
  var choices = [Target](), page = 0, choiceGesture = Gesture.single
  var history = [Target](), candidates = [Target](), items = [Target]()
  var last: Action?, movement: Action?
  var memory = SessionMemory()
  var scene: SceneKey?
  var context = Context()
  var pending: Approval?
  var owner: pid_t = -1
  var previousApp: NSRunningApplication?
  var work: Task<Void, Never>?
  private var preview: Task<Void, Never>?
  var serial = 0
  var running = false
  var launching: Int?
  var openingBrowser: String?
  var planner: LocalPlanner?
  var busyVision = false
  var visionExpiry: Task<Void, Never>?
  var snap: Target?
  private var expiry: Task<Void, Never>?
  private var confirmationExpiry: Task<Void, Never>?
  let defaults = UserDefaults.standard
  var automation: Bool {
    running || motor.active || pending != nil || !grid.isEmpty || !choices.isEmpty
  }
  init() {
    motor.onMove = { [weak self] p in
      guard let self, self.defaults.bool(forKey: "snap"), !self.motor.dragging else { return }
      let target = self.items.first { $0.pid == front && $0.rect.center.distance(p) < 10 }
      if self.snap?.rect != target?.rect {
        self.snap = target
        if let target { self.highlight(target, brief: true) }
      }
    }
  }
  func resetSelection() {
    grid = []
    choices = []
    page = 0
    pending = nil
    snap = nil
    overlay.clear()
  }
  func storeScene() {
    context.movement = movement
    context.previous = last
    context.speed = motor.scale
    memory.save(context, for: scene)
  }
  func activateScene(_ key: SceneKey?) {
    guard key != scene || now() - context.touched > memory.expiry else { return }
    if scene != key { storeScene() }
    scene = key
    context = memory.restore(key)
    movement = context.movement
    last = context.previous
    motor.scale = context.speed
    resetSelection()
    items = []
    history = []
    candidates = []
    Task { await index.clear() }
  }
  func changedApp(_ app: NSRunningApplication?) {
    if owner != front {
      // Only a deliberate app launch can carry a plan across activation. launch() checks
      // the returned process before continuing, even if another app momentarily came forward.
      if let openingBrowser,
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier != openingBrowser
      {
        cancel()
      } else if launching != serial {
        cancel()
      } else {
        motor.stop()
      }
      storeScene()
      scene = nil
      context = Context()
      motor.scale = 1
      owner = front
      previousApp = app
      history = []
      candidates = []
      items = []
      last = nil
      movement = nil
      resetSelection()
      Task { await index.clear() }
    }
  }
  func cancel(clear: Bool = true) {
    serial += 1
    openingBrowser = nil
    planner?.cancel()
    planner = nil
    motor.stop()
    work?.cancel()
    work = nil
    preview?.cancel()
    if busyVision {
      ground.cancel()
      busyVision = false
    }
    running = false
    if clear { resetSelection() }
  }
  func forget() {
    expiry?.cancel()
    confirmationExpiry?.cancel()
    cancel()
    last = nil
    movement = nil
    history = []
    items = []
    candidates = []
    context = Context()
    scene = nil
    memory = SessionMemory()
    motor.scale = 1
    usage = [:]
    Task { await index.clear() }
  }
  func highlight(_ t: Target, brief: Bool) {
    overlay.draw([Badge(rect: t.rect, number: nil)], brief: brief)
  }
  func partial(_ text: String) {
    guard !running, pending == nil, grid.isEmpty, choices.isEmpty,
      case .target(let q, _) = Parser.parse(text).first, q.count >= 3
    else { return }
    let pid = front
    preview?.cancel()
    preview = Task {
      if let list = try? await index.list(pid), !Task.isCancelled, pid == front,
        let first = Ranking.matches(q, list).first
      {
        highlight(first, brief: true)
      }
    }
  }
  func accept(_ transcript: String, aliases: [String: String], approvalID: UUID? = nil) {
    expiry?.cancel()
    expiry = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 120_000_000_000)
      if !Task.isCancelled { self?.forget() }
    }
    let start = now()
    if planner != nil { cancel() }
    let plan = Parser.preservingText(
      Parser.parse(transcript, aliases: aliases), original: transcript,
      spellings: defaults.dictionary(forKey: "spellings") as? [String: String] ?? [:])
    preview?.cancel()
    guard !plan.isEmpty else {
      if pending == nil, !motor.active, !running, aliases[Parser.clean(transcript)] == nil,
        suggest(transcript)
      {
        return
      }
      if pending != nil { resetSelection() }
      notify("Try again", "Say Show Grid for precise control")
      return
    }
    if plan == [.pause] {
      pause()
      return
    }
    if motor.active, case .relative(let phrase, _) = plan.first, phrase != "further" {
      // Misheard landing words must not turn a moving pointer into a relative click.
      cancel()
      notify("Stopped", "Repeat the selection")
      return
    }
    if plan == [.stop] {
      let landing = snap
      cancel()
      if let t = landing, t.pid == front, t.rect.center.distance(pointer) < 10 {
        work = Task {
          if await checked(t, t.rect.center), !Task.isCancelled,
            t.rect.center.distance(pointer) < 10
          {
            motor.move(to: t.rect.center)
          }
        }
      }
      notify("Stopped", "")
      return
    }
    guard AXIsProcessTrusted() else {
      notify("Accessibility needed", "Open WhisperMouse settings")
      return
    }
    if plan != [.confirm] && pending != nil { resetSelection() }
    if case .speed(let f) = plan.first, plan.count == 1, motor.active {
      motor.scale = min(4, max(0.1, motor.scale * f))
      notify("Speed", "\(Int(motor.scale*100))%")
      return
    }
    serial += 1
    let current = serial
    work?.cancel()
    if busyVision {
      ground.cancel()
      busyVision = false
    }
    if running { motor.stop() }
    running = true
    let expected = front
    work = Task {
      defer {
        if current == serial {
          running = false
          report((now() - start) * 1000)
        }
      }
      do {
        guard expected == front else { throw Fault("App changed") }
        var expectedApp = expected
        for (i, step) in plan.enumerated() {
          try Task.checkCancellation()
          if i > 0 { try await Task.sleep(nanoseconds: 220_000_000) }
          guard expectedApp == front else { throw Fault("App changed") }
          if step.needsScene && !(step.isGridAction && !grid.isEmpty) {
            let key = await background { SceneKey.read(expectedApp) }
            try Task.checkCancellation()
            guard expectedApp == front else { throw Fault("App changed") }
            activateScene(key)
          }
          guard AX.allowed(front) || step.isNavigation else { throw Fault("Protected app") }
          try await execute(step, approvalID: approvalID)
          try Task.checkCancellation()
          if step.isNavigation { expectedApp = front }
          if step.replayable { last = step }
          context.touched = now()
          if pending != nil || !choices.isEmpty { break }
          usage[step.category, default: 0] += 1
        }
      } catch {
        if current == serial {
          motor.stop()
          resetSelection()
          notify("Stopped", error.localizedDescription)
        }
      }
    }
  }
  func execute(_ step: Action, approvalID: UUID? = nil) async throws {
    try Task.checkCancellation()
    let pid = front
    switch step {
    case .stop, .pause: return
    case .goal(let goal):
      motor.stop()
      resetSelection()
      if case .search = goal {
        guard let window = await background({ AX.window(pid) }), front == pid, !Task.isCancelled
        else {
          throw Fault("Window changed")
        }
        request(.search(goal, window), pid, goal.title)
      } else {
        try await pursue(goal)
      }
    case .confirm:
      guard let approval = pending, approval.permits(approvalID, in: pid) else {
        throw Fault("No matching confirmation. Repeat the command.")
      }
      pending = nil
      switch approval.operation {
      case .click(let t, let p, let g): try await hit(t, p, g, confirmed: true)
      case .submit(let field):
        guard try await focusedField(pid) == field, front == pid else {
          throw Fault("Field changed")
        }
        Motor.stroke(36, [], pid)
      case .close(let window):
        guard await background({ AX.window(pid) }) == window, front == pid, !Task.isCancelled else {
          throw Fault("Window changed")
        }
        guard Motor.key(.close, pid: pid) else { throw Fault("Shortcut unavailable") }
      case .search(let goal, let window):
        guard await background({ AX.window(pid) }) == window, front == pid, !Task.isCancelled,
          approval.valid(pid)
        else { throw Fault("Search expired or window changed") }
        try await pursue(goal)
      case .proposal(let reviewed, let window):
        guard await background({ AX.window(pid) == window && AX.safeFocus(pid) }), front == pid,
          !Task.isCancelled, approval.valid(pid)
        else { throw Fault("Plan expired or window changed") }
        try await pursue(reviewed.route, title: reviewed.title, origin: window)
      case .teach(let name, let value):
        saveAlias(name, value)
        notify("Learned", name)
      }
    case .learn(let k, let v):
      var value = v
      if v == "open this application" {
        let app = Parser.clean(NSWorkspace.shared.frontmostApplication?.localizedName ?? "")
        guard Parser.apps.contains(app) else { throw Fault("App isn’t on the launch list") }
        value = "open " + app
      }
      request(.teach(k, value), pid, "Save “\(k)”")
    case .repeatLast(let count):
      guard let previous = last, previous.replayable else { throw Fault("Nothing safe to repeat") }
      for _ in 0..<count {
        try Task.checkCancellation()
        guard pid == front else { throw Fault("App changed") }
        try await execute(previous)
        if pending != nil || !choices.isEmpty { break }
      }
    case .speed(let f):
      motor.scale = min(4, max(0.1, motor.scale * f))
      notify("Speed", "\(Int(motor.scale*100))%")
    case .precision(let on):
      motor.precision = on
      motor.scale = 1
      notify(on ? "Precision" : "Normal speed", "")
    case .resume:
      guard let movement else { throw Fault("No movement yet") }
      try await execute(movement)
    case .motion(let x, let y, let small):
      resetSelection()
      if defaults.bool(forKey: "snap") && !small {
        preview = Task {
          if let fresh = try? await index.list(pid), !Task.isCancelled, pid == front {
            items = fresh
          }
        }
      }
      motor.begin(x, y, 0, small)
      movement = .motion(x, y, false)
    case .comments:
      motor.stop()
      resetSelection()
      let version = serial
      let deadline = now() + 9
      defer { if version == serial { motor.stop() } }
      while now() < deadline {
        try Task.checkCancellation()
        guard pid == front else { throw Fault("App changed") }
        let found = await background { AX.commentsVisible(pid) }
        try Task.checkCancellation()
        guard pid == front else { throw Fault("App changed") }
        if found {
          notify("Comments", "")
          return
        }
        if !motor.active {
          motor.begin(0, 0, 1, false)
          movement = .scroll(1, false)
        }
        try await Task.sleep(nanoseconds: 220_000_000)
      }
      throw Fault("Comments not found")
    case .scroll(let direction, let small):
      resetSelection()
      motor.begin(0, 0, direction, small)
      movement = .scroll(direction, false)
      await index.clear()
    case .drop: motor.stop()
    case .key(let key):
      motor.stop()
      resetSelection()
      if key == .switchApp {
        guard let previousApp else { throw Fault("No previous app") }
        previousApp.activate()
        return
      }
      guard await background({ AX.safeFocus(pid) }), pid == front, !Task.isCancelled else {
        throw Fault("Protected field")
      }
      if key == .close {
        guard browser(pid) else { throw Fault("Use a browser for this command") }
        guard let w = await background({ AX.window(pid) }), !Task.isCancelled else {
          throw Fault("No window")
        }
        request(.close(w), pid, "Close tab")
      } else {
        if [.back, .forward, .refresh, .next, .previous, .newTab, .address, .skip, .rewind]
          .contains(key) && !browser(pid)
        {
          throw Fault("Use a browser for this command")
        }
        if key == .back { context.back() }
        guard Motor.key(key, pid: pid) else { throw Fault("Shortcut unavailable") }
      }
      await index.clear()
    case .window(let side):
      motor.stop()
      resetSelection()
      let screens = NSScreen.screens.map { $0.visibleFrame.flipped }
      try await cancellable { try AX.tile(pid, side: side, displays: screens) }
      await index.clear()
    case .launch(let name):
      motor.stop()
      resetSelection()
      let version = serial
      launching = version
      defer { if launching == version { launching = nil } }
      try await launch(name)
    case .website(let host):
      motor.stop()
      resetSelection()
      guard let url = URL(string: "https://" + host), url.host == host else {
        throw Fault("Unknown website")
      }
      if browser(pid), let app = NSRunningApplication(processIdentifier: pid)?.bundleURL {
        _ = try await NSWorkspace.shared.open([url], withApplicationAt: app, configuration: .init())
      } else {
        NSWorkspace.shared.open(url)
      }
    case .type(let text, let submit):
      motor.stop()
      resetSelection()
      let field = try await focusedField(pid)
      let chars = Array(text)
      for i in stride(from: 0, to: chars.count, by: 12) {
        guard front == pid, try await focusedField(pid) == field, !Task.isCancelled else {
          throw Fault("Field changed")
        }
        Motor.stroke(0, [], pid, text: String(chars[i..<min(i + 12, chars.count)]))
      }
      if submit { request(.submit(field), pid, "Submit search") }
    case .pdf(let count): _ = try await selectPDFs(count)
    case .show(let mode): try await show(mode)
    case .number(let n, let g):
      if let r = grid.last {
        guard n <= 9, grid.count < 7 else { throw Fault("Choose 1 to 9, or click") }
        let tile = r.cell(n)
        grid.append(tile)
        motor.move(to: tile.center)
        drawGrid()
      } else {
        guard page <= choices.count, n <= min(24, choices.count - page) else {
          throw Fault("Say Show Numbers first")
        }
        let item = choices[page + n - 1]
        let gesture = g == .single ? choiceGesture : g
        resetSelection()
        try await hit(item, item.rect.center, gesture)
      }
    case .click(let g):
      candidates = []
      let p = grid.last?.center ?? pointer
      motor.stop()
      resetSelection()
      guard let t = await background({ AX.at(p, pid: pid) }), !Task.isCancelled, pid == front else {
        throw Fault("No safe target here")
      }
      try await hit(t, p, g)
    case .target(let q, let g):
      motor.stop()
      resetSelection()
      try await find(q, g, pid)
    case .relative(let q, let g):
      if q == "further" {
        guard let movement else { throw Fault("No movement yet") }
        switch movement {
        case .motion(let x, let y, _): try await execute(.motion(x, y, true))
        case .scroll(let d, _): try await execute(.scroll(d, true))
        default: break
        }
        return
      }
      let fresh = try await index.list(pid, refresh: true)
      try Task.checkCancellation()
      guard pid == front else { throw Fault("App changed") }
      let result: [Target]
      if !choices.isEmpty && ["left one", "right one"].contains(q) {
        let sorted = choices.sorted { $0.rect.midX < $1.rect.midX }
        let pick = q == "left one" ? sorted.first : sorted.last
        result = pick.map { Bookmark($0).reacquire(fresh) } ?? []
      } else {
        result = context.resolve(q, in: fresh)
      }
      resetSelection()
      if result.count == 1, let t = result.first {
        try await hit(t, t.rect.center, g)
      } else {
        try choose(result, g)
      }
    }
  }
  func request(_ op: Pending, _ pid: pid_t, _ title: String) {
    confirmationExpiry?.cancel()
    pending = nil
    let version = serial
    notify("Say “confirm action”", title)
    // Timestamp after the synchronous HUD update. Buffered speech recorded before
    // this prompt cannot authorize it, even if its transcript arrives later.
    guard serial == version, !Task.isCancelled else { return }
    let approval = Approval(pid: pid, operation: op)
    pending = approval
    let id = approval.id
    confirmationExpiry = Task { [weak self] in
      try? await Task.sleep(nanoseconds: 12_000_000_000)
      if !Task.isCancelled, let self, self.pending?.id == id {
        self.resetSelection()
        self.notify("Expired", "Choose again")
      }
    }
  }
  func checked(_ t: Target, _ p: CGPoint) async -> Bool {
    await background { AX.valid(t, point: p) }
  }
  func hit(_ t: Target, _ p: CGPoint, _ g: Gesture, confirmed: Bool = false) async throws {
    try Task.checkCancellation()
    guard t.pid == front, AX.allowed(t.pid) else { throw Fault("App changed") }
    if !confirmed
      && (t.needsConfirmation || g == .drag || g == .double || g == .secondary
        || t.rect.width > 900 && !t.field)
    {
      guard t.name.count <= 175 else { throw Fault("Control label too long to review") }
      highlight(t, brief: false)
      request(.click(t, p, g), t.pid, t.name.isEmpty ? "Click here" : t.name)
      return
    }
    if t.visual {
      let fresh = try await Snapshot.capture(t.pid)
      guard t.digest != nil, fresh.fingerprint(p) == t.digest,
        await background({ AX.hit(p, pid: t.pid) != nil })
      else { throw Fault("Screen changed. Choose again.") }
    } else if !(await checked(t, p)) {
      throw Fault("Target moved. Choose again.")
    }
    try Task.checkCancellation()
    guard t.pid == front else { throw Fault("App changed") }
    motor.click(g, at: p)
    context.record(t, ordered: candidates)
    history = Array((history + [t]).suffix(6))
    highlight(t, brief: true)
    await index.clear()
  }
  func show(_ mode: OverlayMode) async throws {
    motor.stop()
    let pid = front
    let screens = NSScreen.screens.map { $0.frame.flipped }
    guard !screens.isEmpty else { return }
    switch mode {
    case .hide: resetSelection()
    case .grid, .window, .display:
      resetSelection()
      display =
        mode == .display
        ? (display + 1) % screens.count : screens.firstIndex(where: { $0.contains(pointer) }) ?? 0
      let window = mode == .window ? await background({ AX.window(pid).flatMap(AX.rect) }) : nil
      try Task.checkCancellation()
      grid = [window ?? screens[display]]
      drawGrid()
    case .parent:
      if grid.count > 1 {
        grid.removeLast()
        if let r = grid.last { motor.move(to: r.center) }
        drawGrid()
      } else if page >= 24 {
        page -= 24
        drawNumbers()
      } else {
        resetSelection()
      }
    case .more:
      if !choices.isEmpty {
        page = page + 24 < choices.count ? page + 24 : 0
        drawNumbers()
      }
    default:
      resetSelection()
      let list = try await index.list(pid, refresh: true)
      guard pid == front, !Task.isCancelled else { return }
      items = list
      let filtered = list.filter {
        mode == .buttons ? $0.role.contains("Button") : mode == .links ? $0.role == "AXLink" : true
      }
      try choose(filtered, .single)
    }
  }
  func drawGrid() {
    guard let r = grid.last else { return }
    if r.width < 48 || r.height < 48 {
      overlay.draw([Badge(rect: r, number: nil)])
      return
    }
    overlay.draw((1...9).map { Badge(rect: r.cell($0), number: $0) }, grid: true)
  }
  func choose(_ found: [Target], _ g: Gesture) throws {
    guard !found.isEmpty else { throw Fault("No matches. Say Show Grid.") }
    context.alternatives = found.prefix(64).map(Bookmark.init)
    candidates = found
    choices = found
    choiceGesture = g
    page = 0
    drawNumbers()
  }
  func drawNumbers() {
    let visible = choices.dropFirst(page).prefix(24)
    overlay.draw(visible.enumerated().map { Badge(rect: $0.element.rect, number: $0.offset + 1) })
    notify(
      "Pick a number",
      choices.count > 24 ? "Say More Numbers for the next page" : "1 – \(visible.count)")
  }
  func find(_ q: String, _ g: Gesture, _ pid: pid_t) async throws {
    let list = try await index.list(pid)
    try Task.checkCancellation()
    guard front == pid else { return }
    items = list
    var found = Ranking.matches(q, list, recent: history.last?.rect)
    if found.isEmpty, defaults.bool(forKey: "visual"), CGPreflightScreenCaptureAccess() {
      notify("Looking", q)
      let shot = try await Snapshot.capture(pid)
      let words = try await backgroundThrowing { try shot.ocr() }
      found = Ranking.matches(q, words)
      try Task.checkCancellation()
      if found.isEmpty && defaults.bool(forKey: "venus") && Grounder.installed {
        busyVision = true
        let version = serial
        visionExpiry?.cancel()
        defer { if version == serial { busyVision = false } }
        notify("Locating", q)
        if let point = try await ground.point(shot, query: q) { found = [point] }
        visionExpiry = Task {
          try? await Task.sleep(nanoseconds: 45_000_000_000)
          if !Task.isCancelled { ground.cancel() }
        }
      }
    }
    try Task.checkCancellation()
    guard front == pid else { return }
    candidates = Ranking.ordinal(q, list)?.1 ?? found
    if found.count == 1, let item = found.first {
      try await hit(item, item.rect.center, g)
    } else {
      try choose(found, g)
    }
  }
  func focusedField(_ pid: pid_t) async throws -> AXUIElement {
    let field = await background { () -> AXUIElement? in
      guard let ref = AX.focused(pid), let item = AX.describe(ref, pid: pid), item.field,
        !Parser.sensitive(item.name)
      else { return nil }
      return ref
    }
    try Task.checkCancellation()
    guard let field, front == pid else { throw Fault("Select a regular text field first") }
    return field
  }
  func browser(_ pid: pid_t) -> Bool {
    BrowserLaunch.isBrowser(pid)
  }
  func launch(_ name: String) async throws {
    if ["downloads", "desktop", "documents"].contains(name) {
      let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
        name.capitalized)
      guard NSWorkspace.shared.open(path) else { throw Fault("Folder unavailable") }
      for _ in 0..<20
      where NSWorkspace.shared.frontmostApplication?.bundleIdentifier != "com.apple.finder" {
        try await Task.sleep(nanoseconds: 50_000_000)
      }
      guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
        throw Fault("Finder did not come forward")
      }
      return
    }
    let app =
      ["chrome": "Google Chrome", "text edit": "TextEdit", "brave": "Brave Browser"][name] ?? name
    let target = try await backgroundThrowing { () throws -> URL in
      for folder in [
        "/System/Applications", "/System/Library/CoreServices", "/Applications",
        "/System/Applications/Utilities", NSHomeDirectory() + "/Applications",
      ] {
        let path = URL(fileURLWithPath: folder)
        if let file = (try? FileManager.default.contentsOfDirectory(atPath: folder))?.first(where: {
          $0.lowercased() == app.lowercased() + ".app"
        }) {
          return path.appendingPathComponent(file)
        }
      }
      throw Fault("Application unavailable")
    }
    try Task.checkCancellation()
    let result = try await NSWorkspace.shared.openApplication(at: target, configuration: .init())
    for _ in 0..<20 where !result.isActive { try await Task.sleep(nanoseconds: 50_000_000) }
    guard result.isActive else { throw Fault("App did not come forward") }
  }
  func selectPDFs(_ count: Int) async throws -> [URL] {
    let owner = front
    guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == "com.apple.finder" else {
      throw Fault("Open Finder first")
    }
    let folder = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
    let files = try await backgroundThrowing {
      let list = try FileManager.default.contentsOfDirectory(
        at: folder, includingPropertiesForKeys: [.contentModificationDateKey],
        options: .skipsHiddenFiles)
      return list.filter { $0.pathExtension.lowercased() == "pdf" }.sorted {
        let lhs = try? $0.resourceValues(forKeys: [.contentModificationDateKey])
          .contentModificationDate
        let rhs = try? $1.resourceValues(forKeys: [.contentModificationDateKey])
          .contentModificationDate
        return (lhs ?? .distantPast) > (rhs ?? .distantPast)
      }
    }
    try Task.checkCancellation()
    guard !files.isEmpty else { throw Fault("No PDFs in Downloads") }
    guard front == owner, files.count >= count else {
      throw Fault("Finder changed or too few PDFs")
    }
    let selection = Array(files.prefix(count))
    NSWorkspace.shared.activateFileViewerSelecting(selection)
    return selection
  }
}
extension Action {
  var isGridAction: Bool {
    switch self {
    case .number, .click, .show(.parent), .show(.hide): return true
    default: return false
    }
  }
  var needsScene: Bool {
    switch self {
    case .goal, .target, .relative, .number, .confirm, .click, .key, .show, .type,
      .learn, .motion, .scroll, .comments, .resume, .repeatLast, .window, .precision, .speed:
      return true
    default: return false
    }
  }
  var isNavigation: Bool {
    switch self {
    case .launch, .website, .show, .key(.switchApp): return true
    default: return false
    }
  }
  var replayable: Bool {
    switch self {
    case .scroll, .motion, .speed, .precision, .window, .key(.zoomIn), .key(.zoomOut), .key(.skip),
      .key(.rewind), .key(.next), .key(.previous), .key(.louder), .key(.quieter):
      return true
    default: return false
    }
  }
  var category: String { String(describing: self).components(separatedBy: "(")[0] }
}
func background<T>(_ job: @escaping () -> T) async -> T {
  await Task.detached(priority: .userInitiated, operation: job).value
}
func backgroundThrowing<T>(_ job: @escaping () throws -> T) async throws -> T {
  try await Task.detached(priority: .userInitiated, operation: job).value
}
func cancellable(_ job: @escaping () throws -> Void) async throws {
  let task = Task.detached(priority: .userInitiated, operation: job)
  try await withTaskCancellationHandler(
    operation: { try await task.value }, onCancel: { task.cancel() })
}
