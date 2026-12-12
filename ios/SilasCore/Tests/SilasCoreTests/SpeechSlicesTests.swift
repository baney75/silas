import XCTest
@testable import SilasCore

final class SpeechSlicesTests: XCTestCase {
    private let second = 16_000
    private func signal(_ length: Int) -> [Float] {
        var audio = [Float](repeating: 0.2, count: length * second)
        for i in stride(from: 13 * second, to: audio.count, by: 13 * second) {
            for j in (i - 2000)..<min(i + 2000, audio.count) { audio[j] = 0.0001 }
        }
        return audio
    }

    func testRangesIncludeEverySampleAndTheLastPartialFrame() {
        let audio = signal(43) + [0.05]
        let regions = SpeechSlices.ranges(audio)
        XCTAssertEqual(regions.count, 4)
        XCTAssertTrue(regions.allSatisfy { (second...15 * second).contains($0.count) })
        XCTAssertEqual(regions.flatMap { audio[$0] }, audio)
        for r in regions.dropLast() { XCTAssertEqual(audio[r.upperBound], 0.0001) }
        for flat: Float in [0, 0.0001, 0.4] {
            let steady = [Float](repeating: flat, count: 40 * second)
            XCTAssertEqual(SpeechSlices.ranges(steady), [steady.indices])
        }
    }

    func testShortSpeechAndEmptyText() async throws {
        for count in [30, second, 15 * second] {
            let audio = Array(signal(17).prefix(count))
            var calls = 0
            let text = try await SpeechSlices().transcribe(audio) { samples in
                calls += 1
                XCTAssertEqual(samples, AudioPadding.padded(audio))
                return "Two words."
            }
            XCTAssertEqual(calls, 1)
            XCTAssertEqual(text, "Two words.")
        }
        let empty = try await SpeechSlices().transcribe(signal(43)) { _ in "" }
        XCTAssertEqual(empty, "")
    }

    func testOverlapThresholdAndQuietSpeech() {
        for n in [15 * second, 15 * second + 1, 16 * second] {
            let parts = SpeechSlices.ranges(Array(signal(16).prefix(n)))
            XCTAssertEqual(parts.count, n > 15 * second ? 2 : 1)
        }
        var audio = [Float](repeating: 0.2, count: 15 * second + 1)
        for i in 230_000..<234_000 { audio[i] = 0 }
        XCTAssertEqual(SpeechSlices.ranges(audio), [audio.indices])
        for i in second..<audio.count { audio[i] = 0.002 }
        XCTAssertEqual(SpeechSlices.ranges(audio), [audio.indices])
    }

    func testUnbrokenOpeningAndSilentResultDoNotDisableLaterReuse() async throws {
        let session = SpeechSlices()
        var audio = [Float](repeating: 0.2, count: 60 * second)
        for gap in [18, 30, 42, 54] {
            for i in (gap * second - 2000)..<(gap * second + 2000) { audio[i] = 0 }
        }
        let parts = SpeechSlices.ranges(audio)
        XCTAssertEqual(parts.count, 5)
        XCTAssertGreaterThan(parts[0].count, 17 * second)
        var calls = 0
        func decode(_ piece: [Float]) async throws -> String {
            calls += 1
            return piece.count > 17 * second ? "" : String(calls)
        }
        let first = try await session.transcribe(audio, decode: decode)
        XCTAssertEqual(first, "2 3 4 5")
        let last = try await session.transcribe(audio + [0.2], decode: decode)
        XCTAssertEqual(last, "2 3 4 7")
        XCTAssertEqual(calls, 7)
    }

    func testEarlyAndExtendedPauses() {
        for (duration, gap) in [(20, (8 * second - 2000)..<(8 * second + 2000)), (25, (11 * second)..<(14 * second))] {
            var audio = [Float](repeating: 0.2, count: duration * second)
            for i in gap { audio[i] = 0 }
            let parts = SpeechSlices.ranges(audio)
            XCTAssertEqual(parts.count, 2)
            XCTAssertTrue(gap.contains(parts[0].upperBound))
            XCTAssertTrue(parts.allSatisfy { (second...15 * second).contains($0.count) })
        }
    }

    func testSilentOpeningAllowsLaterPausesAndPreviewReuse() async throws {
        var audio = [Float](repeating: 0.2, count: 60 * second)
        for i in 0..<(16 * second) { audio[i] = 0 }
        for gap in [28, 40, 52] {
            for i in (gap * second - 2000)..<(gap * second + 2000) { audio[i] = 0 }
        }
        let session = SpeechSlices()
        var calls = 0
        func decode(_ piece: [Float]) async throws -> String {
            calls += 1
            return String(calls)
        }
        let preview = try await session.transcribe(audio, decode: decode)
        XCTAssertEqual(preview, "1 2 3 4")
        let result = try await session.transcribe(audio + [0.2], decode: decode)
        XCTAssertEqual(result, "1 2 3 5")
    }

    func testGrowingInputReusesOnlyMatchingCompleteSectionsOfOneSession() async throws {
        let live = SpeechSlices()
        let audio = signal(43)
        var calls = 0
        func count(_ samples: [Float]) async throws -> String {
            calls += 1
            return String(calls)
        }
        let preview = try await live.transcribe(Array(audio.prefix(31 * second)), decode: count)
        XCTAssertEqual(preview, "1 2 3")
        let final = try await live.transcribe(audio, decode: count)
        XCTAssertEqual(final, "1 2 4 5")
        var changed = audio
        changed[0] = 0.01
        let updated = try await live.transcribe(changed, decode: count)
        XCTAssertTrue(updated.hasPrefix("6 "))
        let before = calls
        _ = try await SpeechSlices().transcribe(audio, decode: count)
        XCTAssertEqual(calls - before, 4)
    }

    func testCancellationDuringFirstDecodeAndFailureOnSecond() async throws {
        let audio = signal(43)
        let preview = Task {
            var calls = 0
            do {
                _ = try await SpeechSlices().transcribe(audio) { _ in
                    calls += 1
                    withUnsafeCurrentTask { $0?.cancel() }
                    return "First"
                }
                XCTFail("Cancellation must stop further sections")
            } catch is CancellationError {}
            return calls
        }
        let decoded = try await preview.value
        XCTAssertEqual(decoded, 1)
        enum Failure: Error { case model }
        let session = SpeechSlices()
        var attempts = 0
        do {
            _ = try await session.transcribe(audio) { _ in
                attempts += 1
                if attempts == 2 { throw Failure.model }
                return "First"
            }
            XCTFail("A partial transcript must not be reported as a success")
        } catch Failure.model {}
        XCTAssertEqual(attempts, 2)
        let recovered = try await session.transcribe(audio) { _ in
            attempts += 1
            return String(attempts)
        }
        XCTAssertEqual(recovered, "First 3 4 5")
        var retried = [Float]()
        _ = try await SpeechSlices().transcribe(audio) { retried += $0; return "New" }
        XCTAssertEqual(retried, audio)
    }
}
