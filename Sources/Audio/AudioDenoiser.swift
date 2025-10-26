import Foundation

enum AudioDenoiser {
    static func applyNoiseGate(to samples: [Float],
                               sampleRate: Int = 16_000,
                               thresholdDB: Float = -50,
                               ratio: Float = 3.0,
                               attackTime: TimeInterval = 0.003,
                               releaseTime: TimeInterval = 0.08) -> [Float] {
        guard !samples.isEmpty else { return samples }

        let threshold = powf(10.0, Float(thresholdDB) / 20.0)
        let attackCoeff = expf(-1.0 / (Float(sampleRate) * Float(attackTime)))
        let releaseCoeff = expf(-1.0 / (Float(sampleRate) * Float(releaseTime)))

        var envelope: Float = 0
        var output = samples

        for i in 0..<output.count {
            let absSample = fabsf(output[i])
            if absSample > envelope {
                envelope = attackCoeff * (envelope - absSample) + absSample
            } else {
                envelope = releaseCoeff * (envelope - absSample) + absSample
            }
            envelope = max(envelope, 0)

            if envelope < threshold {
                let gain = powf(envelope / max(threshold, 1e-6), ratio)
                output[i] *= max(gain, 0.0)
            }
        }

        return output
    }
}
