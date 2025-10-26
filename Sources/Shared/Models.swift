import Foundation

public enum TranscriptionTask: String, CaseIterable, Codable, Sendable {
    case transcribe
    case translate
}

public struct TranscriptionConfig: Codable, Equatable, Sendable {
    public var modelPath: URL
    public var task: TranscriptionTask
    public var language: String?
    public var shouldUseGPU: Bool
    public var temperature: Float
    public var beamSearch: Bool
    public var wordTimestamps: Bool

    public init(
        modelPath: URL,
        task: TranscriptionTask = .transcribe,
        language: String? = nil,
        shouldUseGPU: Bool = true,
        temperature: Float = 0.0,
        beamSearch: Bool = false,
        wordTimestamps: Bool = false
    ) {
        self.modelPath = modelPath
        self.task = task
        self.language = language
        self.shouldUseGPU = shouldUseGPU
        self.temperature = temperature
        self.beamSearch = beamSearch
        self.wordTimestamps = wordTimestamps
    }
}

public struct TranscriptSegment: Hashable, Codable, Sendable {
    public let index: Int
    public let start: TimeInterval
    public let end: TimeInterval
    public let text: String

    public init(index: Int, start: TimeInterval, end: TimeInterval, text: String) {
        self.index = index
        self.start = start
        self.end = end
        self.text = text
    }
}

public struct TranscriptionResult: Hashable, Codable, Sendable {
    public let text: String
    public let segments: [TranscriptSegment]
    public let duration: TimeInterval

    public init(text: String, segments: [TranscriptSegment], duration: TimeInterval) {
        self.text = text
        self.segments = segments
        self.duration = duration
    }
}
