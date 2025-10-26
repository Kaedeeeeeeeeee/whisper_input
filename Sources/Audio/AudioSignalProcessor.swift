import Foundation

enum AudioSignalProcessor {
    static func trimSilence(from samples: [Float],
                            sampleRate: Int = 16_000,
                            thresholdDB: Float = -42,
                            minSpeechDuration: TimeInterval = 0.25,
                            padding: TimeInterval = 0.12) -> [Float] {
        guard !samples.isEmpty else { return samples }

        let frameLength = Int(Double(sampleRate) * 0.03) // 30 ms
        let hopLength = max(1, frameLength / 2)
        let minSpeechFrames = Int((minSpeechDuration * Double(sampleRate)) / Double(hopLength)).clamped(toMinimum: 1)
        let paddingFrames = Int((padding * Double(sampleRate)) / Double(hopLength)).clamped(toMinimum: 1)

        var envelope: [Float] = []
        var index = 0
        var maxDB: Float = -.infinity

        while index < samples.count {
            let end = min(index + frameLength, samples.count)
            let frame = samples[index..<end]
            let rms = sqrt(frame.reduce(0) { $0 + $1 * $1 } / Float(frame.count))
            let db = 20 * log10(max(rms, 1e-7))
            envelope.append(db)
            maxDB = max(maxDB, db)
            index += hopLength
        }

        let dynamicThreshold = max(thresholdDB, maxDB - 25)
        let speechFrames: [Bool] = envelope.map { $0 > dynamicThreshold }

        // collect speech frame ranges with smoothing and padding
        var segments: [(Int, Int)] = []
        var currentStart: Int?
        var consecutive = 0

        for (i, isSpeech) in speechFrames.enumerated() {
            if isSpeech {
                if currentStart == nil {
                    currentStart = i
                    consecutive = 0
                }
                consecutive += 1
            } else if let start = currentStart {
                if consecutive >= minSpeechFrames {
                    let paddedStart = Swift.max(0, start - paddingFrames)
                    let paddedEnd = Swift.min(speechFrames.count, i + paddingFrames)
                    segments.append((paddedStart, paddedEnd))
                }
                currentStart = nil
                consecutive = 0
            }
        }

        if let start = currentStart, consecutive >= minSpeechFrames {
            let paddedStart = Swift.max(0, start - paddingFrames)
            let paddedEnd = speechFrames.count
            segments.append((paddedStart, paddedEnd))
        }

        if segments.isEmpty {
            return samples
        }

        // merge overlapping segments
        var merged: [(Int, Int)] = []
        for segment in segments.sorted(by: { $0.0 < $1.0 }) {
            if var last = merged.last, segment.0 <= last.1 {
                last.1 = Swift.max(last.1, segment.1)
                merged[merged.count - 1] = last
            } else {
                merged.append(segment)
            }
        }

        var output: [Float] = []
        output.reserveCapacity(samples.count)

        for (startFrame, endFrame) in merged {
            let startSample = Swift.min(startFrame * hopLength, samples.count - 1)
            let endSample = Swift.min((endFrame * hopLength) + frameLength, samples.count)
            if startSample < endSample {
                output.append(contentsOf: samples[startSample..<endSample])
            }
        }

        return output.isEmpty ? samples : output
    }
}

private extension Int {
    func clamped(toMinimum minimum: Int) -> Int {
        Swift.max(self, minimum)
    }
}
