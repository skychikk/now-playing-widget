import Foundation

/// Deterministic random numbers so a track keeps the same waveform between refreshes.
struct SplitMix64 {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }

    mutating func nextDouble() -> Double {
        Double(next() >> 11) / Double(UInt64(1) << 53)
    }
}

/// FNV-1a: unlike `String.hashValue` it is the same in every process.
enum StableHash {
    static func of(_ string: String) -> UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in string.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x0000_0100_0000_01B3
        }
        return hash
    }
}

enum Waveform {
    /// A song-shaped waveform: quieter intro and outro, a few "phrases", some grain.
    static func levels(seed: UInt64, count: Int) -> [Double] {
        guard count > 0 else { return [] }
        var rng = SplitMix64(state: seed)
        let f1 = 1.5 + rng.nextDouble() * 2.5
        let f2 = 5 + rng.nextDouble() * 6
        let p1 = rng.nextDouble() * 2 * .pi
        let p2 = rng.nextDouble() * 2 * .pi

        var raw: [Double] = []
        raw.reserveCapacity(count)
        for i in 0..<count {
            let x = Double(i) / Double(max(count - 1, 1))
            let envelope = 0.45 + 0.55 * sin(x * .pi)
            let wave = 0.55 + 0.25 * sin(x * f1 * 2 * .pi + p1) + 0.12 * sin(x * f2 * 2 * .pi + p2)
            let grain = 0.35 * (rng.nextDouble() - 0.5)
            raw.append(max(0.05, envelope * (wave + grain)))
        }

        let source = raw
        let smoothed = source.indices.map { i -> Double in
            let a = source[max(i - 1, 0)]
            let b = source[i]
            let c = source[min(i + 1, source.count - 1)]
            return a * 0.25 + b * 0.5 + c * 0.25
        }

        let lo = smoothed.min() ?? 0
        let hi = smoothed.max() ?? 1
        let span = max(hi - lo, 0.0001)
        return smoothed.map { 0.16 + 0.84 * ($0 - lo) / span }
    }

    /// Makes the bars around the playhead dance from frame to frame.
    static func animated(_ base: [Double], progress: Double, frame: Int, playing: Bool) -> [Double] {
        animated(base, progress: progress, phase: Double(frame), playing: playing)
    }

    /// Same, with a continuous phase (the app animates it at 60 fps; widgets step by frame).
    static func animated(_ base: [Double], progress: Double, phase: Double, playing: Bool) -> [Double] {
        guard playing, !base.isEmpty else { return base }
        let head = progress * Double(base.count)
        let t = phase
        return base.enumerated().map { i, value in
            let distance = abs(Double(i) - head)
            let falloff = max(0, 1 - distance / 6)
            let wobble = sin(t * 1.9 + Double(i) * 0.8)
            let pulse = 0.08 * sin(t * 1.3 + Double(i) * 0.35)
            return min(1, max(0.08, value * (1 + 0.45 * falloff * wobble + pulse)))
        }
    }
}
