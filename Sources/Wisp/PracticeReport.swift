import Darwin
import Foundation

/// Explicit text export only. The caller chooses when and where to save.
enum PracticeReport {
  private static let prefix = "WhisperMouse-Practice-\(UUID().uuidString.prefix(8))-"

  static func save(_ run: PracticeRun, input: String, directory: URL) throws -> URL {
    guard directory.isFileURL else { throw CocoaError(.fileWriteUnsupportedScheme) }
    try FileManager.default.createDirectory(
      at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    let date = Date().ISO8601Format().replacingOccurrences(of: ":", with: "")
    let report = directory.appendingPathComponent("\(prefix)\(date)-\(UUID().uuidString).md")
    try write(run, input: input, to: report, replacing: false)
    return report
  }

  /// Refuse to recreate a file the user removed or to follow a replacement symlink.
  static func update(_ run: PracticeRun, input: String, at url: URL) throws {
    var info = stat()
    guard url.isFileURL, url.lastPathComponent.hasPrefix(prefix), url.pathExtension == "md",
      lstat(url.path, &info) == 0, info.st_uid == geteuid(), info.st_nlink == 1,
      info.st_mode & S_IFMT == S_IFREG, info.st_mode & 0o777 == 0o600
    else { throw CocoaError(.fileWriteNoPermission) }
    try write(run, input: input, to: url, replacing: true)
  }

  private static func write(_ run: PracticeRun, input: String, to report: URL, replacing: Bool)
    throws
  {
    let staged = report.deletingLastPathComponent().appendingPathComponent(
      ".\(UUID().uuidString).tmp")
    let text = render(run, input: input, timestamp: Date().ISO8601Format())
    // Restrict access from creation, even before the complete report becomes visible.
    let fd = open(staged.path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC | O_NOFOLLOW, 0o600)
    guard fd >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    defer { unlink(staged.path) }
    let file = FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    guard fchmod(fd, 0o600) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    try file.write(contentsOf: Data(text.utf8))
    try file.close()
    // A swap requires an existing destination and leaves its old content at the temporary path.
    let mode = UInt32(replacing ? RENAME_SWAP : RENAME_EXCL)
    guard renamex_np(staged.path, report.path, mode) == 0 else {
      throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
    }
  }

  private static func render(_ run: PracticeRun, input: String, timestamp: String) -> String {
    let rows = run.rows
    let skipped = rows.filter(\.skipped).count
    let missed = rows.count - skipped - run.matched
    let times = rows.compactMap(timing).sorted()
    let latency: String
    if times.isEmpty {
      latency = "No speech-end timing available."
    } else {
      func percentile(_ fraction: Double) -> String {
        milliseconds(times[Int(ceil(Double(times.count) * fraction)) - 1])
      }
      latency = """
        Estimated speech end to plan (\(times.count) samples) · p50 \(percentile(0.5)) ms · \
        p95 \(percentile(0.95)) ms · max \(percentile(1)) ms
        """
    }
    var lines = [
      "# WhisperMouse practice",
      "",
      "Saved \(timestamp) · Latest input \(cell(input, limit: 48))",
      "",
      "**\(run.complete ? "Complete" : "In progress")** · \(rows.count) of \(PracticeRun.prompts.count) prompts recorded",
      "",
      "\(run.matched) matched · \(missed) missed · \(skipped) manually skipped · \(run.falseStartSummary)",
      "",
      latency,
      "",
      "| # | Expected | Heard | Before GPU recheck | Result | Source | To plan (ms) |",
      "|---:|---|---|---|---|---|---:|",
    ]
    for row in rows {
      let result = row.skipped ? "Skipped" : row.matched ? "Matched" : "Miss"
      // Either transcript can disclose parts of the same sensitive utterance.
      let redact =
        row.heard == "[redacted]" || sensitive(row.heard) || row.original.map(sensitive) == true
      let heard = row.skipped ? "—" : redact ? "Redacted" : cell(row.heard)
      let original = row.original.map { redact ? "Redacted" : cell($0) } ?? "—"
      let time = timing(row).map(milliseconds) ?? "—"
      let columns = [
        String(row.id), cell(row.expected), heard, original, result, cell(row.source, limit: 48),
        time,
      ]
      lines.append("| " + columns.joined(separator: " | ") + " |")
    }
    lines.append(contentsOf: [
      "",
      "Scoring compares planned actions, so “2” and “two” can both match. Saved corrections can affect results. Practice does not test desktop execution. Speech that never registered only counts if skipped manually.",
      "",
      "False starts count answers marked as noise. They are excluded from scores and timing. Their transcripts are omitted.",
      "",
      "Timing uses available speech-end estimates and nearest-rank percentiles. It excludes action dispatch and visible response. A dash means no value was available.",
      "",
      "This report contains text only. Sensitive phrases can escape automatic redaction. Review it before sharing.",
      "",
    ])
    return lines.joined(separator: "\n")
  }

  private static func timing(_ row: PracticeTrial) -> Double? {
    guard !row.skipped, let ms = row.elapsedMS, ms.isFinite, ms >= 0 else { return nil }
    return ms
  }

  private static func milliseconds(_ value: Double) -> String {
    String(format: "%.1f", locale: Locale(identifier: "en_US_POSIX"), value)
  }

  private static func sensitive(_ text: String) -> Bool {
    Parser.sensitive(text) || text.range(of: #"\d{4,}"#, options: .regularExpression) != nil
  }

  /// Keep one table cell per value. Encode Markdown operators, HTML and link punctuation.
  private static func cell(_ text: String, limit: Int = 500) -> String {
    let plain = text.replacingOccurrences(
      of: #"[\p{C}\p{Z}\s]+"#, with: " ", options: .regularExpression
    )
    .trimmingCharacters(in: .whitespaces)
    guard !plain.isEmpty else { return "—" }
    guard !sensitive(plain) else { return "Redacted" }
    var output = ""
    for scalar in plain.unicodeScalars.prefix(limit) {
      if scalar.isASCII && scalar != " " && !CharacterSet.alphanumerics.contains(scalar) {
        output += "&#\(scalar.value);"
      } else {
        output.unicodeScalars.append(scalar)
      }
    }
    if plain.unicodeScalars.count > limit { output += "…" }
    return output
  }
}

extension Tests {
  static func checkPracticeReport() throws {
    let files = FileManager.default
    let folder = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? files.removeItem(at: folder) }
    let directory = folder.appendingPathComponent("reports")
    var run = PracticeRun()
    let empty = try PracticeReport.save(run, input: "", directory: directory)
    let emptyText = try String(contentsOf: empty, encoding: .utf8)
    try verify(emptyText.contains("No speech-end timing available"), "empty practice report")

    let first = PracticeRun.prompts[0]
    run.record(heard: first, plan: Parser.parse(first), elapsedMS: 100, source: "TDT")
    let path = try PracticeReport.save(run, input: "test", directory: directory)
    run.record(
      heard: "noise after repair", plan: [], elapsedMS: 987, source: "GPU", original: "noise before")
    try PracticeReport.update(run, input: "test", at: path)
    let before = try String(contentsOf: path, encoding: .utf8)
    try verify(
      before.contains("noise after repair") && before.contains("noise before"),
      "practice recorded noise before rejection")
    run.rejectNoise()
    try PracticeReport.update(run, input: "test", at: path)
    let after = try String(contentsOf: path, encoding: .utf8)
    try verify(
      !after.contains("noise after repair") && !after.contains("noise before")
        && !after.contains("987.0 ms") && after.contains("1 matched · 0 missed · 0 manually skipped · 1 false start"),
      "practice rewrites the report without rejected transcripts or timing")
    run.record(
      heard: "Café |\n![link](file:///a)", plan: [], elapsedMS: 350, source: "<script>",
      original: "café before")
    run.record(
      heard: "private version", plan: [], elapsedMS: 200, source: "GPU",
      original: "my password is secret")
    run.record(
      heard: "verification code 563912", plan: [], elapsedMS: nil, source: "GPU",
      original: "private original")
    run.skip()
    let input = "USB |\r\n# Header " + String(repeating: "x", count: 48) + "trailing"
    try PracticeReport.update(run, input: input, at: path)
    let text = try String(contentsOf: path, encoding: .utf8)
    let mode = try files.attributesOfItem(atPath: path.path)[.posixPermissions] as? NSNumber
    try verify(mode?.intValue == 0o600, "private report permissions")
    let contents = try files.contentsOfDirectory(atPath: directory.path)
    try verify(path != empty && contents.count == 2, "unique reports without temporary files")
    try verify(text.contains("1 matched · 3 missed · 1 manually skipped"), "practice counts")
    try verify(text.contains("p50 200.0 ms · p95 350.0 ms · max 350.0 ms"), "practice latency")
    try verify(text.contains("Café &#124;") && text.contains("café before"), "preserve correction")
    try verify(text.contains("Redacted"), "practice redaction")
    for unsafe in [
      "<script>", "![link]", "\n# Header", "trailing", "private version", "private original",
      "secret", "563912",
    ] {
      try verify(!text.contains(unsafe), "practice report protects untrusted text")
    }
    var complete = PracticeRun()
    for prompt in PracticeRun.prompts {
      complete.record(heard: prompt, plan: Parser.parse(prompt), elapsedMS: nil, source: "TDT")
    }
    try PracticeReport.update(complete, input: "test", at: path)
    let final = try String(contentsOf: path, encoding: .utf8)
    try verify(final.contains("50 matched") && final.contains("| 50 | Click |"), "full report")
    try files.removeItem(at: path)
    try files.createSymbolicLink(at: path, withDestinationURL: empty)
    var rejected = false
    do { try PracticeReport.update(run, input: "", at: path) } catch { rejected = true }
    let unchanged = try String(contentsOf: empty, encoding: .utf8)
    try verify(rejected && unchanged == emptyText, "refuse symlinks on report updates")
  }
}
