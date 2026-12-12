import XCTest
@testable import SilasCore

final class SpaceSlideTests: XCTestCase {
    func testReturningToOriginalFieldCannotReviveSpace() {
        var slide = SpaceSlide()
        let first = UUID(), second = UUID()
        slide.begin(document: first)
        slide.observeDocument(second)
        slide.observeDocument(first)
        XCTAssertFalse(slide.end())

        slide.begin(document: first)
        slide.observeDocument(first)
        XCTAssertTrue(slide.end())

        slide.begin(document: first)
        slide.observeDocument(second)
        slide.observeDocument(first)
        XCTAssertEqual(slide.move(to: 20), 0)
    }

    func testTapAndSmallDriftInsertOnce() {
        var slide = SpaceSlide()
        XCTAssertFalse(slide.end())
        for distance in [0.0, -9.9, 9.9] {
            slide.begin(document: UUID())
            XCTAssertEqual(slide.move(to: distance), 0)
            XCTAssertTrue(slide.end())
            XCTAssertFalse(slide.end())
        }
    }

    func testTravelAndReverseWithoutTyping() {
        var slide = SpaceSlide()
        slide.begin(document: UUID())
        XCTAssertEqual(slide.move(to: -12), -1)
        XCTAssertEqual(slide.move(to: -19), 0)
        XCTAssertEqual(slide.move(to: -32), -2)
        XCTAssertEqual(slide.move(to: -21), 1)
        XCTAssertEqual(slide.move(to: 0), 2)
        XCTAssertEqual(slide.move(to: 31), 3)
        XCTAssertFalse(slide.end())
    }

    func testLeavingKeyboardCancelsUntilNextTouch() {
        for distance in [0.0, 32.0] {
            var slide = SpaceSlide()
            slide.begin(document: UUID())
            XCTAssertEqual(slide.move(to: distance, insideKeyboard: false), 0)
            XCTAssertEqual(slide.move(to: 24), 0)
            XCTAssertEqual(slide.move(to: 0), 0)
            XCTAssertFalse(slide.end())
            slide.begin(document: UUID())
            XCTAssertTrue(slide.end())
        }
    }

    func testCancelledTouchCannotTypeOrMoveAfterward() {
        var slide = SpaceSlide()
        slide.begin(document: UUID())
        slide.cancel()
        XCTAssertEqual(slide.move(to: 40), 0)
        XCTAssertFalse(slide.end())
        slide.begin(document: UUID())
        XCTAssertTrue(slide.end())
    }
}
