import Foundation
import whisper
import Shared

public enum WhisperBridgeError: Error {
    case modelNotFound(URL)
    case contextInitializationFailed
    case transcriptionFailed(Int32)
}

public actor WhisperSession {
    private var context: OpaquePointer
    private let sampleRate: Int = 16_000

    public init(modelURL: URL, useGPU: Bool) throws {
        guard FileManager.default.fileExists(atPath: modelURL.path) else {
            throw WhisperBridgeError.modelNotFound(modelURL)
        }

        var params = whisper_context_default_params()
        params.use_gpu = useGPU
        params.flash_attn = useGPU

        guard let ctx = whisper_init_from_file_with_params(modelURL.path, params) else {
            throw WhisperBridgeError.contextInitializationFailed
        }
        context = ctx
    }

    deinit {
        whisper_free(context)
    }

    public func transcribe(samples: [Float], config: TranscriptionConfig) throws -> TranscriptionResult {
        let greedy = whisper_full_default_params(WHISPER_SAMPLING_GREEDY)
        let beam = whisper_full_default_params(WHISPER_SAMPLING_BEAM_SEARCH)

        var params = config.beamSearch ? beam : greedy
        params.translate = (config.task == .translate)
        params.temperature = config.temperature
        params.print_progress = false
        params.print_realtime = false
        params.print_timestamps = false
        params.single_segment = false
        params.max_len = 0
        params.offset_ms = 0
        params.no_context = true
        params.token_timestamps = config.wordTimestamps

        let threads = max(1, ProcessInfo.processInfo.processorCount - 2)
        params.n_threads = Int32(threads)

        var languagePointer: UnsafeMutablePointer<CChar>?
        if let language = config.language {
            languagePointer = strdup(language)
            if let languagePointer {
                params.language = UnsafePointer(languagePointer)
            }
        } else {
            params.language = nil
        }

        defer {
            if let languagePointer {
                free(languagePointer)
            }
        }

        var text = ""
        var segments = [TranscriptSegment]()

        let result = samples.withUnsafeBufferPointer { buffer -> Int32 in
            guard let base = buffer.baseAddress else { return -1 }
            return whisper_full(context, params, base, Int32(samples.count))
        }

        if result != 0 {
            throw WhisperBridgeError.transcriptionFailed(result)
        }

        let segmentCount = Int(whisper_full_n_segments(context))
        for index in 0..<segmentCount {
            let cString = whisper_full_get_segment_text(context, Int32(index))
            guard let cString else { continue }
            let segmentText = String(cString: cString)
            text += segmentText

            let start = Double(whisper_full_get_segment_t0(context, Int32(index))) * 0.01
            let end = Double(whisper_full_get_segment_t1(context, Int32(index))) * 0.01
            let segment = TranscriptSegment(index: index, start: start, end: end, text: segmentText.trimmingCharacters(in: .whitespacesAndNewlines))
            segments.append(segment)
        }

        let audioDuration = Double(samples.count) / Double(sampleRate)
        return TranscriptionResult(text: text.trimmingCharacters(in: .whitespacesAndNewlines), segments: segments, duration: audioDuration)
    }
}
