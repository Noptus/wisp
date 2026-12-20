import Foundation

struct TaskExample {
  let id: Int, category: String, input: String, expected: [String]
  static func list(_ suite: Int) throws -> [TaskExample] {
    guard (0...2).contains(suite) else { throw Fault("Choose set 0, 1, or 2") }
    let url =
      Bundle.main.url(forResource: "tasks", withExtension: "tsv")
      ?? URL(fileURLWithPath: "Benchmarks/tasks.tsv")
    let lines = try String(contentsOf: url, encoding: .utf8).split(separator: "\n")
    var cases = [TaskExample]()
    for (index, line) in lines.enumerated() {
      let fields = line.split(separator: "\t")
      guard fields.count == 3,
        let expected = try? JSONDecoder().decode([String].self, from: Data(fields[2].utf8)),
        expected.count <= 4
      else { throw Fault("Invalid test row \(index+1)") }
      cases.append(
        TaskExample(
          id: index + 1, category: String(fields[0]), input: String(fields[1]), expected: expected))
    }
    guard cases.count == 100, Set(cases.map { $0.input.lowercased() }).count == 100 else {
      throw Fault("Expected 100 unique tasks")
    }
    if suite == 2 { return cases }
    return Array(cases.dropFirst(suite * 50).prefix(50))
  }

  /// The scoring path has no reference to automation, audio capture, or the user's desktop.
  func score(_ planner: LocalPlanner, model: String, prompt: String) async throws -> TaskScore {
    let start = now()
    var actual: String
    var matched = false
    func encode(_ a: [String]) -> String {
      (try? String(decoding: JSONEncoder().encode(a), as: UTF8.self)) ?? "Invalid JSON"
    }
    do {
      // Only public synthetic test inputs go through this path, including the refusal tests.
      let proposed = try await planner.infer(input, model: model, prompt: prompt)
      try Task.checkCancellation()
      actual = encode(proposed)
      do {
        let checked = try TaskPlan(proposed, input: input)
        if !checked.steps.isEmpty {
          if prompt == "guided", !Set(checked.steps).isSubset(of: ToolPalette(input).choices) {
            throw Fault("Operation outside the menu")
          }
          _ = try ReviewedPlan(checked)
        }
        matched = checked.steps == expected
      } catch { actual = "Invalid " + actual }
    } catch {
      try Task.checkCancellation()
      actual =
        "Error · " + (error is Fault ? error.localizedDescription : "Model did not return a plan")
    }
    return TaskScore(
      id: id, input: input, expected: encode(expected), actual: actual, passed: matched,
      ms: (now() - start) * 1000, category: category)
  }

  static func run(model: String, prompt: String, suite: Int) async throws {
    let runner = LocalPlanner()
    defer { runner.cancel() }
    let tests = try list(suite)
    var rows = [TaskScore]()
    for test in tests {
      let row = try await test.score(runner, model: model, prompt: prompt)
      rows.append(row)
      print(String(decoding: try JSONEncoder().encode(row), as: UTF8.self))
      fflush(stdout)
      if rows.count == 3 && rows.allSatisfy({ $0.actual.hasPrefix("Error") }) {
        throw Fault("Model failed all first three prompts")
      }
    }
    let file = try TaskScore.save(
      rows, model: model, prompt: prompt, suite: suite,
      directory: home.appendingPathComponent("TaskTests", isDirectory: true))
    print(TaskScore.summary(rows))
    print(file.path)
  }
}
