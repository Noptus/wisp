import AppKit

/// A one-shot local diagnostic. Input is a line on stdin, never an argument, URL event, file or server.
enum PlannerCommand {
  static func run(_ args: [String]) async throws {
    guard args.count >= 2 else { throw Fault("Choose apple or mlx") }
    let model = args[1]
    let prompt = args.count > 2 ? args[2] : "guided"
    guard ["apple", "mlx"].contains(model), ["direct", "careful", "guided"].contains(prompt) else {
      throw Fault("Choose apple or mlx and direct, careful or guided")
    }
    if args[0] == "--tasks" {
      guard args.count == 4, let set = Int(args[3]) else { throw Fault("Choose suite 0, 1 or 2") }
      try await TaskExample.run(model: model, prompt: prompt, suite: set)
      return
    }
    guard args.count <= 3 || (args.count == 4 && args.last == "--execute"),
      let input = readLine(), TaskPlan.eligible(input)
    else { throw Fault("Missing or unsupported command") }
    let original = front
    let planner = LocalPlanner()
    defer { planner.cancel() }
    let t = now()
    let raw = try await planner.infer(input, model: model, prompt: prompt)
    let plan = try TaskPlan(raw, input: input)
    print(
      "Model", model, prompt, "ms", Int((now() - t) * 1000),
      String(decoding: try JSONEncoder().encode(plan.steps), as: UTF8.self))
    guard args.last == "--execute" else { return }
    guard now() - t < 12 else { throw Fault("Expired command") }
    // CLI execution has no second review dialog. Require the exact single
    // action, including all query words, to agree with the native grammar.
    let native = Parser.parse(input)
    if plan.steps == ["app:calculator"] {
      let name = Parser.clean(input)
      guard
        native == [.launch("calculator")]
          || name.wholeMatch(
            of: #/(?:please )?(?:bring up|open|launch|start) (?:the )?calculator(?: app)?/#) != nil
      else { throw Fault("Say Open Calculator to execute") }
    } else {
      guard native.count == 1, case .goal(.search(let site, let topic, nil)) = native[0],
        plan.steps == ["search:\(site):\(topic)"]
      else { throw Fault("Use a single explicit site search with matching query") }
    }
    try await dispatch(plan, pid: original)
  }
  /// No AX, key injection, form submission, or generic command interpretation from the CLI.
  @MainActor private static func dispatch(_ plan: TaskPlan, pid: pid_t) async throws {
    guard front == pid, plan.steps.count == 1, let action = plan.steps.first else {
      throw Fault("Need one reviewed action and unchanged focus")
    }
    if action == "app:calculator" {
      let url = URL(fileURLWithPath: "/System/Applications/Calculator.app")
      let app = try await NSWorkspace.shared.openApplication(at: url, configuration: .init())
      guard app.bundleIdentifier == "com.apple.calculator" else {
        throw Fault("Unexpected application")
      }
      let _: Bool = try await Readiness.wait(seconds: 4, timeout: "Calculator did not activate") {
        app.isActive ? true : nil
      }
      print("Active", app.bundleIdentifier ?? "", app.processIdentifier)
    } else {
      let parts = action.split(separator: ":").map(String.init)
      guard parts.count == 3, parts[0] == "search",
        let goal = Goal.parse("search \(parts[1]) for \(parts[2])"),
        case .search(let site, let query, nil) = goal, site == parts[1], query == parts[2],
        case .visit(let url) = try GoalRoute.steps(goal).first
      else {
        throw Fault("Execution limited to named public searches and Calculator")
      }
      let app = try await BrowserLaunch.open(url, prefer: pid)
      print("Opened", url.absoluteString, "in", app.bundleIdentifier ?? "")
    }
  }
}
