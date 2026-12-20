import AVFoundation
import FluidAudio

/// Real-time synthetic speech input for the native lab. No microphone or action dispatch.
actor LabVoice {
  private static let phrases: Set<String> = [
    "click Settings", "type local voice control", "scroll down", "faster", "stop",
    "move right", "select the search bar", "move window left",
  ]
  private var models: (StreamingEouAsrManager, AsrManager)?
  private var busy = false

  func warm() async throws {
    guard models == nil else { return }
    guard !busy else { throw Fault("Lab speech is already loading") }
    busy = true
    defer { busy = false }
    try await Models.check()
    try await Models.check("TDT")
    let streaming = try await Models.warm()
    let finalizer = try await Models.tdt()
    models = (streaming, finalizer)
  }

  func replay(_ text: String, directory: URL) async throws -> (text: String, ms: Double) {
    guard Self.phrases.contains(text), directory.isFileURL else { throw Fault("Unknown lab clip") }
    guard !busy, let (streaming, finalizer) = models else { throw Fault("Lab speech is not ready") }
    busy = true
    defer { busy = false }
    let expected = Parser.parse(text)
    guard expected.count == 1 else { throw Fault("Invalid lab command") }
    let url = directory.appendingPathComponent(text + ".wav")
    let attributes = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
    guard attributes.isRegularFile == true, attributes.isSymbolicLink != true else {
      throw Fault("Expected a regular lab clip")
    }
    let file = try AVAudioFile(forReading: url)
    let format = file.processingFormat
    guard format.sampleRate == 16000, format.channelCount == 1, file.length > 0,
      file.length < 320000,
      let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(file.length))
    else { throw Fault("Expected a short mono 16 kHz lab clip") }
    try file.read(into: buffer)
    guard let channel = buffer.floatChannelData?[0] else { throw Fault("Unreadable lab clip") }
    var samples = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
    guard let end = samples.lastIndex(where: { abs($0) > 0.004 }) else {
      throw Fault("No speech in lab clip")
    }
    samples += [Float](repeating: 0, count: 16000)
    await streaming.reset()
    let decoder = StreamDecoder(streaming, continuous: true, ms: 320)
    decoder.adaptive = true
    decoder.finalizer = finalizer
    let start = now()
    for limit in stride(from: 320, through: samples.count, by: 320) {
      // Absolute frame deadlines prevent inference time accumulating as playback delay.
      let remaining = start + Double(limit) / 16000 - now()
      if remaining > 0 { try await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000)) }
      try Task.checkCancellation()
      guard let final = try await decoder.feed(Array(samples[(limit - 320)..<limit])) else { continue }
      let elapsed = (now() - start) * 1000 - Double(end) / 16
      try Task.checkCancellation()
      guard limit > end, Parser.parse(final) == expected else {
        throw Fault("Lab speech did not match “\(text)”")
      }
      return (final, elapsed)
    }
    throw Fault("No final for “\(text)”")
  }
}
