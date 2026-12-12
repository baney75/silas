import Foundation

/// An optional edit to one revision of a transcript. Literal uses like "a period of time"
/// are ambiguous, so recognition never applies these rules automatically.
public struct SpokenFormatting: Identifiable {
    public let id: UUID
    public let source: String
    public let result: String

    public func matches(id: UUID?, text: String) -> Bool {
        self.id == id && source.utf8.elementsEqual(text.utf8)
    }

    public var reversed: Self { Self(id: id, source: result, result: source) }

    private init(id: UUID, source: String, result: String) {
        self.id = id
        self.source = source
        self.result = result
    }

    // Breaks can also begin a new line. Consume the recognizer's
    // punctuation after the command, but leave the following whitespace to the next match.
    private static let command = try! NSRegularExpression(
        pattern: #"(?i)(?:(?<=\S)[ \t]+|(?<=\n)[ \t]*(?=new ))(comma|period|question mark|exclamation (?:mark|point)|new (?:line|paragraph))[.,!?:]?(?=\s|$)"#)

    public init?(id: UUID, text: String) {
        let matches = Self.command.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return nil }
        var output = ""
        var start = text.startIndex
        var capitalize = false
        func append(_ slice: Substring) {
            var remaining = slice
            if output.last == "\n" {
                remaining = remaining.drop(while: { $0 == " " || $0 == "\t" })
            }
            if capitalize, let i = remaining.firstIndex(where: { !$0.isWhitespace }),
                !remaining[..<i].contains(where: \.isNewline) {
                let word = remaining[i...].prefix(while: \.isLetter)
                if word.first?.isLowercase == true && !word.contains(where: \.isUppercase) {
                    output += remaining[..<i] + remaining[i].uppercased()
                    remaining = remaining[remaining.index(after: i)...]
                }
                capitalize = false
            }
            output += remaining
        }
        for match in matches {
            guard let span = Range(match.range, in: text), let name = Range(match.range(at: 1), in: text) else { return nil }
            append(text[start..<span.lowerBound])
            start = span.upperBound
            let mark: String
            switch text[name].lowercased() {
            case "new line", "new paragraph":
                let count = text[name].lowercased() == "new line" ? 1 : 2
                let existing = output.reversed().prefix(while: \.isNewline).count
                    + text[start...].prefix(while: \.isNewline).count
                output += String(repeating: "\n", count: max(0, count - existing))
                capitalize = false
                continue
            case "comma": mark = ","
            case "period": mark = "."
            case "question mark": mark = "?"
            default: mark = "!"
            }
            let previous = output.suffix(4)
            let initialism = previous.count == 4 && previous.first?.isLetter == true
                && previous.dropFirst().first == "." && previous.dropLast().last?.isLetter == true
            if output.last == "," || output.last.map(String.init) == mark
                || (output.last == "." && !initialism && (mark == "?" || mark == "!")) {
                output.removeLast()
            }
            output += mark
            capitalize = ".!?".contains(mark)
        }
        append(text[start...])
        guard output.contains(where: { !$0.isWhitespace }) else { return nil }
        self.init(id: id, source: text, result: output)
    }
}
