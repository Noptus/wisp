import AVFoundation
import CryptoKit
import FluidAudio
import CoreML
import Accelerate

let home = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/WhisperMouse")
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
            guard let data = try? Data(contentsOf: at, options: .mappedIfSafe), data.count == size else { return false }
            return SHA256.hash(data: data).map { String(format:"%02x", $0) }.joined() == hash
        }
    }
    static func check(_ name:String = "Model", download: Bool = false, report: (Double) -> Void = {_ in}) async throws {
        let url = Bundle.main.url(forResource: name, withExtension:"json") ?? URL(fileURLWithPath:"Resources/\(name).json")
        let files = try JSONDecoder().decode([File].self, from: Data(contentsOf:url))
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }
        for (i,file) in files.enumerated() {
            report(Double(i) / Double(files.count))
            if file.verified(file.item) { continue }
            guard download else { throw Fault("Speech files missing or damaged. Choose Download in Settings.") }
            let (tmp,response) = try await session.download(from: file.url)
            guard (response as? HTTPURLResponse)?.statusCode == 200, file.verified(tmp) else { throw Fault("Download failed verification. Please retry.") }
            try FileManager.default.createDirectory(at:file.item.deletingLastPathComponent(),withIntermediateDirectories:true)
            try Data(contentsOf:tmp,options:.mappedIfSafe).write(to:file.item,options:.atomic)
        }
        report(1)
    }
    static func tdt() async throws -> AsrManager {
        let models = try AsrModels.loadLocal(from:home.appendingPathComponent("tdt"))
        let manager = AsrManager(models:models)
        var state = try TdtDecoderState()
        _ = try await manager.transcribe([Float](repeating:0,count:16000),decoderState:&state)
        return manager
    }
    static func warm() async throws -> StreamingEouAsrManager {
        let config = MLModelConfiguration()
        config.computeUnits = .cpuAndNeuralEngine
        let asr = StreamingEouAsrManager(configuration:config,chunkSize:.ms160,eouDebounceMs:0)
        try await asr.loadModels(from:home.appendingPathComponent("160ms"))
        await asr.injectSilence(0.32)
        try await asr.processBufferedAudio()
        await asr.reset()
        return asr
    }
}

final class Microphone: NSObject, AVCaptureAudioDataOutputSampleBufferDelegate {
    private let queue = DispatchQueue(label:"wisp.mic",qos:.userInteractive)
    private let session = AVCaptureSession()
    private let output = AVCaptureAudioDataOutput()
    private let pipe: AsyncThrowingStream<[Float],Error>.Continuation
    let frames: AsyncThrowingStream<[Float],Error>
    override init() {
        (frames,pipe) = AsyncThrowingStream.makeStream(bufferingPolicy:.bufferingOldest(100))
        super.init()
    }
    static var inputs: [AVCaptureDevice] {
        AVCaptureDevice.DiscoverySession(deviceTypes:[.microphone,.external],mediaType:.audio,position:.unspecified).devices
    }
    func start(_ uid: String) {
        queue.async { [self] in
            do {
                guard let device = uid.isEmpty ? AVCaptureDevice.default(for:.audio) : Self.inputs.first(where: {$0.uniqueID == uid}) else {
                    throw Fault("Microphone unavailable. Check your input in Settings.")
                }
                let input = try AVCaptureDeviceInput(device: device)
                guard session.canAddInput(input) else { throw Fault("Cannot open microphone") }
                session.addInput(input)
                output.audioSettings = [AVFormatIDKey:kAudioFormatLinearPCM, AVSampleRateKey:16000,
                    AVNumberOfChannelsKey:1, AVLinearPCMBitDepthKey:32, AVLinearPCMIsFloatKey:true,
                    AVLinearPCMIsNonInterleaved:false, AVLinearPCMIsBigEndianKey:false]
                guard session.canAddOutput(output) else { throw Fault("Audio format unavailable") }
                session.addOutput(output)
                output.setSampleBufferDelegate(self,queue:queue)
                session.startRunning()
                if !session.isRunning { throw Fault("Microphone did not start") }
            } catch { pipe.finish(throwing:error) }
        }
    }
    func stop() {
        queue.async { [self] in
            output.setSampleBufferDelegate(nil,queue:nil)
            pipe.finish()
            session.stopRunning()
        }
    }
    func captureOutput(_ output:AVCaptureOutput,didOutput sample:CMSampleBuffer,from connection:AVCaptureConnection) {
        guard let buffer = sample.dataBuffer, let desc = sample.formatDescription?.audioStreamBasicDescription,
              desc.mSampleRate == 16000, desc.mBytesPerFrame == 4 else {
            pipe.finish(throwing:Fault("Unsupported microphone format"))
            return
        }
        var pcm = [Float](repeating:0,count:sample.numSamples)
        let result = pcm.withUnsafeMutableBytes { raw in
            CMBlockBufferCopyDataBytes(buffer,atOffset:0,dataLength:raw.count,destination:raw.baseAddress!)
        }
        if result != noErr { pipe.finish(throwing:Fault("Mic disconnected")) }
        else if case .dropped = pipe.yield(pcm) { pipe.finish(throwing:Fault("Mic fell behind. Restart listening.")) }
    }
}

/// One serial consumer per listening session. A cancelled consumer is joined before reusing the model.
final class StreamDecoder {
    let model: StreamingEouAsrManager
    let pause: Int
    let continuous: Bool
    var voice = 0, quiet = 0, length = 0
    var floor: Float = 0.0007
    var pending = [Float](repeating:0,count:3200)
    var utterance = [Float]()
    var finalizer:AsrManager?
    var text = ""
    var level: Float = 0
    init(_ model: StreamingEouAsrManager, continuous: Bool, ms: Int) {
        self.model = model
        self.continuous = continuous
        pause = ms * 16
    }
    func feed(_ pcm:[Float]) async throws -> String? {
        guard !pcm.isEmpty else { return nil }
        level = vDSP.rootMeanSquare(pcm)
        let loud = level > max(0.002, min(0.016,floor*3))
        if loud { voice += pcm.count; quiet = 0 } else {
            quiet += pcm.count
            if voice == 0 { floor = 0.95 * floor + 0.05 * level }
        }
        pending += pcm
        if voice == 0 {
            if pending.count > 3200 { pending.removeFirst(pending.count-3200) }
            return nil
        }
        length += pcm.count
        if pending.count >= 640 {
            try await drain()
        }
        if length > 16_000 * 18 { throw Fault("Command too long. Start listening again.") }
        if continuous && quiet >= pause { return try await finalize() }
        return nil
    }
    private func drain() async throws {
        let n = AVAudioFrameCount(pending.count)
        guard n > 0 else { return }
        let format = AVAudioFormat(standardFormatWithSampleRate:16000,channels:1)!
        let buffer = AVAudioPCMBuffer(pcmFormat:format,frameCapacity:n)!
        buffer.frameLength = n
        buffer.floatChannelData![0].update(from:pending,count:Int(n))
        if finalizer != nil {utterance += pending}
        pending.removeAll(keepingCapacity:true)
        try await model.appendAudio(buffer)
        try await model.processBufferedAudio()
        text = await model.getPartialTranscript()
        if await model.eouDetected { try await model.rearm(keepTranscript:true) }
    }
    func finalize() async throws -> String {
        if voice >= 640 {
            try await drain()
            // Flush right context when the user releases the shortcut mid-syllable.
            if let finalizer {
                var state = try TdtDecoderState()
                text = try await finalizer.transcribe(utterance + [Float](repeating:0,count:3200),decoderState:&state).text
            } else {
            await model.injectSilence(0.48)
            try await model.processBufferedAudio()
            text = try await model.finish()
            }
        } else { text = "" }
        let result = text.trimmingCharacters(in:.whitespacesAndNewlines)
        await model.reset()
        pending = [Float](repeating:0,count:3200)
        utterance.removeAll()
        voice = 0; quiet = 0; length = 0; text = ""
        return result
    }
}
