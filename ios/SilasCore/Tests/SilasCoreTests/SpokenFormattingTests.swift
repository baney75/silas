import XCTest
@testable import SilasCore

final class SpokenFormattingTests: XCTestCase {
    func testDictationExamples() {
        for (source, expected) in [
            ("Hey comma, are we still on? question Mark. I can do 12:30, period.", "Hey, are we still on? I can do 12:30."),
            ("Did you get a chance to look at the budget question mark? Can we talk question mark?", "Did you get a chance to look at the budget? Can we talk?"),
            ("Dear Jo, New Paragraph. Thank you, period. New paragraph. Best regards, comma. New line. Maria.", "Dear Jo,\n\nThank you.\n\nBest regards,\nMaria."),
            ("Grocery list colon New line eggs New line oat milk", "Grocery list:\neggs\noat milk"),
            ("Congratulations exclamation point. We did it exclamation mark", "Congratulations! We did it!"),
            ("Café,   COMMA déjà vu period.\nMeet at 4 p.m. period.", "Café, déjà vu.\nMeet at 4 p.m."),
            ("One period two", "One. Two"),
            ("One new paragraph iOS and eBay", "One\n\niOS and eBay"),
        ] {
            XCTAssertEqual(SpokenFormatting(id: UUID(), text: source)?.result, expected, source)
        }
    }

    func testNoOfferForUnrelatedText() {
        for text in ["", "period", "Periodic tests", "Go to example.com/period.", "a new linear model", "Run --comma now", "new\nline", "Talk about “period” today."] {
            XCTAssertNil(SpokenFormatting(id: UUID(), text: text), text)
        }
    }

    func testBoundToUnchangedItemAndReversible() throws {
        var item = Dictation(raw: "hello comma", text: "Hello comma.", seconds: 1)
        let edit = try XCTUnwrap(SpokenFormatting(id: item.id, text: item.text))
        XCTAssertFalse(edit.matches(id: UUID(), text: item.text))
        XCTAssertFalse(edit.matches(id: item.id, text: item.text + " edit"))
        XCTAssertTrue(edit.matches(id: item.id, text: item.text))
        item.text = edit.result
        XCTAssertFalse(edit.matches(id: item.id, text: item.text))
        let file = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try HistoryFile.save([item], to: file)
        guard case .ok(let saved) = HistoryFile.load(from: file) else { return XCTFail("load") }
        XCTAssertEqual(saved.first?.raw, "hello comma")
        XCTAssertEqual(saved.first?.text, "Hello,")
        XCTAssertTrue(edit.reversed.matches(id: item.id, text: item.text))
        XCTAssertFalse(edit.reversed.matches(id: UUID(), text: item.text))
        XCTAssertEqual(edit.reversed.result, "Hello comma.")
    }
}
