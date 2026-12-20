import AVFoundation

func report(_ name:String,_ ms:[Double]) {
    let v = ms.sorted()
    guard !v.isEmpty else { return }
    print(String(format:"%@ n=%d  p50 %.3f  p95 %.3f  max %.3f ms",name,v.count,v[Int(ceil(0.5*Double(v.count)))-1],v[Int(ceil(0.95*Double(v.count)))-1],v.last!))
}

func replay(_ paths:[String]) async throws {
    let start = now()
    try await Models.check()
    let verified = now()
    let model = try await Models.warm()
    print("Verify ms", (verified-start)*1000, "load & warm ms", (now()-verified)*1000)
    var times = [Double](), flush = [Double](), endpoints = [Double](), decoding = [Double]()
    let compare = ProcessInfo.processInfo.environment["TDT"] == "1"
    if compare {try await Models.check("TDT")}
    let t = now()
    let tdt = compare ? try await Models.tdt() : nil
    if compare {print("TDT load and warm ms",(now()-t)*1000)}
    for path in paths {
        let file = try AVAudioFile(forReading:URL(fileURLWithPath:path))
        guard file.processingFormat.sampleRate == 16000, file.length < 320000 else { throw Fault("Expected a short 16kHz clip") }
        let audio = AVAudioPCMBuffer(pcmFormat:file.processingFormat,frameCapacity:AVAudioFrameCount(file.length))!
        try file.read(into:audio)
        var samples = Array(UnsafeBufferPointer(start:audio.floatChannelData![0],count:Int(audio.frameLength)))
        let end = samples.lastIndex(where:{abs($0)>0.004}) ?? samples.count
        samples += Array(repeating:0,count:16000)
        let decoder = StreamDecoder(model,continuous:true,ms:320)
        decoder.finalizer = tdt
        var result = [String](), total = 0.0, last = ""
        for i in stride(from:0,through:samples.count-320,by:320) {
            let frame = Array(samples[i..<i+320])
            let t = now()
            let final = try await decoder.feed(frame)
            let ms = (now()-t)*1000
            times.append(ms); total += ms
            if !decoder.text.isEmpty {last = decoder.text}
            if let final, !final.isEmpty {
                result.append(final)
                flush.append(ms); endpoints.append(Double(i+320-end)/16)
            }
        }
        decoding.append(total)
        let expected = URL(fileURLWithPath:path).deletingPathExtension().lastPathComponent
        print("clip\t\(expected)\t\(result.joined(separator:" | "))\t\(last)")
    }
    report("20 ms feed",times); report("Final frame incl flush",flush)
    report("Endpoint audio after last sample above 0.004",endpoints); report("Total compute per clip",decoding)
}
