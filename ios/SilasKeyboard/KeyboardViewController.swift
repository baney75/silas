// The Silas Keyboard. The centered voice key asks the Silas app to
// listen: the first tap opens Silas by URL, which starts a session that keeps the microphone armed
// while the person is back in their app; later taps send start and stop through the App Group.
// The finished text comes back through the App Group and is typed with `textDocumentProxy`.
// The pasteboard is never touched. Needs Allow Full Access to share the App Group container.

import SilasCore
import UIKit

enum Palette {
    static let letter = UIColor(rgb: 0x303034)
    static let bg = UIColor(rgb: 0x0A0A0B)
    static let key = UIColor(rgb: 0x18181B)
    static let keyDown = UIColor(rgb: 0x1F1F23)
    static let line = UIColor(rgb: 0x34333A)
    static let text = UIColor(rgb: 0xF3EEE4)
    static let text2 = UIColor(rgb: 0xBDB6A8)
    static let text3 = UIColor(rgb: 0x8E877A)
    static let gold = UIColor(rgb: 0xD6AE45)
    static let goldHi = UIColor(rgb: 0xF2D58A)
    static let red = UIColor(rgb: 0xEC7D65)
}

private extension UIColor {
    convenience init(rgb: UInt32) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255, green: CGFloat((rgb >> 8) & 0xFF) / 255,
            blue: CGFloat(rgb & 0xFF) / 255, alpha: 1)
    }
}

/// Keep tracking outside the key so reversing a slide cannot also type a space.
private final class SpaceKey: UIButton {
    weak var keyboard: UIView?
    var currentDocument: (() -> UUID?)?
    var typeSpace: (() -> Void)?
    var moveCursor: ((Int) -> Void)?
    private var slide = SpaceSlide()
    private var origin: CGFloat = 0

    func begin(at x: CGFloat) {
        guard let document = currentDocument?() else { resetSlide(); return }
        origin = x
        slide.begin(document: document)
    }

    func observeDocument() {
        slide.observeDocument(currentDocument?())
    }

    func move(to x: CGFloat, insideKeyboard: Bool = true) {
        observeDocument()
        let delta = slide.move(to: x - origin, insideKeyboard: insideKeyboard)
        if delta != 0 { moveCursor?(delta) }
    }

    func finish(at x: CGFloat, inside: Bool) {
        move(to: x)
        if slide.end() && inside { typeSpace?() }
    }

    func resetSlide() {
        slide.cancel()
    }

    override func beginTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        guard super.beginTracking(touch, with: event) else { return false }
        begin(at: touch.location(in: superview).x)
        return true
    }

    private func insideKeyboard(_ touch: UITouch) -> Bool {
        guard let keyboard else { return false }
        return keyboard.bounds.contains(touch.location(in: keyboard))
    }

    override func continueTracking(_ touch: UITouch, with event: UIEvent?) -> Bool {
        _ = super.continueTracking(touch, with: event)
        move(to: touch.location(in: superview).x, insideKeyboard: insideKeyboard(touch))
        return true
    }

    override func endTracking(_ touch: UITouch?, with event: UIEvent?) {
        super.endTracking(touch, with: event)
        guard let touch, insideKeyboard(touch) else { resetSlide(); return }
        finish(at: touch.location(in: superview).x, inside: bounds.contains(touch.location(in: self)))
    }

    override func cancelTracking(with event: UIEvent?) {
        resetSlide()
        super.cancelTracking(with: event)
    }

    override func accessibilityActivate() -> Bool {
        typeSpace?()
        return true
    }

    override func accessibilityIncrement() { moveCursor?(1) }
    override func accessibilityDecrement() { moveCursor?(-1) }
}

final class KeyboardViewController: UIInputViewController {
    private var handoff: Handoff? { hasFullAccess ? Handoff() : nil }
    private var launch = Handoff.Launch.idle
    private var phase: Handoff.Phase = .off
    private var observer: DarwinNotify.Observer?
    private var refreshTimer: Timer?
    private var deleteTimer: Timer?
    /// The last character this keyboard typed, while the cursor hasn't moved since.
    private var typedTail: Character?

    private let typing = TypingKeys()
    private let mode = UIButton(type: .system)
    private var prefersVoice: Bool?
    private var deleteDocument: UUID?
    private let status = UILabel()
    private let mic = UIButton(type: .custom)
    private let cancel = UIButton(type: .system)
    private let last = UIButton(type: .system)
    private let globe = UIButton(type: .system)
    private let space = SpaceKey(type: .system)
    private let delete = UIButton(type: .system)
    private let ret = UIButton(type: .system)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Palette.bg
        build()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (keyboard: KeyboardViewController, _) in
            keyboard.updateTitles()
            keyboard.refresh()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        observer = DarwinNotify.Observer(Handoff.changed) { [weak self] in self?.refresh() }
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        launch = .idle
        observer = nil
        refreshTimer?.invalidate()
        refreshTimer = nil
        space.resetSlide()
        presses.removeAll()
        typing.reset()
        typedTail = nil
        stopDeleteRepeat()
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        globe.isHidden = !needsInputModeSwitchKey
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let compact = view.bounds.height < 244
        let live = phase == .listening || phase == .writing || presses[cancel] != nil
        let speech = (prefersVoice ?? compact) || (compact && live)
        let lettersOnly = compact && !speech
        let w = min(760, view.bounds.width - 8)
        let h = view.bounds.height
        let bar = speech ? h - 54 : lettersOnly ? 0 : min(100, max(44, h - 176))
        let keyHeight = speech ? min(60, max(44, bar - 64)) : 44.0
        let center = view.bounds.midX
        let y = speech ? (bar - keyHeight + 50) / 2 : max(0, bar - keyHeight)
        status.isHidden = lettersOnly || y < 22
        status.frame = CGRect(x: 6, y: 0, width: view.bounds.width - 12, height: y)
        status.numberOfLines = y < 48 ? 1 : 2
        status.text = y < 48 ? brief : detail
        mic.isHidden = lettersOnly
        mic.frame = CGRect(x: center - 70, y: y, width: 140, height: keyHeight)
        mic.layer.cornerRadius = keyHeight / 2
        let left = CGRect(x: center - 152, y: y + (keyHeight - 44) / 2, width: 76, height: 44)
        let right = left.offsetBy(dx: 228, dy: 0)
        last.frame = left
        last.isHidden = !replayAvailable || live || lettersOnly
        cancel.frame = right
        mode.frame = right
        mode.isHidden = !cancel.isHidden || lettersOnly || (compact && phase == .writing)
        if speech != showingVoice {
            space.resetSlide()
            stopDeleteRepeat()
            showingVoice = speech
            style(mode, symbol: speech ? nil : "keyboard.chevron.compact.down", title: speech ? "ABC" : nil,
                  label: speech ? "Show letters" : "Show voice controls and help", id: "silas.kb.mode")
        }
        typing.voiceOnly = speech
        typing.compact = compact
        typing.frame = CGRect(x: center - w / 2, y: speech ? h - 50 : bar, width: w, height: speech ? 46 : h - bar)
        typing.setNeedsLayout()
    }

    // MARK: State

    /// Read the session and type the text waiting for this field: only the answer to a dictation
    /// started here. Text for another field waits for "type last again".
    private func refresh() {
        space.observeDocument()
        updateReturn()
        let link = handoff
        if presses[cancel] == nil, let pending = link?.takePending(for: textDocumentProxy.documentIdentifier) {
            type(pending.text)
        }
        let session = link?.session()
        phase = session?.phase ?? .off
        launch.refresh(phase: phase, connected: link != nil)
        render(connected: link != nil, preview: session?.preview, canReplay: link?.last?.text.isEmpty == false)
    }

    private var replayAvailable = false
    private var showingVoice: Bool?
    private var detail: String?
    private var brief: String?

    private func render(connected: Bool, preview: String?, canReplay: Bool) {
        let symbol: String
        let title: String
        let label: String
        status.textColor = Palette.text
        status.accessibilityLabel = nil
        let opening: Bool
        if case .opening = launch { opening = true } else { opening = false }
        mic.isEnabled = connected && phase != .writing && !opening
        mic.backgroundColor = phase == .listening ? Palette.gold : Palette.key
        mic.tintColor = phase == .listening ? Palette.bg : mic.isEnabled ? Palette.gold : Palette.text2
        mic.layer.borderColor = (mic.isEnabled ? Palette.gold.withAlphaComponent(0.65) : Palette.line).cgColor
        switch phase {
        case .listening:
            status.text = preview ?? "Listening… tap to write"
            title = "Stop"
            symbol = "stop.fill"
            label = "Stop and write"
        case .writing:
            status.text = "Writing…"
            title = "Writing"
            symbol = "hourglass"
            label = "Writing"
        case .armed:
            status.text = "Tap to speak"
            title = "Dictate"
            symbol = "waveform"
            label = "Dictate"
        case .off where !connected:
            if hasFullAccess {
                status.text = "In Silas, open Settings.\nCheck Silas Keyboard setup."
                status.accessibilityLabel = "No shared folder. In Silas, open Settings and check Silas Keyboard."
                title = "Setup issue"
            } else {
                status.text = "Settings › General › Keyboard ›\nKeyboards › Silas › Full Access"
                status.accessibilityLabel = "In Settings, General, Keyboard, Keyboards, Silas, turn on Allow Full Access."
                title = "Voice off"
            }
            symbol = "lock.fill"
            label = "Dictation unavailable"
        case .off:
            switch launch {
            case .idle: status.text = "Speak in Silas, then\nreturn to this field."
            case .opening: status.text = "Opening Silas…"
            case .failed: status.text = canReplay ? "Return here after dictation.\nReplay inserts your last result." : "Retry or open Silas manually.\nReturn here after dictation."
            }
            title = opening ? "Opening" : launch == .failed ? "Try again" : "Open Silas"
            symbol = opening ? "hourglass" : "arrow.up.forward.app.fill"
            label = opening ? "Opening Silas" : launch == .failed ? "Try again to open Silas" : "Open Silas to dictate"
        }
        var key = UIButton.Configuration.plain()
        key.baseForegroundColor = mic.tintColor
        key.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .semibold))
        key.imagePadding = 6
        key.contentInsets = NSDirectionalEdgeInsets(top: 2, leading: 4, bottom: 2, trailing: 4)
        var name = AttributedString(title)
        name.font = UIFontMetrics(forTextStyle: .callout).scaledFont(
            for: .systemFont(ofSize: 16, weight: .semibold), maximumPointSize: 18, compatibleWith: traitCollection)
        if !mic.isEnabled {
            name.foregroundColor = Palette.text2
            key.imageColorTransformer = UIConfigurationColorTransformer { _ in Palette.text2 }
        }
        key.attributedTitle = name
        mic.configuration = key
        mic.accessibilityLabel = label
        mic.accessibilityValue = phase.rawValue
        cancel.isHidden = phase != .listening && presses[cancel] == nil
        last.isHidden = !canReplay || phase == .listening || phase == .writing
        replayAvailable = canReplay
        detail = status.text
        if !connected {
            brief = hasFullAccess ? "Check Silas Keyboard in Silas" : "Allow Full Access for voice"
        } else if phase == .off && !opening {
            brief = launch == .failed ? "Retry or open Silas manually" : canReplay ? "Replay inserts your last text" : "Return here after dictation"
        } else {
            brief = detail
        }
        view.setNeedsLayout()
    }

    // MARK: Keys

    // Keep a finger that is already down from acting on the next recording.
    private var presses: [UIButton: Handoff.Press] = [:]

    @objc private func rememberPress(_ key: UIButton) {
        guard hasFullAccess else { return }
        presses[key] = handoff?.press(phase: phase)
    }

    @objc private func forgetPress(_ key: UIButton) { presses[key] = nil }

    @objc private func micTapped() {
        guard let handoff else { refresh(); return }
        let down = presses.removeValue(forKey: mic) ?? handoff.press(phase: phase)
        guard down.phase == handoff.session().phase else { refresh(); return }
        switch down.phase {
        case .off:
            // The URL starts the dictation. Wait at most one heartbeat timeout for contact.
            handoff.send(.start, document: textDocumentProxy.documentIdentifier, notify: false)
            launch = .opening(until: Date().addingTimeInterval(Handoff.staleAfter))
            if !openContainingApp(Handoff.dictateURL) { launch = .failed }
            refresh()
        case .armed:
            handoff.send(.start, document: textDocumentProxy.documentIdentifier)
        case .listening:
            handoff.send(.stop, matching: down.dictation, document: textDocumentProxy.documentIdentifier)
        case .writing:
            break
        }
    }

    @objc private func cancelTapped() {
        let down = presses.removeValue(forKey: cancel)
        guard hasFullAccess else { return }
        handoff?.cancel(down, displayed: phase)
        refresh()
    }

    @objc private func lastTapped() {
        guard let text = handoff?.last?.text, !text.isEmpty else { return }
        type(text)
    }

    @objc private func toggleLayout() {
        stopDeleteRepeat()
        if typing.voiceOnly { typing.showLetters() }
        prefersVoice = !typing.voiceOnly
        view.setNeedsLayout()
    }

    private var displayedReturn: UIReturnKeyType?

    private func updateReturn() {
        let kind = textDocumentProxy.returnKeyType ?? .default
        guard displayedReturn != kind else { return }
        displayedReturn = kind
        let name: String
        var image: String?
        switch kind {
        case .go: name = "Go"
        case .search, .google, .yahoo: name = "Search"; image = "magnifyingglass"
        case .send: name = "Send"
        case .done: name = "Done"
        case .next: name = "Next"
        case .join: name = "Join"
        case .route: name = "Route"; image = "arrow.triangle.turn.up.right.diamond"
        case .emergencyCall: name = "Emergency call"; image = "phone.fill"
        case .continue: name = "Continue"; image = "arrow.right"
        default: name = "Return"; image = "return"
        }
        style(ret, symbol: image, title: image == nil ? name : nil, label: name, id: "silas.kb.return")
        ret.titleLabel?.adjustsFontSizeToFitWidth = true
        ret.titleLabel?.minimumScaleFactor = 0.74
        ret.titleLabel?.numberOfLines = 1
    }

    private func spaceTapped() {
        typing.spaceTyped()
        textDocumentProxy.insertText(" ")
        typedTail = " "
    }

    @objc private func returnTapped() {
        textDocumentProxy.insertText("\n")
        typedTail = "\n"
    }

    @objc private func deleteDown() {
        stopDeleteRepeat()
        deleteDocument = textDocumentProxy.documentIdentifier
        deleteOne()
        deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.45, repeats: false) { [weak self] _ in
            self?.deleteTimer = Timer.scheduledTimer(withTimeInterval: 0.08, repeats: true) { [weak self] _ in
                self?.deleteOne()
            }
        }
    }

    private func deleteOne() {
        guard deleteDocument == textDocumentProxy.documentIdentifier else { stopDeleteRepeat(); return }
        textDocumentProxy.deleteBackward()
        typedTail = nil
    }

    @objc private func deleteUp() { stopDeleteRepeat() }

    private func stopDeleteRepeat() {
        deleteTimer?.invalidate()
        deleteTimer = nil
        deleteDocument = nil
    }

    /// Type text, with a space before it when it follows a word.
    private func type(_ text: String) {
        guard !text.isEmpty else { return }
        var out = text
        if let before = characterBeforeCursor(), !before.isWhitespace,
            let first = out.first, !first.isPunctuation
        {
            out = " " + out
        }
        textDocumentProxy.insertText(out)
        typedTail = out.last
    }

    /// The host's context lags behind our own inserts (it can still read empty a second after),
    /// so fall back to the last character this keyboard typed until the cursor moves.
    private func characterBeforeCursor() -> Character? {
        if let context = textDocumentProxy.documentContextBeforeInput, let last = context.last {
            return last
        }
        return typedTail
    }

    override func textDidChange(_ textInput: UITextInput?) {
        super.textDidChange(textInput)
        space.observeDocument()
        updateReturn()
    }

    override func selectionDidChange(_ textInput: UITextInput?) {
        super.selectionDidChange(textInput)
        space.observeDocument()
        typedTail = nil
    }

    /// Keyboards can't call `UIApplication.open`; the app object in the responder chain can.
    /// This is how keyboards that dictate through their app (Wispr Flow, Aqua) open it.
    private func openContainingApp(_ url: URL) -> Bool {
        let selector = sel_registerName("openURL:options:completionHandler:")
        var responder: UIResponder? = self
        while let r = responder {
            if r.responds(to: selector), let imp = r.method(for: selector) {
                typealias Open = @convention(c) (AnyObject, Selector, NSURL, NSDictionary, AnyObject?) -> Void
                unsafeBitCast(imp, to: Open.self)(r, selector, url as NSURL, NSDictionary(), nil)
                return true
            }
            responder = r.next
        }
        return false
    }

    // MARK: Layout

    private func build() {
        let height = view.heightAnchor.constraint(equalToConstant: 288)
        height.priority = .defaultHigh
        height.isActive = true

        status.font = UIFontMetrics(forTextStyle: .body).scaledFont(
            for: .systemFont(ofSize: 16, weight: .medium), maximumPointSize: 20, compatibleWith: traitCollection)
        status.adjustsFontForContentSizeCategory = true
        status.numberOfLines = 2
        status.textAlignment = .center
        status.lineBreakMode = .byTruncatingHead
        status.accessibilityIdentifier = "silas.kb.status"

        mic.layer.borderWidth = 2
        mic.clipsToBounds = true
        mic.accessibilityIdentifier = "silas.kb.mic"
        for key in [mic, cancel] {
            key.addTarget(self, action: #selector(rememberPress), for: .touchDown)
            key.addTarget(self, action: #selector(forgetPress), for: [.touchCancel, .touchUpOutside])
        }
        mic.addTarget(self, action: #selector(micTapped), for: .touchUpInside)

        updateTitles()
        cancel.addTarget(self, action: #selector(cancelTapped), for: .touchUpInside)
        last.addTarget(self, action: #selector(lastTapped), for: .touchUpInside)
        style(globe, symbol: "globe", label: "Next keyboard", id: "silas.kb.globe")
        globe.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)
        space.keyboard = view
        space.currentDocument = { [weak self] in self?.textDocumentProxy.documentIdentifier }
        space.typeSpace = { [weak self] in self?.spaceTapped() }
        space.moveCursor = { [weak self] delta in
            self?.typedTail = nil
            self?.textDocumentProxy.adjustTextPosition(byCharacterOffset: delta)
        }
        space.accessibilityTraits.insert(.adjustable)
        space.accessibilityHint = "Swipe up or down to move the cursor. Double tap for a space."
        style(delete, symbol: "delete.left", label: "Delete", id: "silas.kb.delete")
        delete.addTarget(self, action: #selector(deleteDown), for: .touchDown)
        delete.addTarget(self, action: #selector(deleteUp), for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
        updateReturn()
        ret.addTarget(self, action: #selector(returnTapped), for: .touchUpInside)

        typing.install(globe: globe, space: space, delete: delete, enter: ret)
        typing.insert = { [weak self] text in
            self?.textDocumentProxy.insertText(text)
            self?.typedTail = text.last
        }
        typing.showVoice = { [weak self] in self?.toggleLayout() }
        mode.addTarget(self, action: #selector(toggleLayout), for: .touchUpInside)
        for v in [status, last, mic, cancel, mode, typing] { view.addSubview(v) }
        render(connected: false, preview: nil, canReplay: false)
    }

    private func updateTitles() {
        style(cancel, title: "Cancel", label: "Cancel", id: "silas.kb.cancel")
        style(last, title: "Replay", label: "Replay last dictation", id: "silas.kb.last")
        style(space, title: "space", label: "Space", id: "silas.kb.space")
    }

    private func style(_ b: UIButton, symbol: String? = nil, title: String? = nil, label: String, id: String) {
        var config = UIButton.Configuration.filled()
        config.baseBackgroundColor = Palette.key
        config.baseForegroundColor = Palette.text
        config.cornerStyle = .fixed
        config.background.cornerRadius = 7
        config.background.backgroundInsets = .init(top: 3, leading: 2, bottom: 3, trailing: 2)
        config.contentInsets = .zero
        if let symbol {
            config.image = UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .medium))
        }
        if let title {
            var t = AttributedString(title)
            t.font = UIFontMetrics(forTextStyle: .callout).scaledFont(
                for: .systemFont(ofSize: 16), maximumPointSize: b === ret ? 16 : 19, compatibleWith: traitCollection)
            config.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4)
            config.attributedTitle = t
        }
        b.configuration = config
        b.accessibilityLabel = label
        b.accessibilityIdentifier = id
    }
}
