import Foundation
import Audio
import Shared
import WhisperBridge

@MainActor
final class TranscriptionController: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        case recording
        case transcribing
        case error(String)
    }

    @Published var state: State = .idle
    @Published var inputLevel: Float = -160
    @Published var lastResult: TranscriptionResult?

    private let recorder = AudioRecorder()
    private var recorderURL: URL?
    private var session: WhisperSession?
    private var configuration: TranscriptionConfig?

    override init() {
        super.init()
        recorder.delegate = self
    }

    var isSessionReady: Bool {
        session != nil
    }

    func configure(modelPath: URL, config: TranscriptionConfig) {
        configuration = config
        session = nil

        let weakSelf = WeakBox(self)
        let shouldUseGPU = config.shouldUseGPU
        Task.detached(priority: .userInitiated) { [weakSelf, modelPath, shouldUseGPU] in
            do {
                let newSession = try WhisperSession(modelURL: modelPath, useGPU: shouldUseGPU)
                await MainActor.run {
                    weakSelf.value?.store(session: newSession)
                }
            } catch {
                await MainActor.run {
                    weakSelf.value?.setError("无法加载模型: \(error.localizedDescription)")
                }
            }
        }
    }

    func startRecording() {
        guard state == .idle else { return }
        do {
            try recorder.startRecording()
            state = .recording
        } catch {
            state = .error("录音启动失败: \(error.localizedDescription)")
        }
    }

    func stopRecordingAndTranscribe() {
        guard state == .recording else { return }
        recorder.stopRecording()
        state = .transcribing
    }

    private func transcribeRecordedAudio() async {
        guard let audioURL = recorderURL,
              let currentSession = session,
              let currentConfig = configuration else {
            state = .error("缺少录音或模型会话")
            return
        }

        let weakSelf = WeakBox(self)
        Task.detached(priority: .userInitiated) { [weakSelf, audioURL, currentSession, currentConfig] in
            do {
                let samples = try AudioSampleLoader.load16kMonoSamples(from: audioURL)
                let result = try await currentSession.transcribe(samples: samples, config: currentConfig)
                try? FileManager.default.removeItem(at: audioURL)

                await MainActor.run {
                    guard let controller = weakSelf.value else { return }
                    controller.lastResult = result
                    controller.state = .idle
                }
            } catch {
                await MainActor.run {
                    guard let controller = weakSelf.value else { return }
                    controller.state = .error("转写失败: \(error.localizedDescription)")
                }
            }
        }
    }

    @MainActor
    private func store(session: WhisperSession) {
        self.session = session
        if case .error = state {
            state = .idle
        }
    }

    @MainActor
    private func setError(_ message: String) {
        state = .error(message)
    }
}

extension TranscriptionController: AudioRecorderDelegate {
    nonisolated func audioRecorder(_ recorder: AudioRecorder, didUpdatePower averagePower: Float) {
        let weakSelf = WeakBox(self)
        Task { @MainActor in
            weakSelf.value?.inputLevel = averagePower
        }
    }

    nonisolated func audioRecorder(_ recorder: AudioRecorder, didFinishRecordingTo url: URL, duration: TimeInterval) {
        let weakSelf = WeakBox(self)
        Task { @MainActor in
            weakSelf.value?.recorderURL = url
            await weakSelf.value?.transcribeRecordedAudio()
        }
    }

    nonisolated func audioRecorder(_ recorder: AudioRecorder, didFailWith error: Error) {
        let weakSelf = WeakBox(self)
        Task { @MainActor in
            weakSelf.value?.state = .error("录音出错: \(error.localizedDescription)")
        }
    }
}
