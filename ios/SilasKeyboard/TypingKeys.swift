import SilasCore
import UIKit

/// A key occupies the entire cell. Only its background is inset for spacing.
final class TypingKeys: UIView {
    var insert: ((String) -> Void)?
    var showVoice: (() -> Void)?
    private var plane = KeyPlane()
    private var pressedPages: [UIButton: KeyPlane.Page] = [:]
    private let rows = [10, 10, 7].map { count in (0..<count).map { _ in UIButton(type: .custom) } }
    private let shift = UIButton(type: .custom)
    private let numbers = UIButton(type: .custom)
    private let period = UIButton(type: .custom)
    private let voice = UIButton(type: .custom)
    private var controls: [UIButton] = []
    var voiceOnly = false
    var compact = false

    func install(globe: UIButton, space: UIButton, delete: UIButton, enter: UIButton) {
        semanticContentAttribute = .forceLeftToRight
        controls = [globe, space, delete, enter]
        for b in rows.flatMap({ $0 }) + [shift, numbers, period, voice] + controls { addSubview(b) }
        for b in rows.flatMap({ $0 }) + [period] {
            b.addTarget(self, action: #selector(rememberPage), for: .touchDown)
            b.addTarget(self, action: #selector(forgetPage), for: [.touchCancel, .touchUpOutside])
            b.addTarget(self, action: #selector(tap), for: .touchUpInside)
        }
        shift.addTarget(self, action: #selector(shiftTapped), for: .touchUpInside)
        numbers.addTarget(self, action: #selector(pageTapped), for: .touchUpInside)
        voice.addAction(UIAction { [weak self] _ in self?.showVoice?() }, for: .touchUpInside)
        voice.accessibilityLabel = "Show dictation"
        style(voice, title: "Voice")
        style(period, title: ".", letter: true)
        period.accessibilityLabel = "Period"
        reset()
    }

    func reset() {
        pressedPages.removeAll()
        plane = KeyPlane()
        update()
    }

    func showLetters() {
        plane.showLetters()
        update()
    }

    @objc private func rememberPage(_ key: UIButton) { pressedPages[key] = plane.page }
    @objc private func forgetPage(_ key: UIButton) { pressedPages[key] = nil }

    func spaceTyped() {
        guard plane.page != .letters || plane.shiftState == .once else { return }
        _ = plane.take(" ")
        update()
    }

    @objc private func tap(_ key: UIButton) {
        guard let title = key.configuration?.title else { return }
        let before = plane.shiftState
        let page = plane.page
        // Accessibility activation can arrive without a preceding touch.
        let pressedOn = pressedPages.removeValue(forKey: key) ?? page
        guard let text = plane.take(title, pressedOn: pressedOn) else { return }
        insert?(text)
        if before != plane.shiftState || page != plane.page { update() }
    }

    @objc private func shiftTapped() {
        plane.shift(at: ProcessInfo.processInfo.systemUptime)
        update()
    }

    @objc private func pageTapped() {
        plane.toggleNumbers()
        update()
    }

    private func update() {
        for (row, keys) in zip(rows, plane.rows) {
            for (key, character) in zip(row, keys) {
                style(key, title: String(character), letter: true)
            }
        }
        let letters = plane.page == .letters
        let locked = plane.shiftState == .locked
        if letters {
            style(shift, image: locked ? "capslock.fill" : plane.shiftState == .once ? "shift.fill" : "shift")
            shift.accessibilityLabel = "Shift"
            shift.accessibilityValue = locked ? "Caps lock" : plane.shiftState == .once ? "On" : "Off"
            shift.accessibilityHint = "Double tap quickly for caps lock."
        } else {
            style(shift, title: plane.page == .numbers ? "#+=" : "123")
            shift.accessibilityLabel = plane.page == .numbers ? "Symbols" : "Numbers"
            shift.accessibilityValue = nil
            shift.accessibilityHint = nil
        }
        style(numbers, title: letters ? "123" : "ABC")
        numbers.accessibilityLabel = letters ? "Numbers" : "Letters"
        setNeedsLayout()
    }

    private func style(_ b: UIButton, title: String? = nil, image: String? = nil, letter: Bool = false) {
        var key = UIButton.Configuration.filled()
        key.title = title
        if let image { key.image = UIImage(systemName: image, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)) }
        let active = b == shift && plane.shiftState != .off
        key.baseForegroundColor = active ? Palette.bg : b == voice ? Palette.goldHi : Palette.text
        key.baseBackgroundColor = active ? Palette.goldHi : letter ? Palette.letter : Palette.key
        key.cornerStyle = .fixed
        key.background.cornerRadius = 6
        key.background.backgroundInsets = .init(top: 3, leading: 2, bottom: 3, trailing: 2)
        key.contentInsets = .zero
        let size: CGFloat = letter ? 22 : b == voice ? 13 : 15
        key.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attr in
            var result = attr
            result.font = .systemFont(ofSize: size, weight: letter ? .regular : .medium)
            return result
        }
        b.configuration = key
        let normal = key
        b.configurationUpdateHandler = { button in
            button.configuration?.baseBackgroundColor = button.isHighlighted ? Palette.goldHi : normal.baseBackgroundColor
            button.configuration?.baseForegroundColor = button.isHighlighted ? Palette.bg : normal.baseForegroundColor
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard controls.count == 4 else { return }
        let globe = controls[0], space = controls[1], delete = controls[2], enter = controls[3]
        let w = bounds.width, h = bounds.height / (voiceOnly ? 1 : 4)
        let unit = w / 10
        let strings = plane.rows
        for (i, row) in rows.enumerated() {
            let n = strings[i].count
            let step = i == 2 ? 7 * unit / CGFloat(n) : unit
            let inset = (w - CGFloat(n) * step) / 2
            for (j, b) in row.enumerated() {
                b.isHidden = voiceOnly || j >= n
                b.frame = CGRect(x: inset + CGFloat(j) * step, y: CGFloat(i) * h, width: step, height: h)
            }
        }
        shift.isHidden = voiceOnly
        shift.frame = CGRect(x: 0, y: 2*h, width: 1.5*unit, height: h)
        delete.frame = CGRect(x: w - 1.5*unit, y: 2*h, width: 1.5*unit, height: h)
        numbers.isHidden = voiceOnly
        period.isHidden = voiceOnly || plane.page != .letters
        voice.isHidden = voiceOnly || !compact
        let side = max(44, unit * 1.3)
        let y = bounds.height - h
        var left: CGFloat = 0
        for b in [numbers, globe, voice] where !b.isHidden {
            b.frame = CGRect(x: left, y: y, width: side, height: h)
            left += side
        }
        let end = max(54, unit * 1.65)
        enter.frame = CGRect(x: w - end, y: y, width: end, height: h)
        let punctuation = voiceOnly ? end : period.isHidden ? 0 : unit
        (voiceOnly ? delete : period).frame = CGRect(x: w - end - punctuation, y: y, width: punctuation, height: h)
        space.frame = CGRect(x: left, y: y, width: w - end - punctuation - left, height: h)
    }
}
