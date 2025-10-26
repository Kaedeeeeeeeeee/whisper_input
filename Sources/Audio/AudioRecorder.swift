import AVFoundation
import Foundation

public protocol AudioRecorderDelegate: AnyObject {
    func audioRecorder(_ recorder: AudioRecorder, didUpdatePower averagePower: Float)
    func audioRecorder(_ recorder: AudioRecorder, didFinishRecordingTo url: URL, duration: TimeInterval)
    func audioRecorder(_ recorder: AudioRecorder, didFailWith error: Error)
}

public final class AudioRecorder: NSObject {
    public enum RecorderError: Error {
        case engineUnavailable
        case formatConversionFailed
        case cannotCreateFile
        case microphonePermissionDenied
    }

    private let engine = AVAudioEngine()
    private let eqNode = AVAudioUnitEQ(numberOfBands: 1)
    private let mixerNode = AVAudioMixerNode()
    private let audioQueue = DispatchQueue(label: "com.whisper.transcriber.audio")
    private var recordingStartDate: Date?
    private var tempFileURL: URL?
    private var fileHandle: AVAudioFile?

    public weak var delegate: AudioRecorderDelegate?

    public override init() {
        super.init()
        configureProcessingChain()
        engine.mainMixerNode.outputVolume = 0
    }

    public func startRecording() throws {
        try ensureMicrophonePermission()

        guard fileHandle == nil else { return }
        let inputNode = engine.inputNode
        let inputFormat = inputNode.inputFormat(forBus: 0)
        let outputFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
        let converter = AVAudioConverter(from: inputFormat, to: outputFormat)

        let tempDir = URL(fileURLWithPath: NSTemporaryDirectory())
        let fileURL = tempDir.appendingPathComponent(UUID().uuidString).appendingPathExtension("caf")
        guard let audioFile = try? AVAudioFile(forWriting: fileURL, settings: outputFormat.settings) else {
            throw RecorderError.cannotCreateFile
        }
        tempFileURL = fileURL
        fileHandle = audioFile
        recordingStartDate = Date()

        // prepare engine graph: input -> EQ -> dynamics -> mainMixer (silent)
        if !engine.attachedNodes.contains(eqNode) {
            engine.attach(eqNode)
        }
        if !engine.attachedNodes.contains(mixerNode) {
            engine.attach(mixerNode)
        }

        engine.disconnectNodeOutput(inputNode)
        engine.connect(inputNode, to: eqNode, format: inputFormat)
        engine.connect(eqNode, to: mixerNode, format: inputFormat)
        engine.connect(mixerNode, to: engine.mainMixerNode, format: inputFormat)
        engine.mainMixerNode.outputVolume = 0

        mixerNode.installTap(onBus: 0, bufferSize: 1024, format: inputFormat) { [weak self] (buffer: AVAudioPCMBuffer, _: AVAudioTime?) in
            guard let self else { return }
            self.audioQueue.async {
                guard let converter = converter else { return }
                guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: buffer.frameCapacity) else {
                    DispatchQueue.main.async {
                        self.delegate?.audioRecorder(self, didFailWith: RecorderError.formatConversionFailed)
                    }
                    return
                }
                var error: NSError?
                let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
                    outStatus.pointee = .haveData
                    return buffer
                }

                let status = converter.convert(to: pcmBuffer, error: &error, withInputFrom: inputBlock)
                switch status {
                case .haveData:
                    do {
                        try self.fileHandle?.write(from: pcmBuffer)
                        let averagePower = self.averagePower(from: buffer)
                        DispatchQueue.main.async {
                            self.delegate?.audioRecorder(self, didUpdatePower: averagePower)
                        }
                    } catch {
                        DispatchQueue.main.async {
                            self.delegate?.audioRecorder(self, didFailWith: error)
                        }
                    }
                case .inputRanDry, .endOfStream, .noDataNow:
                    break
                case .error:
                    break
                @unknown default:
                    break
                }
            }
        }

        engine.prepare()
        engine.stop()
        try engine.start()
    }

    public func stopRecording() {
        guard engine.isRunning else { return }
        mixerNode.removeTap(onBus: 0)
        engine.disconnectNodeOutput(engine.inputNode)
        engine.disconnectNodeInput(eqNode)
        engine.disconnectNodeInput(mixerNode)
        engine.stop()

        audioQueue.async { [weak self] in
            guard let self else { return }
            self.fileHandle = nil

            if let url = self.tempFileURL {
                let duration = self.recordingStartDate.map { Date().timeIntervalSince($0) } ?? 0
                DispatchQueue.main.async {
                    self.delegate?.audioRecorder(self, didFinishRecordingTo: url, duration: duration)
                }
            }
            self.recordingStartDate = nil
            self.tempFileURL = nil
        }
    }

    private func averagePower(from buffer: AVAudioPCMBuffer) -> Float {
        guard let channelData = buffer.floatChannelData else { return -160 }
        let channelDataValue = channelData[0]
        let channelDataValueArray = stride(
            from: 0,
            to: Int(buffer.frameLength),
            by: buffer.stride
        ).map { channelDataValue[$0] }

        let rms = sqrt(channelDataValueArray.map { $0 * $0 }.reduce(0, +) / Float(buffer.frameLength))
        return 20 * log10(rms)
    }

    private func ensureMicrophonePermission() throws {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        switch status {
        case .authorized:
            return
        case .denied, .restricted:
            throw RecorderError.microphonePermissionDenied
        case .notDetermined:
            let semaphore = DispatchSemaphore(value: 0)
            var granted = false
            AVCaptureDevice.requestAccess(for: .audio) { allowed in
                granted = allowed
                semaphore.signal()
            }
            semaphore.wait()
            if !granted {
                throw RecorderError.microphonePermissionDenied
            }
        @unknown default:
            throw RecorderError.microphonePermissionDenied
        }
    }

    private func configureProcessingChain() {
        if !engine.attachedNodes.contains(eqNode) {
            engine.attach(eqNode)
        }
        if let highPass = eqNode.bands.first {
            highPass.filterType = .highPass
            highPass.frequency = 120
            highPass.bandwidth = 0.5
            highPass.gain = 0
            highPass.bypass = false
        }
    }
}
