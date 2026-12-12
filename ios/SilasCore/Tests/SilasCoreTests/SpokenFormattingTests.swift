import XCTest
@testable import SilasCore

final class SpokenFormattingTests: XCTestCase {
    func testPreviewASpokenRestartWithoutChangingTheOriginal() throws {
        for (source, result) in [
            ("Don't forget lunch. Bring two mugs. Scratch that. Bring three mugs.", "Don't forget lunch. Bring three mugs."),
            ("Keep this period Bring two mugs. Scratch that. Bring three mugs.", "Keep this. Bring two mugs. Scratch that. Bring three mugs."),
            ("Keep this question mark Bring two mugs. Scratch that. Bring three mugs.", "Keep this? Bring two mugs. Scratch that. Bring three mugs."),
            ("Call the library today. Scratch that. Call them Friday.", "Call them Friday."),
            ("Keep this. Meet on Thursday! SCRATCH THAT. Meet on Friday.", "Keep this. Meet on Friday."),
            ("Café notes.\n  Bring six mugs. Scratch that. Bring eight mugs.", "Café notes.\n  Bring eight mugs."),
            ("Buy two. Scratch that. Buy three comma please period", "Buy three, please."),
            ("Meet Monday period scratch that period Meet Tuesday period", "Meet Monday. Scratch that. Meet Tuesday."),
            ("Meet Tuesday. Scratch that. new line Meet Wednesday.", "Meet Tuesday. Scratch that.\nMeet Wednesday."),
        ] {
            let id = UUID()
            let edit = try XCTUnwrap(SpokenFormatting(id: id, text: source), source)
            XCTAssertEqual(edit.result, result, source)
            XCTAssertTrue(edit.reversed.result.utf8.elementsEqual(source.utf8))
            XCTAssertTrue(edit.matches(id: id, text: source))
            XCTAssertFalse(edit.matches(id: id, text: result))
        }
    }

    func testLeadingCommandCannotChangeAnUnrelatedSentence() {
        for token in ["comma", "period", "question mark", "exclamation point"] {
            let source = "Keep this. Bring two mugs. Scratch that. " + token + " Bring three mugs."
            let result = SpokenFormatting(id: UUID(), text: source)?.result ?? source
            XCTAssertTrue(result.hasPrefix("Keep this. Bring two mugs. Scratch that"), result)
        }
    }

    func testPunctuationAloneDoesNotReplaceTheSentence() {
        for suffix in ["period", "comma period", "question mark", "exclamation mark.", "new line", "period\nTomorrow"] {
            let source = "Bring two mugs. Scratch that. " + suffix
            let result = SpokenFormatting(id: UUID(), text: source)?.result ?? source
            XCTAssertTrue(result.hasPrefix("Bring two mugs. Scratch that"), result)
        }
    }

    func testLeaveAmbiguousRestartsAlone() {
        for source in [
            "Scratch that.", "Scratch that. Call them tomorrow.", "Call them today. Scratch that.",
            "Meet today.\nScratch that. Meet tomorrow.", "Meet today. Scratch that.\nMeet tomorrow.",
            "We can scratch that. Keep the rest.", "Watch out. Scratch that itch. Then go home.",
            "The command is “Scratch that.” Keep this.", "Please repeat. \"Scratch that.\" Press Return.",
            "Call them today. Scratch that. Call tomorrow. Scratch that. Call on Friday.",
            "We met Dr. Miller on Tuesday. Scratch that. On Wednesday.",
            "Write to J. Smith next week. Scratch that. Tomorrow.",
            "She said “Keep this. Bring two mugs. Scratch that. Bring three mugs.”",
            "She said 'Keep this. Bring two mugs. Scratch that. Bring three mugs.'",
            "Call Sen. Smith tomorrow. Scratch that. Call Jones instead.",
            "Call Cmdr. Smith tomorrow. Scratch that. Call Jones instead.",
            "Visit Example.COM today. Scratch that. Visit another site.",
            "Meet at 8 p.m. Scratch that. Meet at nine.", "Pick one. Scratch that. ...",
        ] {
            XCTAssertNil(SpokenFormatting(id: UUID(), text: source), source)
        }
    }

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
