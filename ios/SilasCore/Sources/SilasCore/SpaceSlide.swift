import Foundation

/// Movement in points from the initial touch. A drag stays a drag even
/// when the finger returns to its starting point before lifting.
public struct SpaceSlide {
    private var document: UUID?
    private var position: Int?
    public private(set) var dragged = false

    public init() {}

    public mutating func begin(document: UUID) {
        self.document = document
        position = 0
        dragged = false
    }

    /// A return to the original field must not revive a cancelled touch.
    public mutating func observeDocument(_ current: UUID?) {
        if current != document { cancel() }
    }

    public mutating func move(to distance: Double, insideKeyboard: Bool = true) -> Int {
        guard insideKeyboard else { cancel(); return 0 }
        guard let previous = position, distance.isFinite, abs(distance) < 100_000 else { return 0 }
        guard dragged || abs(distance) >= 10 else { return 0 }
        dragged = true
        let next = Int(distance / 10)
        position = next
        return next - previous
    }

    public mutating func end() -> Bool {
        defer { cancel() }
        return position != nil && !dragged
    }

    public mutating func cancel() {
        document = nil
        position = nil
        dragged = false
    }
}
