import AVFoundation
import Accelerate
import CoreML
import CryptoKit
import FluidAudio

let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(
  "Library/Application Support/WhisperMouse")
func now() -> Double { ProcessInfo.processInfo.systemUptime }
struct Fault: LocalizedError {
  var message: String
  init(_ message: String) { self.message = message }
  var errorDescription: String? { message }
}

enum Models {
  struct File: Decodable {
    let path: String, url: URL, hash: String, size: Int
    var item: URL { home.appendingPathComponent(path) }
    func verified(_ at: URL) -> Bool {
      guard let data = try? Data(contentsOf: at, options: .mappedIfSafe), data.count == size else {
        return false
      }
      return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() == hash
    }
  }
  static func check(
    _ name: String = "Model", download: Bool = false, report: (Double) -> Void = { _ in }
  ) async throws {
    let url =
      Bundle.main.url(forResource: name, withExtension: "json")
      ?? URL(fileURLWithPath: "Resources/\(name).json")
    let files = try JSONDecoder().decode([File].self, from: Data(contentsOf: url))
    let session = URLSession(configuration: .ephemeral)
    defer { session.finishTasksAndInvalidate() }
    for (i, file) in files.enumerated() {
      report(Double(i) / Double(files.count))
      if file.verified(file.item) { continue }
      guard download else {
        throw Fault("Speech files missing or damaged. Choose Download in Settings.")
      }
      let (tmp, response) = try await session.download(from: file.url)
      guard (response as? HTTPURLResponse)?.statusCode == 200, file.verified(tmp) else {
        throw Fault("Download failed verification. Please retry.")
      }
      try FileManager.default.createDirectory(
        at: file.item.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(contentsOf: tmp, options: .mappedIfSafe).write(to: file.item, options: .atomic)
    }
    report(1)
  }
  static func tdt(english: Bool = false, ultra: Bool = false) async throws -> AsrManager {
    let models = try AsrModels.loadLocal(
      from: home.appendingPathComponent(english ? "v2" : (ultra ? "ultra" : "tdt")),
      version: english ? .v2 : (ultra ? .ultra : .v3))
    let manager = AsrManager(models: models)
    var state = try TdtDecoderState()
    _ = try await manager.transcribe([Float](repeating: 0, count: 16000), decoderState: &state)
    return manager
  }
  static func warm() async throws -> StreamingEouAsrManager {
    let config = MLModelConfiguration()
    config.computeUnits = .cpuAndNeuralEngine
    let asr = StreamingEouAsrManager(configuration: config, chunkSize: .ms160, eouDebounceMs: 0)
    try await asr.loadModels(from: home.appendingPathComponent("160ms"))
    await asr.injectSilence(0.32)
    try await asr.processBufferedAudio()
    await asr.reset()
    return asr
  }
}

final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
  private let queue = DispatchQueue(label: "wisp.mic", qos: .userInteractive)
  private let session = AVCaptureSession()
  private let output = AVCaptureAudioDataOutput()
  struct Frame {
    let samples: [Float]
    let arrival: Double
    let lag: Double

    // The sample timestamp describes the beginning of a microphone packet. Lag
    // was measured from its end. Include any unconsumed samples from the prior packet.
    func captureStart(bufferedSamples: Int) -> Double? {
      guard lag.isFinite, arrival.isFinite, bufferedSamples > 0 else { return nil }
      return arrival - max(0, lag) / 1000 - Double(bufferedSamples) / 16_000
    }
  }
  private let pipe: AsyncThrowingStream<Frame, Error>.Continuation
  let frames: AsyncThrowingStream<Frame, Error>
  override init() {
    (frames, pipe) = AsyncThrowingStream.makeStream(bufferingPolicy: .bufferingOldest(100))
    super.init()
  }
  static var inputs: [AVCaptureDevice] {
    AVCaptureDevice.DiscoverySession(
      deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified
    ).devices
  }
  func start(_ uid: String) {
    queue.async { [self] in
      do {
        guard
          let device = uid.isEmpty
            ? AVCaptureDevice.default(for: .audio)
            : Self.inputs.first(where: { $0.uniqueID == uid })
        else {
          throw Fault("Microphone unavailable. Check your input in Settings.")
        }
        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else { throw Fault("Cannot open microphone") }
        session.addInput(input)
        output.audioSettings = [
          AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 16000,
          AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
          AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false,
        ]
        guard session.canAddOutput(output) else { throw Fault("Audio format unavailable") }
        session.addOutput(output)
        output.setSampleBufferDelegate(self, queue: queue)
        session.startRunning()
        if !session.isRunning { throw Fault("Microphone did not start") }
      } catch { pipe.finish(throwing: error) }
    }
  }
  func stop(tail: Double = 0) {
    queue.asyncAfter(deadline: .now() + tail) { [self] in
      output.setSampleBufferDelegate(nil, queue: nil)
      pipe.finish()
      session.stopRunning()
    }
  }
  func captureOutput(
    _ output: AVCaptureOutput, didOutput sample: CMSampleBuffer,
    from connection: AVCaptureConnection
  ) {
    guard let buffer = sample.dataBuffer,
      let desc = sample.formatDescription?.audioStreamBasicDescription,
      desc.mSampleRate == 16000, desc.mBytesPerFrame == 4
    else {
      pipe.finish(throwing: Fault("Unsupported microphone format"))
      return
    }
    guard sample.numSamples > 0 else { return }
    let lag =
      CMClockGetTime(CMClockGetHostTimeClock()).seconds - sample.presentationTimeStamp.seconds
      - Double(sample.numSamples) / 16000
    var pcm = [Float](repeating: 0, count: sample.numSamples)
    let result = pcm.withUnsafeMutableBytes { raw in
      CMBlockBufferCopyDataBytes(
        buffer, atOffset: 0, dataLength: raw.count, destination: raw.baseAddress!)
    }
    if result != noErr {
      pipe.finish(throwing: Fault("Mic disconnected"))
    } else if case .dropped = pipe.yield(Frame(samples: pcm, arrival: now(), lag: lag * 1000)) {
      pipe.finish(throwing: Fault("Mic fell behind. Restart listening."))
    }
  }
}

/// One serial consumer per listening session. A cancelled consumer is joined before reusing the model.
final class StreamDecoder {
  let model: StreamingEouAsrManager
  let pause: Int
  let continuous: Bool
  var adaptive = true
  var voiceThreshold: Float = 0.0015
  var lastFlush = 0.0
  var lastPause = 0.0
  var lastVoicedMS = 0.0
  var lastPartial = 0.0
  var firstVoice = 0.0

  var lastVoice = 0.0
  var speechEnergy: Float = 0
  var energyWindow = [Float]()
  var draft: String?
  var decodeMs = 0.0
  var endpoint: Int {
    guard adaptive else { return pause }
    let candidate = Parser.clean(draft ?? text)
    let plan = Parser.parse(candidate)
    // A numbered opening can be followed by "in a new tab". Don't commit a plain
    // click on the first short pause and lose the user's requested destination.
    if candidate.hasPrefix("open "), plan.count == 1, let first = plan.first {
      switch first {
      case .number(_, .single), .relative(_, .single), .target(_, .single):
        return max(pause, 540 * 16)
      default: break
      }
    }
    if candidate == "scroll down" { return max(pause, 360 * 16) }
    if Goal.isCandidate(candidate)
      || (candidate.hasPrefix("open ") && candidate.contains(" on the "))
    {
      return max(pause, 540 * 16)
    }
    // Protect unfinished phrases such as “click ... twelve” and “pause ... listening”.
    if [
      "show", "go", "open", "move", "select", "scroll", "double", "right", "search", "search for",
      "go to", "click", "click the", "pause", "type", "when i say",
    ].contains(candidate)
      || candidate.hasSuffix(" the") || candidate.hasSuffix(" and") || candidate.hasPrefix("type ")
      || candidate.hasPrefix("search for ") || plan.isEmpty
    {
      return max(pause, 480 * 16)
    }
    if plan == [.stop] || plan == [.pause] { return min(pause, 200 * 16) }
    if length - quiet < 16_000 { return max(220 * 16, pause - 60 * 16) }
    return pause
  }
  private func transcribe(_ finalizer: AsrManager) async throws -> String {
    try await drain()
    try Task.checkCancellation()
    var state = try TdtDecoderState()
    let peak = utterance.reduce(Float(0)) { max($0, abs($1)) }
    let gain = min(10, 0.82 / max(0.0001, peak))
    let pcm = gain > 1.15 ? vDSP.multiply(gain, utterance) : utterance
    let t = now()
    let result = try await finalizer.transcribe(
      pcm + [Float](repeating: 0, count: 3200), decoderState: &state)
    decodeMs = (now() - t) * 1000
    return result.text
  }
  var voice = 0, quiet = 0, length = 0
  var floor: Float = 0.0007
  var pending = [Float](repeating: 0, count: 3200)
  var utterance = [Float]()
  var repairSamples = [Float]()
  var allowRepair = false
  var finalizer: AsrManager?
  var text = ""
  var level: Float = 0
  init(_ model: StreamingEouAsrManager, continuous: Bool, ms: Int) {
    self.model = model
    self.continuous = continuous
    pause = ms * 16
  }
  func feed(_ pcm: [Float]) async throws -> String? {
    guard !pcm.isEmpty else { return nil }
    level = vDSP.rootMeanSquare(pcm)
    // Estimate steady room noise from the lower tail, not from peaks or a single buffer.
    energyWindow.append(level)
    if energyWindow.count > 120 { energyWindow.removeFirst() }
    if energyWindow.count >= 25 {
      floor = min(0.005, energyWindow.sorted()[energyWindow.count / 12])
    }
    let loud = level > max(voiceThreshold, min(0.035, floor * 2.4))
    if loud {
      if voice == 0 {
        repairSamples.removeAll()
        firstVoice = now()
        lastPartial = 0
      }
      draft = nil
      lastVoice = now()
      speechEnergy = max(speechEnergy, level)
      voice += pcm.count
      quiet = 0
    } else {
      quiet += pcm.count

    }
    pending += pcm
    if voice == 0 {
      if pending.count > 3200 { pending.removeFirst(pending.count - 3200) }
      return nil
    }
    length += pcm.count
    if pending.count >= 640 {
      try await drain()
    }
    if length > 16_000 * 18 { throw Fault("Command too long. Start listening again.") }
    if continuous && quiet >= 180 * 16 {
      // Speculate in silence. Any renewed voice invalidates the draft before dispatch.
      if adaptive, voice >= 640, draft == nil, let finalizer {
        draft = try await transcribe(finalizer)
      }
      if quiet >= endpoint { return try await finalize() }
    }
    return nil
  }
  private func drain() async throws {
    let n = AVAudioFrameCount(pending.count)
    guard n > 0 else { return }
    let format = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: n)!
    buffer.frameLength = n
    buffer.floatChannelData![0].update(from: pending, count: Int(n))
    if finalizer != nil { utterance += pending }
    pending.removeAll(keepingCapacity: true)
    try await model.appendAudio(buffer)
    try await model.processBufferedAudio()
    let newText = await model.getPartialTranscript()
    if text != newText { lastPartial = now() }
    text = newText
    if await model.eouDetected { try await model.rearm(keepTranscript: true) }
  }
  func finalize() async throws -> String {
    let start = now()
    lastPause = Double(quiet) / 16
    lastVoicedMS = Double(voice) / 16
    if voice >= 640 && speechEnergy > voiceThreshold {
      try await drain()
      // Flush right context when the user releases the shortcut mid-syllable.
      if let finalizer {
        if let draft { text = draft } else { text = try await transcribe(finalizer) }
      } else {
        await model.injectSilence(0.48)
        try await model.processBufferedAudio()
        text = try await model.finish()
      }
    } else {
      text = ""
    }
    repairSamples = allowRepair && voice >= 1280 && utterance.count < 160_000 ? utterance : []
    let result = text.trimmingCharacters(in: .whitespacesAndNewlines)
    await model.reset()
    lastFlush = finalizer == nil ? (now() - start) * 1000 : decodeMs
    resetUtterance()
    return result
  }
  func resetUtterance() {
    pending = [Float](repeating: 0, count: 3200)
    utterance.removeAll()
    voice = 0
    quiet = 0
    length = 0
    text = ""
    speechEnergy = 0
    draft = nil
    decodeMs = 0
  }
}

/// An utterance belongs to the foreground app that received its first audible frame.
/// An away-and-back transition is a change too. Interrupts are always available.
struct SpeechSource {
  private var pid: pid_t = -1
  private var interrupted = false
  private var approvalID: UUID?
  mutating func begin(_ current: pid_t, capturedAt: Double? = nil, approval: Approval? = nil) {
    pid = current
    interrupted = false
    approvalID = nil
    if let capturedAt, let approval, approval.valid(current, at: capturedAt) {
      approvalID = approval.id
    }
  }
  mutating func changed() {
    interrupted = true
    approvalID = nil
  }
  /// Only a final utterance consumes this binding. Partials can still interrupt.
  mutating func takeApprovalID() -> UUID? {
    defer { approvalID = nil }
    return approvalID
  }
  func accepts(_ current: pid_t, text: String) -> Bool {
    (!interrupted && pid == current) || Parser.interrupt(Parser.clean(text)) != nil
  }
}
