import Darwin
import Foundation

struct BrowserResult: Codable {
  let id: Int
  let category, input: String
  let expected, actual: [String]
  let status, detail: String
  let planningMS, executionMS: Double

  fileprivate var browserTask: Bool {
    status != "skipped" && category != "reject" && category != "desktop"
  }
}

/// Render only the supplied benchmark records. No page reads, screenshots or network requests.
enum BrowserReport {
  private static let statuses = [
    "pass", "mismatch", "invalid", "error", "failed", "blocked", "skipped", "refused",
  ]

  static func summary(_ rows: [BrowserResult]) -> String {
    let tasks = rows.filter(\.browserTask)
    let verified = tasks.filter { $0.status == "pass" }.count
    let score =
      tasks.isEmpty
      ? "No eligible browser tasks"
      : "\(verified)/\(tasks.count) browser states verified (\(number(100 * Double(verified) / Double(tasks.count)))%)"
    return score + " · \(rows.filter { $0.status == "refused" }.count) refused"
      + " · \(rows.filter { $0.status == "blocked" }.count) blocked"
      + " · \(rows.filter { $0.status == "skipped" }.count) skipped"
  }

  static func save(
    _ rows: [BrowserResult], model: String, prompt: String, mode: String, directory: URL
  ) throws -> URL {
    guard directory.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
    let label: String
    switch mode.lowercased() {
    case "public": label = "Public websites"
    case "fixture", "local": label = "Private local fixture"
    default: label = "Mode " + cell(mode)
    }
    let timestamp = Date().ISO8601Format()
    let text = render(rows, model: model, prompt: prompt, label: label, timestamp: timestamp)
    let date = timestamp.replacingOccurrences(of: ":", with: "")
    let name = "WhisperMouse-Browser-\(date)-\(UUID().uuidString).md"
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    // Keep staging and publication bound to one directory. Never overwrite an existing report.
    let folder = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC | O_NOFOLLOW)
    guard folder >= 0 else { throw fileError() }
    defer { close(folder) }
    let stage = ".\(name).tmp"
    let fd = openat(folder, stage, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw fileError() }
    defer { unlinkat(folder, stage, 0) }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    guard fchmod(fd, 0o600) == 0 else { throw fileError() }
    try file.write(contentsOf: Data(text.utf8))
    try file.close()
    guard renameatx_np(folder, stage, folder, name, UInt32(RENAME_EXCL)) == 0 else {
      throw fileError()
    }
    return directory.appendingPathComponent(name)
  }

  private static func fileError() -> POSIXError {
    POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
  }

  private static func number(_ value: Double) -> String {
    String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  private static func measured(_ ms: Double) -> Bool { ms.isFinite && ms > 0 }

  private static func timing(_ label: String, _ values: [Double]) -> String {
    let times = values.filter(measured).sorted()
    guard let worst = times.last else { return "| \(label) | 0 | — | — | — |" }
    func percentile(_ fraction: Double) -> String {
      number(times[Int(ceil(fraction * Double(times.count))) - 1])
    }
    return
      "| \(label) | \(times.count) | \(percentile(0.5)) | \(percentile(0.95)) | \(number(worst)) |"
  }

  /// Escape table delimiters, links, HTML and control characters in untrusted strings.
  private static func cell(_ text: String) -> String {
    let plain = text.replacingOccurrences(
      of: #"[\p{C}\p{Z}\s]+"#, with: " ", options: .regularExpression
    ).trimmingCharacters(in: .whitespaces)
    guard !plain.isEmpty else { return "—" }
    var result = ""
    for scalar in plain.unicodeScalars {
      if scalar.isASCII && scalar != " " && !CharacterSet.alphanumerics.contains(scalar) {
        result += "&#\(scalar.value);"
      } else {
        result.unicodeScalars.append(scalar)
      }
    }
    return result
  }

  private static func plan(_ steps: [String]) -> String {
    guard let data = try? JSONEncoder().encode(steps) else { return "—" }
    return cell(String(decoding: data, as: UTF8.self))
  }

  private static func render(
    _ rows: [BrowserResult], model: String, prompt: String, label: String, timestamp: String
  ) -> String {
    let tasks = rows.filter(\.browserTask)
    let combined = tasks.filter { measured($0.planningMS) && measured($0.executionMS) }
    var lines = [
      "# WhisperMouse browser test · \(label)", "",
      "Saved \(timestamp) · Model \(cell(model)) · Prompt \(cell(prompt))", "",
      "**\(summary(rows))**", "",
      "Only a pass verifies the requested browser state. The score excludes skipped tasks and the reject and desktop categories.",
      "",
      "Local searches use sample pages. Video checks end at the correct watch page without media playback. Full screen expands the web view within the window. Overlays use the page layout. This test excludes microphone input and macOS Accessibility actions.",
      "",
      "## Outcomes", "",
      "| Status | All records | Browser tasks | Reject | Desktop |",
      "|---|---:|---:|---:|---:|",
    ]
    for status in statuses {
      let group = rows.filter { $0.status == status }
      let counts = [
        group.count, group.filter(\.browserTask).count,
        group.filter { $0.category == "reject" }.count,
        group.filter { $0.category == "desktop" }.count,
      ]
      lines.append("| \(status) | " + counts.map(String.init).joined(separator: " | ") + " |")
    }
    lines += [
      "",
      "Refused means the model correctly declined a negative test. Blocked means validation rejected a proposal or the browser blocked a destination. Skipped means intentionally excluded.",
      "",
      "## Browser timing in milliseconds", "",
      "| Phase | Samples | p50 | p95 | Max |", "|---|---:|---:|---:|---:|",
      timing("Planning", tasks.map(\.planningMS)),
      timing("Execution", tasks.map(\.executionMS)),
      timing("Planning + execution", combined.map { $0.planningMS + $0.executionMS }),
      "",
      "Nearest-rank percentiles include measured failures. A dash means no positive finite time was recorded. Combined times require both phases for the same task.",
      "",
      "## Individual tasks", "",
      "| # | Category | Input | Expected plan | Actual plan | Status | Observed state or reason | Planning (ms) | Execution (ms) |",
      "|---:|---|---|---|---|---|---|---:|---:|",
    ]
    for row in rows {
      let columns = [
        String(row.id), cell(row.category), cell(row.input), plan(row.expected), plan(row.actual),
        cell(row.status), cell(row.detail),
        measured(row.planningMS) ? number(row.planningMS) : "—",
        measured(row.executionMS) ? number(row.executionMS) : "—",
      ]
      lines.append("| " + columns.joined(separator: " | ") + " |")
    }
    return lines.joined(separator: "\n") + "\n"
  }
}
