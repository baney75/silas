/// The English typing keys. Manual characters never use dictation's word spacing.
public struct KeyPlane {
    public enum Page { case letters, numbers, symbols }
    public enum Shift { case off, once, locked }

    public private(set) var page = Page.letters
    public private(set) var shiftState = Shift.off
    private var lastShift: Double?

    public init() {}

    public var rows: [String] {
        switch page {
        case .letters:
            let rows = ["qwertyuiop", "asdfghjkl", "zxcvbnm"]
            return shiftState == .off ? rows : rows.map { $0.uppercased() }
        case .numbers: return ["1234567890", "-/:;()$&@\"", ".,?!'"]
        case .symbols: return ["[]{}#%^*+=", "_\\|~<>€£¥•", ".,?!'"]
        }
    }

    public mutating func showLetters() {
        if page != .letters { toggleNumbers() }
    }

    public mutating func toggleNumbers() {
        page = page == .letters ? .numbers : .letters
        shiftState = .off
        lastShift = nil
    }

    public mutating func shift(at seconds: Double) {
        guard page == .letters else {
            page = page == .numbers ? .symbols : .numbers
            return
        }
        if shiftState == .once, let lastShift, (0...0.35).contains(seconds - lastShift) {
            shiftState = .locked
        } else {
            shiftState = shiftState == .off ? .once : .off
        }
        lastShift = shiftState == .once ? seconds : nil
    }

    /// A reused button can have a different character by the time the finger lifts.
    public mutating func take(_ key: String, pressedOn pageAtTouchDown: Page) -> String? {
        guard pageAtTouchDown == page else { return nil }
        return take(key)
    }

    public mutating func take(_ key: String) -> String {
        lastShift = nil
        let output = shiftState == .off ? key : key.uppercased()
        if shiftState == .once { shiftState = .off }
        if key == " " || key == "'" { page = .letters }
        return output
    }
}
