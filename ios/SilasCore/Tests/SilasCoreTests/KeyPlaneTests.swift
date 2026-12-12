import XCTest
@testable import SilasCore

final class KeyPlaneTests: XCTestCase {
    func testCorrectWithoutChangingKeyboards() {
        var keys = KeyPlane()
        var field = "Meet at noom"
        field.removeLast()
        field += keys.take("n")
        field += keys.take(".")
        XCTAssertEqual(field, "Meet at noon.")
    }

    func testABCShowsLettersFromEitherOtherPage() {
        for symbols in [false, true] {
            var keys = KeyPlane()
            keys.toggleNumbers()
            if symbols { keys.shift(at: 1) }
            keys.showLetters()
            XCTAssertEqual(keys.rows.first, "qwertyuiop")
        }
    }

    func testHeldLetterCannotInsertReplacementNumber() {
        var keys = KeyPlane()
        let held = keys.page
        keys.toggleNumbers()
        XCTAssertNil(keys.take("1", pressedOn: held))
        XCTAssertEqual(keys.take("1", pressedOn: .numbers), "1")
    }

    func testShiftAndLock() {
        var keys = KeyPlane()
        keys.shift(at: 1)
        XCTAssertEqual(keys.take("s"), "S")
        XCTAssertEqual(keys.take("i"), "i")
        keys.shift(at: 2)
        keys.shift(at: 2.2)
        XCTAssertEqual(keys.take("u") + keys.take("s"), "US")
        keys.shift(at: 3)
        XCTAssertEqual(keys.take("a"), "a")
    }

    func testNumberAndSymbolRows() {
        var keys = KeyPlane()
        XCTAssertEqual(keys.rows.joined(), "qwertyuiopasdfghjklzxcvbnm")
        keys.toggleNumbers()
        XCTAssertEqual(keys.rows[0], "1234567890")
        XCTAssertEqual(keys.take("5"), "5")
        keys.shift(at: 1)
        XCTAssertTrue(keys.rows.joined().contains("%"))
        keys.toggleNumbers()
        XCTAssertEqual(keys.rows.first, "qwertyuiop")
    }
}
