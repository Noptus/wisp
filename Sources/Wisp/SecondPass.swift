import AVFoundation

/// The primary decoder owns segmentation. This worker gets at most one utterance and a vocabulary mode.
final class SecondPass: @unchecked Sendable {
  private let worker = LocalWorker(.speech)
  static var installed: Bool {
    FileManager.default.isExecutableFile(
      atPath: home.appendingPathComponent("speech/bin/python").path)
      && FileManager.default.fileExists(
        atPath: home.appendingPathComponent("qwen/model.safetensors").path)
  }
  func cancel() { worker.cancel() }
  func read(_ pcm: [Float], numbers: Bool) async throws -> String {
    struct Request: Encodable {
      let pcm: Data
      let numbers: Bool
    }
    struct Reply: Decodable { let text: String }
    let request = Request(pcm: pcm.withUnsafeBytes { Data($0) }, numbers: numbers)
    let data = try await worker.request(JSONEncoder().encode(request))
    return try JSONDecoder().decode(Reply.self, from: data).text
  }
  static func needsRepair(_ raw: String, corrected: String, aliases: [String: String], pcm: [Float])
    -> Bool
  {
    let words = Parser.clean(raw).split(separator: " ")
    if words.count > 4
      || (words.count > 1 && ["cancel", "stop", "never", "freeze"].contains(words[0]))
    {
      return false
    }
    return !pcm.isEmpty && Parser.parse(corrected, aliases: aliases).isEmpty
      && !Parser.sensitive(raw)
  }
  static func safeRepair(_ s: String, grid: Bool, moving: Bool) -> Bool {
    let actions = Parser.parse(s)
    guard actions.count == 1, let step = actions.first else { return false }
    switch step {
    case .stop, .pause, .show, .precision: return true
    case .number(let n, .single): return grid && (1...9).contains(n)
    case .speed: return moving
    case .key(.play): return true
    default: return false
    }
  }
  static func benchmark(_ paths: [String]) async throws {
    let model = SecondPass()
    defer { model.cancel() }
    let start = now()
    try await Models.check("Qwen")
    _ = try await model.read([], numbers: false)
    print("GPU load and warm ms", (now() - start) * 1000)
    var times = [Double]()
    for path in paths {
      let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
      guard file.processingFormat.sampleRate == 16000, file.length < 320000 else {
        throw Fault("Expected a short 16kHz clip")
      }
      let audio = AVAudioPCMBuffer(
        pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
      try file.read(into: audio)
      let pcm =
        [Float](repeating: 0, count: 3200)
        + Array(
          UnsafeBufferPointer(start: audio.floatChannelData![0], count: Int(audio.frameLength)))
      let t = now()
      let text = try await model.read(pcm, numbers: false)
      times.append((now() - t) * 1000)
      print("clip\t\(URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent)\t\(text)")
    }
    report("Qwen3-ASR warm with IPC", times)
  }
}

extension App {
  func prepareRepair() {
    guard prefs.bool(forKey: "gpuSpeech"), prefs.bool(forKey: "tdt"), SecondPass.installed, ready
    else {
      stopRepair()
      return
    }
    guard !gpuReady, gpuLoad == nil else { return }
    gpuState = "Warming Qwen3-ASR on the GPU…"
    gpuLoad = Task {
      do {
        try await Models.check("Qwen")
        try Task.checkCancellation()
        _ = try await second.read([], numbers: false)
        try Task.checkCancellation()
        gpuReady = true
        gpuState = "Qwen3-ASR ready"
        expireGPU()
      } catch {
        guard !Task.isCancelled else { return }
        gpuState = "GPU speech unavailable · using Parakeet"
        second.cancel()
      }
      gpuLoad = nil
    }
  }
  func expireGPU() {
    gpuTimer?.cancel()
    gpuTimer = Task {
      try? await Task.sleep(nanoseconds: 150_000_000_000)
      if !Task.isCancelled {
        if live { expireGPU() } else { stopRepair() }
      }
    }
  }
  func stopRepair() {
    gpuLoad?.cancel()
    gpuLoad = nil
    gpuCorrection?.cancel()
    gpuCorrection = nil
    gpuTimer?.cancel()
    gpuTimer = nil
    second.cancel()
    gpuReady = false
    gpuState = SecondPass.installed ? "GPU speech idle" : "Install with scripts/speech.sh"
  }
  func resolveSpeech(_ text: String, pcm: [Float]) {
    gpuCorrection?.cancel()
    gpuCorrection = nil
    guard practice || source.accepts(front, text: text) else {
      show("App changed", "Repeat the command")
      return
    }
    let numbered =
      !engine.grid.isEmpty || !engine.choices.isEmpty || expectingNumber
    let clean = Parser.corrected(
      text, numbered: numbered, moving: engine.motor.active, french: prefs.bool(forKey: "french"))
    guard gpuReady, engine.pending == nil,
      SecondPass.needsRepair(text, corrected: clean, aliases: aliases, pcm: pcm)
    else {
      if !text.isEmpty { route(text) } else if !live { show("Ready", "No speech detected") }
      return
    }
    expireGPU()
    let version = session
    let expected = front
    let began = now()
    let actionID = engine.serial
    let pointerAtStart = pointer
    let isPractice = practice
    show("Checking speech", prefs.bool(forKey: "transcript") ? text : "")
    gpuCorrection = Task {
      defer { if !Task.isCancelled { gpuCorrection = nil } }
      do {
        let revised = try await second.read(pcm, numbers: numbered)
        try Task.checkCancellation()
        guard session == version, expected == front, engine.serial == actionID,
          isPractice == practice,
          now() - began < 1.6
        else { return }
        let candidate = Parser.corrected(
          revised, numbered: numbered, moving: engine.motor.active,
          french: prefs.bool(forKey: "french"))
        let safe = SecondPass.safeRepair(
          candidate, grid: !engine.grid.isEmpty, moving: engine.motor.active)
        if safe && (engine.motor.active || pointerAtStart.distance(pointer) < 3) {
          // A second pass cannot learn an alias, confirm a request, type or activate a control.
          if aliases[Parser.clean(candidate)] != nil {
            route(text)
            return
          }
          route(candidate)
        } else {
          route(text)
          if practice, !Parser.parse(candidate).isEmpty, prefs.bool(forKey: "transcript") {
            coaching =
              "GPU heard “" + String(candidate.prefix(30)) + "”. Save a correction if that’s right."
          }
        }
      } catch {
        if !Task.isCancelled && version == session {
          gpuReady = false
          gpuState = "GPU speech unavailable"
          route(text)
        }
      }
    }
  }
}
