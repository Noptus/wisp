import AVFoundation

func report(_ name: String, _ ms: [Double]) {
  let v = ms.sorted()
  guard !v.isEmpty else { return }
  print(
    String(
      format: "%@ n=%d  p50 %.3f  p95 %.3f  max %.3f ms", name, v.count,
      v[Int(ceil(0.5 * Double(v.count))) - 1], v[Int(ceil(0.95 * Double(v.count))) - 1], v.last!))
}

func replay(_ paths: [String]) async throws {
  let start = now()
  try await Models.check()
  let verified = now()
  let model = try await Models.warm()
  print("Verify ms", (verified - start) * 1000, "load & warm ms", (now() - verified) * 1000)
  var times = [Double]()
  var flush = [Double]()
  var endpoints = [Double]()
  var decoding = [Double]()
  let env = ProcessInfo.processInfo.environment
  let english = env["TDT"] == "2"
  let ultra = env["TDT"] == "ultra"
  let compare = ultra || english || env["TDT"] == "1"
  let joint = env["COMBINED"] == "1"
  let ptt = env["PTT"] == "1"
  let second = SecondPass()
  defer { second.cancel() }
  var repairTimes = [Double]()
  var repaired = 0
  var partialStops = 0
  var partialTimes = [Double]()
  if joint {
    guard compare, SecondPass.installed else {
      throw Fault("Combined replay needs TDT and GPU speech")
    }
    try await Models.check("Qwen")
    _ = try await second.read([], numbers: false)
  }
  var estimate = [Double]()
  var common = [Double]()
  var inference = [Double]()
  if compare { try await Models.check(english ? "English" : (ultra ? "Ultra" : "TDT")) }
  let t = now()
  let tdt = compare ? try await Models.tdt(english: english, ultra: ultra) : nil
  if compare { print("TDT load and warm ms", (now() - t) * 1000) }
  for path in paths {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: path))
    guard file.processingFormat.sampleRate == 16000, file.length < 320000 else {
      throw Fault("Expected a short 16kHz clip")
    }
    let audio = AVAudioPCMBuffer(
      pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: audio)
    var samples = Array(
      UnsafeBufferPointer(start: audio.floatChannelData![0], count: Int(audio.frameLength)))
    let end = samples.lastIndex(where: { abs($0) > 0.004 }) ?? samples.count
    samples += Array(repeating: 0, count: 16000)
    if ptt { samples = Array(samples.prefix(((end + 1680 + 319) / 320) * 320)) }
    let decoder = StreamDecoder(model, continuous: !ptt, ms: Int(env["SILENCE"] ?? "") ?? 320)
    decoder.allowRepair = joint
    decoder.finalizer = tdt
    decoder.adaptive = env["FIXED"] != "1"
    var result = [String]()
    var total = 0.0
    var last = ""
    var backlog = 0.0
    var interrupted: Action?
    var previous = ""
    var firstPartial = false
    for i in stride(from: 0, through: samples.count - 320, by: 320) {
      let frame = Array(samples[i..<i + 320])
      let t = now()
      var final = try await decoder.feed(frame)
      if ptt && i + 320 == samples.count { final = try await decoder.finalize() }
      let ms = (now() - t) * 1000
      backlog = max(0, backlog - 20) + ms
      times.append(ms)
      total += ms
      if !decoder.text.isEmpty { last = decoder.text }
      if !firstPartial && !decoder.text.isEmpty {
        firstPartial = true
        partialTimes.append(Double(i + 320) / 16 + backlog)
      }
      if joint && previous != decoder.text,
        let signal = Parser.earlyInterrupt(decoder.text, active: env["ACTIVE"] == "1")
      {
        if interrupted == nil { partialStops += 1 }
        if interrupted != .pause { interrupted = signal }
      }
      previous = decoder.text
      if var final {
        var repair = 0.0
        if let signal = interrupted, Parser.interrupt(Parser.clean(final)) != .pause {
          final = signal == .pause ? "pause listening" : "stop"
        } else if joint,
          SecondPass.needsRepair(final, corrected: final, aliases: [:], pcm: decoder.repairSamples)
        {
          let started = now()
          let answer = try await second.read(decoder.repairSamples, numbers: false)
          repair = (now() - started) * 1000
          repairTimes.append(repair)
          // Neutral scene, no active grid or motion. No actions ever get dispatched in replay.
          if repair < 1600 && SecondPass.safeRepair(answer, grid: false, moving: false) {
            repaired += 1
            final = answer
          }
        }
        interrupted = nil
        guard !final.isEmpty else { continue }
        result.append(final)
        inference.append(decoder.lastFlush)
        flush.append(ms)
        endpoints.append(Double(i + 320 - end) / 16)
        estimate.append(backlog + repair + Double(i + 320 - end) / 16)
        if end < 16000 { common.append(backlog + repair + Double(i + 320 - end) / 16) }
      }
    }
    decoding.append(total)
    let expected = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
    print("clip\t\(expected)\t\(result.joined(separator:" | "))\t\(last)")
  }
  if joint {
    print(
      "Early interrupts", partialStops, "GPU repairs accepted", repaired, "of", repairTimes.count)
    report("Secondary inference", repairTimes)
  }
  report("First partial from clip start", partialTimes)
  report("Decoder final inference", inference)
  report("Endpoint + final compute", estimate)
  report("Short (<1s) endpoint + compute", common)
  report("20 ms feed", times)
  report("Final frame incl flush", flush)
  report("Endpoint audio after last sample above 0.004", endpoints)
  report("Total compute per clip", decoding)
}
