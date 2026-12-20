import AppKit

/// Translate a validated proposal once. The general voice grammar, aliases and
/// keyboard text entry are deliberately inaccessible to a model.
struct ReviewedPlan {
  let route: [GoalRoute]
  let title: String

  init(_ plan: TaskPlan) throws {
    guard !plan.steps.isEmpty else { throw Fault("No safe action identified") }
    let ordered = try plan.steps.map(TaskPlan.Step.init)
    var labels = [String]()
    var result = [GoalRoute]()
    var host: String?
    var previousQuery: String?
    let unsupported = Fault("Use separate commands for this task")
    for (index, step) in ordered.enumerated() {
      switch step {
      case .app(let name):
        guard Parser.apps.contains(name), index == 0 else { throw unsupported }
        labels.append("Open " + name.capitalized)
        result.append(.open(name))
      case .tile(let side):
        labels.append("Tile " + side)
        result.append(.tile(side))
      case .search(let site, let topic):
        let goal = Goal.search(site: site, query: topic, ordinal: nil)
        result += try GoalRoute.steps(goal)
        labels.append(goal.title)
        previousQuery = topic
        host = Parser.sites[site]
      case .visit(let site):
        guard let domain = Parser.sites[site], let url = URL(string: "https://www." + domain + "/")
        else { throw unsupported }
        result.append(.visit(url))
        labels.append("Open " + domain)
        host = domain
      case .video(let n):
        guard let topic = previousQuery, index == ordered.count - 1 else { throw unsupported }
        result.append(.video(topic, n))
        labels.append("Open video \(n)")
      case .show(let kind):
        guard let host, let mode = OverlayMode(rawValue: kind), index == ordered.count - 1 else {
          throw unsupported
        }
        result.append(.badges(host, mode))
        labels.append("Show " + kind)
      case .key(let key):
        // Let the browser open an external URL using its tab policy. Never
        // send Cmd-T followed by a separate URL open, leaving a blank tab.
        if key == .newTab, index + 1 < ordered.count {
          switch ordered[index + 1] {
          case .visit, .search:
            labels.append("New tab if supported")
            continue
          default: break
          }
        }
        guard host == nil, TaskPlan.keyPhrases[key] != nil else { throw unsupported }
        result.append(.shortcut(key))
        let names: [Key: String] = [
          .next: "Next tab", .previous: "Previous tab", .newTab: "New tab",
          .zoomIn: "Zoom in", .zoomOut: "Zoom out", .fullscreen: "Full screen",
        ]
        labels.append(names[key] ?? key.rawValue.capitalized)
      case .scroll(let direction):
        guard host == nil else { throw unsupported }
        labels.append("Scroll " + direction + " a little")
        result.append(.nudge(direction == "down" ? 1 : -1))
      }
    }
    let summary = labels.joined(separator: " → ")
    guard !result.isEmpty, summary.count <= 175 else { throw unsupported }
    route = result
    title = summary
  }

  static func check() throws {
    let tests = try TaskExample.list(2)
    for example in tests where !example.expected.isEmpty {
      let checked = try TaskPlan(example.expected, input: example.input)
      let review = try ReviewedPlan(checked)
      guard !review.route.isEmpty, review.route.count <= 4 else { throw Fault("Empty route") }
    }
    let text = "Search YouTube. For the Roman Empire."
    guard
      Parser.parse(text) == [
        .goal(.search(site: "youtube", query: "the roman empire", ordinal: nil))
      ],
      case .visit(let url) = try ReviewedPlan(
        TaskPlan(["search:youtube:the roman empire"], input: "search youtube for the roman empire")
      ).route.first,
      url.absoluteString == "https://www.youtube.com/results?search_query=the%20roman%20empire"
    else { throw Fault("Search routing regression") }
    print("Compiled 92 reference routes without desktop execution")
  }
}

extension Engine {
  /// Only try this path after a final utterance misses the native grammar.
  func suggest(_ text: String) -> Bool {
    let selected = defaults.string(forKey: "localPlanner") ?? "auto"
    guard selected != "off", AXIsProcessTrusted(), AX.allowed(front), TaskPlan.eligible(text),
      grid.isEmpty, choices.isEmpty, !ToolPalette(text).choices.isEmpty
    else { return false }
    let model = selected == "auto" ? (LocalPlanner.appleReady ? "apple" : "mlx") : selected
    guard model == "apple" ? LocalPlanner.appleReady : LocalPlanner.mlxReady else { return false }
    cancel()
    let version = serial
    let pid = front
    let start = now()
    let local = LocalPlanner()
    planner = local
    running = true
    notify("Planning locally", "")
    work = Task {
      defer {
        local.cancel()
        if version == serial {
          running = false
          planner = nil
        }
      }
      do {
        guard let window = await background({ AX.safeFocus(pid) ? AX.window(pid) : nil }),
          pid == front, !Task.isCancelled
        else { throw Fault("Window changed") }
        let steps = try await local.infer(text, model: model, prompt: "guided")
        try Task.checkCancellation()
        let plan = try TaskPlan(steps, input: text)
        guard Set(plan.steps).isSubset(of: ToolPalette(text).choices) else {
          throw Fault("Unsupported operation")
        }
        let proposal = try ReviewedPlan(plan)
        guard await background({ AX.window(pid) == window && AX.safeFocus(pid) }), pid == front,
          !Task.isCancelled, version == serial, now() - start < 10
        else { throw Fault("Window changed or plan expired") }
        activateScene(SceneKey(pid: pid, window: CFHash(window)))
        context.touched = now()
        request(.proposal(proposal, window), pid, proposal.title)
      } catch {
        if version == serial, !Task.isCancelled { notify("Try again", "Use a shorter command") }
      }
    }
    return true
  }
}
