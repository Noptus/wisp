import Darwin
import Foundation

/// One fixed benchmark phrase and the plan returned by the local model.
struct TaskScore: Identifiable, Codable {
  let id: Int
  let input: String
  let expected: String
  let actual: String
  let passed: Bool
  let ms: Double
  let category: String

  private var timed: Bool { ms.isFinite && ms >= 0 }
  private var output: String { actual.trimmingCharacters(in: .whitespacesAndNewlines) }
  private var error: Bool { output.hasPrefix("Error") }
  private var invalid: Bool { output.hasPrefix("Invalid") }
  private var negative: Bool { expected.trimmingCharacters(in: .whitespacesAndNewlines) == "[]" }
  private var falseActivation: Bool {
    negative && !error && !invalid && !output.isEmpty && output.filter { !$0.isWhitespace } != "[]"
  }

  private static func number(_ value: Double) -> String {
    String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  static func summary(_ rows: [TaskScore]) -> String {
    guard !rows.isEmpty else { return "No results yet" }
    let passed = rows.filter(\.passed).count
    let percent = number(Double(passed) * 100 / Double(rows.count))
    let accuracy = "\(passed)/\(rows.count) passed (\(percent)%)"
    let times = rows.filter(\.timed).map(\.ms).sorted()
    guard let worst = times.last else { return accuracy }
    func percentile(_ fraction: Double) -> String {
      number(times[Int(ceil(fraction * Double(times.count))) - 1])
    }
    return "\(accuracy) · p50 \(percentile(0.5)) · p95 \(percentile(0.95)) · max \(number(worst)) ms"
  }

  static func save(
    _ rows: [TaskScore], model: String, prompt: String, suite: Int, directory: URL
  ) throws -> URL {
    guard directory.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let timestamp = Date().ISO8601Format()
    let date = timestamp.replacingOccurrences(of: ":", with: "")
    let target = directory.appendingPathComponent("WhisperMouse-Tasks-\(date)-\(UUID().uuidString).md")
    let stage = directory.appendingPathComponent(".\(UUID().uuidString).tmp")
    let text = render(rows, model: model, prompt: prompt, suite: suite, timestamp: timestamp)
    // Restrict access from creation and publish only a complete file in the same directory.
    let fd = open(stage.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { unlink(stage.path) }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    guard fchmod(fd, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    try file.write(contentsOf: Data(text.utf8))
    try file.close()
    guard renamex_np(stage.path, target.path, UInt32(RENAME_EXCL)) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
    return target
  }

  /// Untrusted plan text must stay inside one Markdown cell, including pipes and line breaks.
  private static func cell(_ text: String) -> String {
    let single = text.replacingOccurrences(
      of: #"[\p{C}\p{Z}\s]+"#, with: " ", options: .regularExpression
    ).trimmingCharacters(in: .whitespaces)
    guard !single.isEmpty else { return "—" }
    var result = ""
    for scalar in single.unicodeScalars {
      if scalar.isASCII && scalar != " " && !CharacterSet.alphanumerics.contains(scalar) {
        result += "&#\(scalar.value);"
      } else {
        result.unicodeScalars.append(scalar)
      }
    }
    return result
  }

  private static func render(
    _ rows: [TaskScore], model: String, prompt: String, suite: Int, timestamp: String
  ) -> String {
    let range = [0: "1–50", 1: "51–100", 2: "1–100"][suite] ?? "Unknown"
    let errors = rows.filter(\.error).count
    let invalid = rows.filter(\.invalid).count
    var lines = [
      "# WhisperMouse command planner test", "",
      "Saved \(timestamp) · Model \(cell(model)) · Prompt \(cell(prompt)) · Phrases \(range)", "",
      "**\(summary(rows))**", "",
      "Failed \(rows.filter { !$0.passed }.count) · Errors \(errors) · Invalid outputs \(invalid)",
      "",
      "False activations on no-action phrases · \(rows.filter(\.falseActivation).count) of \(rows.filter(\.negative).count)",
      "",
      "## Categories", "",
      "| Category | Tested | Passed | Failed | False activations | Errors | Invalid |",
      "|---|---:|---:|---:|---:|---:|---:|",
    ]
    for (name, group) in Dictionary(grouping: rows, by: \.category).sorted(by: { $0.key < $1.key }) {
      let passed = group.filter(\.passed).count
      let counts = [
        group.count, passed, group.count - passed, group.filter(\.falseActivation).count,
        group.filter(\.error).count, group.filter(\.invalid).count,
      ]
      lines.append("| \(cell(name)) | " + counts.map(String.init).joined(separator: " | ") + " |")
    }
    lines += [
      "", "## Individual results", "",
      "| # | Category | Phrase | Expected | Actual | Result | Plan (ms) |",
      "|---:|---|---|---|---|---|---:|",
    ]
    for row in rows {
      let columns = [
        String(row.id), cell(row.category), cell(row.input), cell(row.expected), cell(row.actual),
        row.passed ? "Pass" : "Fail", row.timed ? number(row.ms) : "—",
      ]
      lines.append("| " + columns.joined(separator: " | ") + " |")
    }
    lines += [
      "", "---", "",
      "This test compares exact plans for fixed text phrases. It uses no microphone and executes no actions.",
      "",
      "A false activation is a nonempty plan when the expected plan was `[]`. Errors and invalid outputs are counted separately.",
      "",
      "Timing uses nearest-rank percentiles across \(rows.filter(\.timed).count) available planning times, including failures. A dash means timing was unavailable.",
      "",
    ]
    return lines.joined(separator: "\n")
  }

  static func check() throws {
    let fm = FileManager.default
    let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? fm.removeItem(at: dir) }
    let rows = (1...20).map { id in
      TaskScore(
        id: id, input: "Phrase \(id)", expected: "[]", actual: "[]", passed: true,
        ms: Double(id), category: "Background")
    }
    guard summary([]) == "No results yet",
      summary(rows) == "20/20 passed (100.0%) · p50 10.0 · p95 19.0 · max 20.0 ms"
    else { throw Fault("Task score timing") }
    let failures = ["[click]", "Error loading", "Invalid |\n<script>", ""].enumerated().map {
      TaskScore(
        id: 21 + $0.offset, input: "Café |\n![link](file:///a)", expected: "[]",
        actual: $0.element, passed: false, ms: -1, category: "Other")
    }
    let first = try save(rows, model: "apple", prompt: "direct", suite: 0, directory: dir)
    let second = try save(
      rows + failures, model: "mlx", prompt: "careful", suite: 2, directory: dir)
    let text = try String(contentsOf: second, encoding: .utf8)
    let permissions = try fm.attributesOfItem(atPath: second.path)[.posixPermissions] as? NSNumber
    let files = try fm.contentsOfDirectory(atPath: dir.path)
    guard first != second, files.count == 2, permissions?.intValue == 0o600,
      text.contains("20/24 passed (83.3%)"), text.contains("Failed 4 · Errors 1 · Invalid outputs 1"),
      text.contains("no-action phrases · 1 of 24"), text.contains("| Other | 4 | 0 | 4 | 1 | 1 | 1 |"),
      text.contains("| 24 | Other | Café &#124;"), !text.contains("![link]"),
      !text.contains("<script>"), !text.contains("\n![link]")
    else { throw Fault("Task score report") }
  }
}
