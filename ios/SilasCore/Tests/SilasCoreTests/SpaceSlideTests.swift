import XCTest
@testable import SilasCore

final class SpaceSlideTests: XCTestCase {
    func testTapAndSmallDriftInsertOnce() {
        var slide = SpaceSlide()
        XCTAssertFalse(slide.end())
        for distance in [0.0, -9.9, 9.9] {
            slide.begin()
            XCTAssertEqual(slide.move(to: distance), 0)
            XCTAssertTrue(slide.end())
            XCTAssertFalse(slide.end())
        }
    }

    func testTravelAndReverseWithoutTyping() {
        var slide = SpaceSlide()
        slide.begin()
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
            slide.begin()
            XCTAssertEqual(slide.move(to: distance, insideKeyboard: false), 0)
            XCTAssertEqual(slide.move(to: 24), 0)
            XCTAssertEqual(slide.move(to: 0), 0)
            XCTAssertFalse(slide.end())
            slide.begin()
            XCTAssertTrue(slide.end())
        }
    }

    func testCancelledTouchCannotTypeOrMoveAfterward() {
        var slide = SpaceSlide()
        slide.begin()
        slide.cancel()
        XCTAssertEqual(slide.move(to: 40), 0)
        XCTAssertFalse(slide.end())
        slide.begin()
        XCTAssertTrue(slide.end())
    }
}
