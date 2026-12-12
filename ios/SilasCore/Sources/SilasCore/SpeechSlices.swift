/// One recording, from its first live preview through its final decode.
/// The caller serializes inference on the model's existing queue.
public actor SpeechSlices {
    private struct Completed {
        let audio: [Float]
        let text: String
    }

    private var completed: [Int: Completed] = [:]

    public init() {}

    /// FluidAudio 0.9.1 switches to an overlapping token merge above 15 s.
    /// Prefer 9 to 15 s sections. If speech is uninterrupted, keep it
    /// intact and resume splitting at the next pause with speech on both sides.
    static func ranges(_ audio: [Float]) -> [Range<Int>] {
        let second = AudioPadding.minimumSamples
        guard audio.count > 15 * second else { return [audio.indices] }
        let frame = 320
        var power: [Float] = []
        for base in stride(from: 0, to: audio.count - frame + 1, by: frame) {
            var sum: Float = 0
            for i in base..<(base + frame) { sum += audio[i] * audio[i] }
            power.append(sum / Float(frame))
        }
        var start = 0
        var sections: [Range<Int>] = []
        while audio.count - start * frame > 15 * second {
            let last = (audio.count - second) / frame
            let limit = min(0.006 * 0.006, (power[start..<(start + 750)].max() ?? 0) * 0.04 * 0.04)
            var cut: Int?
            var best = Float.infinity
            for mid in (start + 450)...min(start + 747, last) {
                let loudest = power[(mid - 3)..<(mid + 3)].max()!
                guard loudest < limit,
                      power[(mid - 50)..<mid].contains(where: { $0 > loudest * 4 }),
                      power[mid..<(mid + 50)].contains(where: { $0 > loudest * 4 }) else { continue }
                let cost = loudest + Float(start + 747 - mid) * limit / 1500
                if cost < best { best = cost; cut = mid }
            }
            guard let cut = cut ?? nextPause(power, start: start, last: last) else { break }
            sections.append((start * frame)..<(cut * frame))
            start = cut
        }
        sections.append((start * frame)..<audio.count)
        return sections
    }

    /// When the preferred window misses, consider earlier breaks, long
    /// silences and speech after a quiet opening. Measure the drop against
    /// sound outside each interval, independent of the initial peak.
    private static func nextPause(_ power: [Float], start: Int, last: Int) -> Int? {
        let quiet: Float = 0.006 * 0.006
        var best: Int?
        var i = start
        while i < power.count {
            guard power[i] < quiet else { i += 1; continue }
            let begin = i
            while i < power.count && power[i] < quiet { i += 1 }
            guard begin > start, i < power.count, i - begin >= 6 else { continue }
            let left = power[max(start, begin - 50)..<begin].max()!
            let right = power[i..<min(i + 50, power.count)].max()!
            let mid = min(last, max(start + 50, (begin + i) / 2))
            guard mid >= begin + 3, mid <= i - 3,
                  power[(mid - 3)..<(mid + 3)].max()! < min(left, right) / 4 else { continue }
            if mid > start + 750 { return best ?? mid }
            best = mid
        }
        return best
    }

    public func transcribe(_ audio: [Float], decode: ([Float]) async throws -> String) async throws -> String {
        try Task.checkCancellation()
        let parts = Self.ranges(audio)
        var words: [String] = []
        for (index, range) in parts.enumerated() {
            try Task.checkCancellation()
            let last = index == parts.count - 1
            let piece = parts.count == 1 ? audio : Array(audio[range])
            let text: String
            if !last, let cached = completed[index], cached.audio == piece {
                text = cached.text
            } else {
                completed[index] = nil
                text = try await decode(AudioPadding.padded(piece))
                try Task.checkCancellation()
                if !last, !text.isEmpty {
                    completed[index] = Completed(audio: piece, text: text)
                }
            }
            if !text.isEmpty { words.append(text) }
        }
        return words.joined(separator: " ")
    }
}
