import AVFoundation
import Foundation

public enum AudioSampleLoader {
    public static func load16kMonoSamples(from url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let sourceFormat = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)

        guard let sourceBuffer = AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frameCount) else {
            throw AudioRecorder.RecorderError.formatConversionFailed
        }
        try file.read(into: sourceBuffer)

        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32,
                                               sampleRate: 16_000,
                                               channels: 1,
                                               interleaved: false) else {
            throw AudioRecorder.RecorderError.formatConversionFailed
        }

        guard let converter = AVAudioConverter(from: sourceFormat, to: targetFormat) else {
            throw AudioRecorder.RecorderError.formatConversionFailed
        }

        guard let convertedBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: frameCount) else {
            throw AudioRecorder.RecorderError.formatConversionFailed
        }

        var error: NSError?
        let status = converter.convert(to: convertedBuffer, error: &error) { _, outStatus in
            outStatus.pointee = .haveData
            return sourceBuffer
        }

        if status == .error || error != nil {
            throw error ?? AudioRecorder.RecorderError.formatConversionFailed
        }

        guard let channelData = convertedBuffer.floatChannelData else {
            throw AudioRecorder.RecorderError.formatConversionFailed
        }

        let length = Int(convertedBuffer.frameLength)
        let rawSamples = Array(UnsafeBufferPointer(start: channelData.pointee, count: length))
        let trimmed = AudioSignalProcessor.trimSilence(from: rawSamples, sampleRate: Int(targetFormat.sampleRate))
        let denoised = AudioDenoiser.applyNoiseGate(to: trimmed, sampleRate: Int(targetFormat.sampleRate))
        return denoised
    }
}
