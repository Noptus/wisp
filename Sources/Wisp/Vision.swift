import AppKit
import CryptoKit
import ScreenCaptureKit
import Vision

struct Snapshot {
  let image: CGImage
  let frame: CGRect
  let pid: pid_t

  static func capture(_ pid: pid_t) async throws -> Snapshot {
    guard CGPreflightScreenCaptureAccess(), AX.safeFocus(pid), front == pid,
      let window = AX.window(pid), let r = AX.rect(window)
    else { throw Fault("Try Show Grid, or enable Screen Recording for visual search.") }
    let content = try await SCShareableContent.excludingDesktopWindows(
      true, onScreenWindowsOnly: true)
    guard
      let w = content.windows.first(where: {
        $0.owningApplication?.processID == pid && $0.windowLayer == 0
          && $0.frame.center.distance(r.center) < 12 && abs(r.width - $0.frame.width) < 16
      })
    else { throw Fault("Couldn’t isolate the active window") }
    let filter = SCContentFilter(desktopIndependentWindow: w)
    let config = SCStreamConfiguration()
    let scale = min(CGFloat(filter.pointPixelScale), 2560 / max(w.frame.width, w.frame.height))
    config.width = max(1, Int(w.frame.width * scale))
    config.height = max(1, Int(w.frame.height * scale))
    config.showsCursor = false
    config.ignoreShadowsSingleWindow = true
    try Task.checkCancellation()
    let image = try await SCScreenshotManager.captureImage(
      contentFilter: filter, configuration: config)
    guard front == pid, AX.safeFocus(pid) else { throw Fault("Window changed") }
    return Snapshot(image: image, frame: w.frame, pid: pid)
  }
  func fingerprint(_ point: CGPoint) -> Data? {
    let scaleX = CGFloat(image.width) / frame.width
    let scaleY = CGFloat(image.height) / frame.height
    let box = CGRect(
      x: (point.x - frame.minX) * scaleX - 22, y: (point.y - frame.minY) * scaleY - 18, width: 44,
      height: 36
    ).integral
    guard let crop = image.cropping(to: box),
      let data = NSBitmapImageRep(cgImage: crop).representation(using: .png, properties: [:])
    else { return nil }
    return Data(SHA256.hash(data: data))
  }
  func ocr(accurate: Bool = false) throws -> [Target] {
    let request = VNRecognizeTextRequest()
    request.recognitionLevel = accurate ? .accurate : .fast
    request.usesLanguageCorrection = false
    request.recognitionLanguages = accurate ? ["en-US", "fr-FR"] : ["en-US"]
    request.minimumTextHeight = 0.006
    try VNImageRequestHandler(cgImage: image).perform([request])
    return (request.results ?? []).compactMap { observation in
      guard let text = observation.topCandidates(1).first, text.confidence > 0.42,
        !Parser.sensitive(text.string)
      else { return nil }
      let b = observation.boundingBox
      let rect = CGRect(
        x: frame.minX + b.minX * frame.width, y: frame.minY + (1 - b.maxY) * frame.height,
        width: b.width * frame.width, height: b.height * frame.height)
      var target = Target(pid: pid, name: text.string, role: "OCR", rect: rect)
      target.digest = fingerprint(rect.center)
      return target
    }
  }
}

/// A private pipe, no network listener. Both sides share one strictly ordered request queue.
final class LocalWorker: @unchecked Sendable {
  enum Kind { case speech, vision, planner }
  private let kind: Kind
  private let queue: DispatchQueue
  init(_ kind: Kind) {
    self.kind = kind
    queue = DispatchQueue(label: "wisp.\(kind)")
  }
  private let lock = NSLock()
  private var process: Process?
  private var reader: FileHandle?
  private var writer: FileHandle?
  private var generation = 0
  func cancel() {
    lock.lock()
    defer { lock.unlock() }
    generation += 1
    if let process, process.isRunning { process.terminate() }
    process = nil
  }
  private func start() throws {
    if process?.isRunning == true { return }
    let p = Process()
    let inPipe = Pipe()
    let outPipe = Pipe()
    let (name, env, model): (String, String, String)
    switch kind {
    case .speech: (name, env, model) = ("recognize", "speech", "qwen")
    case .vision: (name, env, model) = ("ground", "vision", "venus")
    case .planner: (name, env, model) = ("plan", "planner", "qwen-planner")
    }
    let script =
      Bundle.main.url(forResource: name, withExtension: "py")
      ?? URL(fileURLWithPath: "Resources/\(name).py")
    p.executableURL = home.appendingPathComponent(
      env + "/bin/python")
    p.arguments = [
      "-I", script.path, home.appendingPathComponent(model).path,
    ]
    p.standardInput = inPipe
    p.standardOutput = outPipe
    p.standardError = FileHandle.nullDevice
    p.environment = [
      "HOME": NSHomeDirectory(), "PATH": "/usr/bin:/bin", "HF_HUB_OFFLINE": "1",
      "HF_HUB_DISABLE_TELEMETRY": "1",
    ]
    try p.run()
    reader = outPipe.fileHandleForReading
    writer = inPipe.fileHandleForWriting
    process = p
  }
  private func perform(_ data: Data, version: Int) throws -> Data {
    lock.lock()
    do {
      guard generation == version else { throw CancellationError() }
      try start()
    } catch {
      lock.unlock()
      throw error
    }
    lock.unlock()
    guard let reader, let writer else { throw Fault("Local model unavailable") }
    try writer.write(contentsOf: data + Data([10]))
    var result = Data()
    while result.count < 2048 {
      let chunk = reader.availableData
      if chunk.isEmpty { break }
      result += chunk
      if result.last == 10 { break }
    }
    return result
  }
  func request(_ data: Data) async throws -> Data {
    let version = lock.withLock { generation }
    try Task.checkCancellation()
    let bytes: Data = try await withCheckedThrowingContinuation { continuation in
      queue.async { continuation.resume(with: Result { try self.perform(data, version: version) }) }
    }
    try Task.checkCancellation()
    return bytes
  }
  deinit { cancel() }
}

final class Grounder: @unchecked Sendable {
  private let worker = LocalWorker(.vision)
  func cancel() { worker.cancel() }
  static var installed: Bool {
    FileManager.default.isExecutableFile(
      atPath: home.appendingPathComponent("vision/bin/python").path)
      && FileManager.default.fileExists(
        atPath: home.appendingPathComponent("venus/model.safetensors").path)
  }
  func point(_ snapshot: Snapshot, query: String) async throws -> Target? {
    struct Reply: Decodable { let x: Int?, y: Int? }
    guard
      let png = NSBitmapImageRep(cgImage: snapshot.image).representation(
        using: .png, properties: [:])
    else { return nil }
    let data = try JSONEncoder().encode(["png": png.base64EncodedString(), "query": query])
    let bytes = try await worker.request(data)
    let reply = try JSONDecoder().decode(Reply.self, from: bytes)
    guard let x = reply.x, let y = reply.y, (0...1000).contains(x), (0...1000).contains(y) else {
      return nil
    }
    let r = snapshot.frame
    let box = CGRect(
      x: r.minX + r.width * CGFloat(x) / 1000 - 12, y: r.minY + r.height * CGFloat(y) / 1000 - 12,
      width: 24, height: 24)
    var item = Target(pid: snapshot.pid, name: query, role: "Vision", rect: box)
    item.digest = snapshot.fingerprint(box.center)
    return item
  }
}
