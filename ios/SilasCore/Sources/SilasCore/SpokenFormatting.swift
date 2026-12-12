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

    // Only a standalone cue with a replacement can offer a restart. Check the
    // original words first so spoken punctuation cannot manufacture that cue.
    private static func restart(_ text: String) -> String? {
        guard let cue = text.range(of: "scratch that.", options: .caseInsensitive) else { return nil }
        let left = text[..<cue.lowerBound]
        let right = text[cue.upperBound...]
        guard !left.localizedCaseInsensitiveContains("scratch that"),
            !right.localizedCaseInsensitiveContains("scratch that"),
            left.last == " ", right.first == " "
        else { return nil }

        // A quoted cue can span multiple sentences. Keep quoted passages literal.
        guard text.range(of: #"["“”‘«»]|(?<!\p{L})['’]|['’](?!\p{L})"#, options: .regularExpression) == nil else { return nil }
        let before = left.dropLast()
        guard let end = before.last, ".!?".contains(end) else { return nil }
        let previous = before.dropLast()
        let boundary = previous.lastIndex { $0.isNewline || ".!?".contains($0) }
        // A title or initial can look like a sentence boundary. Never leave a
        // fragment like "We spoke to Dr." in front of the replacement.
        if let boundary, previous[boundary] == "." {
            let token = previous[..<boundary].split(whereSeparator: \.isWhitespace).last ?? ""
            guard token.count > 1, !token.contains("."), token.first?.isUppercase != true else { return nil }
        }
        let line = boundary.map { previous[previous.index(after: $0)...] } ?? previous
        if let boundary, !previous[boundary].isNewline, line.first?.isWhitespace != true { return nil }
        let sentence = line.drop(while: { $0 == " " || $0 == "\t" })
        // When the sentence itself has spoken punctuation, preview punctuation
        // alone first. Otherwise a spoken boundary could be removed with the edit.
        let range = NSRange(sentence.startIndex..<before.endIndex, in: text)
        guard command.firstMatch(in: text, range: range) == nil else { return nil }
        let replacement = right.drop(while: { $0 == " " || $0 == "\t" })
        // Include the period just before the space so the normal command
        // matcher also recognizes punctuation at the start of the replacement.
        let nextLine = right.prefix(while: { !$0.isNewline })
        let sample = "." + nextLine
        let leading = command.firstMatch(in: sample, range: NSRange(sample.startIndex..., in: sample))
        guard leading?.range.location != 1,
            sentence.first?.isUppercase == true, sentence.contains(" "),
            replacement.first?.isLetter == true
        else { return nil }
        return String(text[..<sentence.startIndex]) + replacement
    }

    public init?(id: UUID, text source: String) {
        let text = Self.restart(source) ?? source
        let matches = Self.command.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty || text != source else { return nil }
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
        self.init(id: id, source: source, result: output)
    }
}
