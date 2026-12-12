/// One recording, from its first live preview through its final decode.
/// The caller serializes inference on the model's existing queue.
public actor SpeechSlices {
    private struct Completed {
        let audio: [Float]
        let text: String
    }

    private var completed: [Completed] = []

    public init() {}

    /// FluidAudio 0.9.1 switches to an overlapping token merge above 15 s.
    /// Aim for a quiet 120 ms between 9 and 15 s. If there is no clear
    /// pause, let the decoder handle the unbroken speech as before.
    static func ranges(_ audio: [Float]) -> [Range<Int>] {
        let second = 16_000
        let frame = 320
        var start = 0
        var sections: [Range<Int>] = []
        while audio.count - start > 16 * second {
            var power: [Float] = []
            power.reserveCapacity(750)
            for base in stride(from: start, to: start + 15 * second, by: frame) {
                var sum: Float = 0
                for i in base..<(base + frame) { sum += audio[i] * audio[i] }
                power.append(sum / Float(frame))
            }
            let peak = power.max() ?? 0
            let limit = min(0.006 * 0.006, peak * 0.04 * 0.04)
            var cut: Int?
            var best = Float.infinity
            for mid in 450...747 {
                let loudest = power[(mid - 3)..<(mid + 3)].max()!
                guard loudest < limit else { continue }
                // Prefer longer sections when the pauses are similarly quiet.
                let cost = loudest + Float(747 - mid) * limit / 1500
                if cost < best { best = cost; cut = start + mid * frame }
            }
            guard let cut else { break }
            sections.append(start..<cut)
            start = cut
        }
        sections.append(start..<audio.count)
        return sections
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
            if !last, index < completed.count, completed[index].audio == piece {
                text = completed[index].text
            } else {
                completed.removeLast(max(0, completed.count - index))
                text = try await decode(AudioPadding.padded(piece))
                try Task.checkCancellation()
                if !last, index == completed.count, !text.isEmpty {
                    completed.append(Completed(audio: piece, text: text))
                }
            }
            if !text.isEmpty { words.append(text) }
        }
        return words.joined(separator: " ")
    }
}
