import XCTest
@testable import SilasCore

final class SpokenFormattingTests: XCTestCase {
    func testDictationExamples() {
        for (source, expected) in [
            ("Hey comma, are we still on? question Mark. I can do 12:30, period.", "Hey, are we still on? I can do 12:30."),
            ("Did you get a chance to look at the budget question mark? Can we talk question mark?", "Did you get a chance to look at the budget? Can we talk?"),
            ("Dear Jo, New Paragraph. Thank you, period. New paragraph. Best regards, comma. New line. Maria.", "Dear Jo,\n\nThank you.\n\nBest regards,\nMaria."),
            ("Grocery list: New line eggs New line oat milk", "Grocery list:\neggs\noat milk"),
            ("Congratulations exclamation point. We did it exclamation mark", "Congratulations! We did it!"),
            ("Café,   COMMA déjà vu period.\nMeet at 4 p.m. period.", "Café, déjà vu.\nMeet at 4 p.m."),
            ("In the U.S. comma we agree", "In the U.S., we agree"),
            ("At 4 p.m. comma please", "At 4 p.m., please"),
            ("Call Maria Colon tomorrow period", "Call Maria Colon tomorrow."),
            ("Instructions period\nnpm install", "Instructions.\nnpm install"),
            ("First line.\nNew paragraph. Second line.", "First line.\n\nSecond line."),
            ("First\nNew line second", "First\nsecond"),
            ("First new line.\nSecond", "First\nSecond"),
            ("First new paragraph.\nSecond", "First\n\nSecond"),
            ("Are you coming. Question mark.", "Are you coming?"),
            ("Based in the U.S. question mark", "Based in the U.S.?"),
            ("One period two", "One. Two"),
            ("One new paragraph iOS and eBay", "One\n\niOS and eBay"),
        ] {
            XCTAssertEqual(SpokenFormatting(id: UUID(), text: source)?.result, expected, source)
        }
    }

    func testNoOfferForUnrelatedText() {
        for text in ["", "\nNew paragraph.", "period", "Periodic tests", "Go to example.com/period.", "a new linear model", "Run --comma now", "new\nline", "Talk about “period” today."] {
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
        let group = file.appendingPathExtension("keyboard")
        defer { try? FileManager.default.removeItem(at: group) }
        Handoff(directory: group).setLast(edit.source, date: item.date)
        try HistoryFile.save([item], to: file)
        guard case .ok(let saved) = HistoryFile.load(from: file) else { return XCTFail("load") }
        XCTAssertEqual(saved.first?.raw, "hello comma")
        XCTAssertEqual(saved.first?.text, "Hello,")
        XCTAssertEqual(Handoff(directory: group).last?.text, edit.source)
        XCTAssertTrue(edit.reversed.matches(id: item.id, text: item.text))
        XCTAssertFalse(edit.reversed.matches(id: UUID(), text: item.text))
        XCTAssertEqual(edit.reversed.result, "Hello comma.")
    }
}
