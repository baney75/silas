import SilasCore
import SwiftUI

struct ContentView: View {
    @Bindable var model: DictationModel
    @Environment(\.horizontalSizeClass) private var sizeClass

    var body: some View {
        Group {
            if sizeClass == .regular {
                WideLayout(model: model)
            } else {
                PhoneLayout(model: model)
            }
        }
        .foregroundStyle(Theme.text)
        .sheet(item: $model.sheet) { sheet in
            NavigationStack {
                switch sheet {
                case .history: HistoryList(model: model, inSheet: true)
                case .dictionary: DictionaryView(model: model)
                case .settings: SettingsView(model: model, sync: model.sync)
                }
            }
            .preferredColorScheme(.dark)
            .tint(Theme.gold)
            .presentationBackground(Theme.bg)
        }
    }
}

// MARK: - Layouts

/// iPhone, and an iPad in a narrow window: transcript on top, the button at thumb height.
struct PhoneLayout: View {
    @State private var editing = false
    @Environment(\.verticalSizeClass) private var height
    @Bindable var model: DictationModel

    var body: some View {
        GeometryReader { area in
            let small = area.size.height < 710
            VStack(spacing: small ? 10 : 16) {
                let setup = model.emptySetup && !editing
                Header(model: model, showHistory: true)
                if setup { StatusLine(model: model).frame(maxHeight: .infinity) }
                TranscriptCard(model: model, compact: area.size.height < 430) { editing = $0 }
                    .frame(maxHeight: setup ? 126 : .infinity)
                if !setup && (!editing || model.status == .listening) {
                    let compact = height == .compact
                    let layout = compact ? AnyLayout(HStackLayout(spacing: 30)) : AnyLayout(VStackLayout(spacing: small ? 10 : 16))
                    layout {
                        VStack(spacing: 4) {
                            StatusLine(model: model)
                            if compact && model.canRecord { Hint(model: model) }
                        }
                        .frame(maxWidth: compact ? .infinity : nil)
                        if model.canRecord {
                            HoldButton(model: model, size: compact ? 72 : small ? 100 : 132)
                            if !compact { Hint(model: model) }
                        }
                    }
                    .frame(minHeight: model.status == .writing && !compact ? (small ? 170 : 214) : nil)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .background(Theme.bg.ignoresSafeArea())
        #if DEBUG
        .frame(height: model.shortWindow ? 320 : nil)
        #endif
    }
}

/// iPad: dictation on the left, history on the right (or below, in portrait).
struct WideLayout: View {
    @State private var editing = false
    @Bindable var model: DictationModel

    var body: some View {
        GeometryReader { geo in
            let wide = geo.size.width > geo.size.height
            ZStack {
                Theme.bg.ignoresSafeArea()
                // One layout container for both orientations keeps every child's identity, so a
                // hold in progress survives a rotation or a Stage Manager resize.
                let layout = wide
                    ? AnyLayout(HStackLayout(spacing: 0))
                    : AnyLayout(VStackLayout(spacing: 0))
                layout {
                    VStack(spacing: 24) {
                        Header(model: model, showHistory: false)
                        if !editing || model.status == .listening {
                            VStack(spacing: 0) {
                                StatusLine(model: model)
                                if model.canRecord {
                                    HoldButton(model: model, size: 200)
                                    Hint(model: model)
                                }
                            }
                            .frame(maxWidth: .infinity, maxHeight: model.emptySetup ? .infinity : nil)
                        }
                        TranscriptCard(model: model) { editing = $0 }
                            .frame(maxHeight: model.emptySetup && !editing ? 126 : .infinity)
                    }
                    .padding(.horizontal, wide ? 40 : 24)
                    .padding(.top, 24)
                    .padding(.bottom, 28)
                    Rectangle().fill(Theme.hairline.opacity(0.5))
                        .frame(width: wide ? 1 : nil, height: wide ? nil : 1)
                        .ignoresSafeArea(edges: wide ? .vertical : [])
                    HistoryList(model: model, inSheet: false)
                        .frame(
                            width: wide ? min(400, geo.size.width * 0.32) : nil,
                            height: wide ? nil : geo.size.height * 0.3
                        )
                        .background(Theme.side.ignoresSafeArea())
                }
            }
        }
    }
}

// MARK: - Header

struct Header: View {
    @Bindable var model: DictationModel
    let showHistory: Bool

    var body: some View {
        HStack(spacing: 8) {
            Image("Mark")
                .resizable()
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
            Text("Silas").font(Theme.serif(28))
                .lineLimit(1).minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            if showHistory {
                iconButton("clock.arrow.circlepath", "History") { model.sheet = .history }
            }
            iconButton("character.book.closed", "Dictionary") { model.sheet = .dictionary }
            iconButton("gearshape", "Settings") { model.sheet = .settings }
        }
    }

    private func iconButton(_ symbol: String, _ label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(Theme.text2)
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .accessibilityLabel(label)
        .accessibilityIdentifier("silas.\(label.lowercased())")
    }
}

struct Hint: View {
    @Bindable var model: DictationModel

    var body: some View {
        // Reserve the same space for each hint, even when the idle instructions wrap.
        ZStack {
            ViewThatFits(in: .horizontal) {
                Text("Hold to speak · Tap for hands-free").fixedSize()
                Text("Hold to speak\nTap for hands-free")
            }
            .opacity(model.status == .listening ? 0 : 1)
            .accessibilityHidden(model.status == .listening)
            if model.status == .listening {
                Text(model.handsFree ? "Hands-free. Tap again to write." : "Release to write")
            }
        }
        .font(.subheadline)
        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
        .foregroundStyle(Theme.text2)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
    }
}

// MARK: - Hold button

// The four facets and wave cut from brand/icon.svg, without the app tile.
private struct VoiceNib: View {
    var body: some View {
        Canvas { ctx, size in
            let scale = size.height / 636
            ctx.scaleBy(x: scale, y: scale)
            ctx.translateBy(x: -350, y: -236)
            var pen = Path()
            pen.move(to: CGPoint(x: 512, y: 872))
            pen.addCurve(to: CGPoint(x: 350, y: 470), control1: CGPoint(x: 492, y: 800), control2: CGPoint(x: 360, y: 640))
            pen.addCurve(to: CGPoint(x: 396, y: 304), control1: CGPoint(x: 346, y: 400), control2: CGPoint(x: 368, y: 340))
            pen.addLine(to: CGPoint(x: 396, y: 252))
            pen.addQuadCurve(to: CGPoint(x: 412, y: 236), control: CGPoint(x: 396, y: 236))
            pen.addLine(to: CGPoint(x: 612, y: 236))
            pen.addQuadCurve(to: CGPoint(x: 628, y: 252), control: CGPoint(x: 628, y: 236))
            pen.addLine(to: CGPoint(x: 628, y: 304))
            pen.addCurve(to: CGPoint(x: 674, y: 470), control1: CGPoint(x: 656, y: 340), control2: CGPoint(x: 678, y: 400))
            pen.addCurve(to: CGPoint(x: 512, y: 872), control1: CGPoint(x: 664, y: 640), control2: CGPoint(x: 532, y: 800))
            pen.closeSubpath()
            ctx.clip(to: pen)
            for side: CGFloat in [-1, 1] {
                let edge = 512 + side * 76
                ctx.fill(Path(CGRect(x: side < 0 ? 312 : 512, y: 200, width: 200, height: 700)),
                         with: .color(Color(hex: side < 0 ? 0xDDB451 : 0x8F6C22)))
                var face = Path()
                face.addLines([CGPoint(x: 512, y: 200), CGPoint(x: edge, y: 200),
                               CGPoint(x: edge, y: 330), CGPoint(x: 512, y: 900)])
                ctx.fill(face, with: .color(Color(hex: side < 0 ? 0xF6DE9C : 0xC49A36)))
            }
            ctx.blendMode = .destinationOut
            ctx.fill(Path(CGRect(x: 396, y: 293, width: 232, height: 14)), with: .color(.black))
            for (x, start, end): (CGFloat, CGFloat, CGFloat) in [
                (396, 436, 500), (452, 388, 548), (512, 330, 900), (572, 388, 548), (628, 436, 500)
            ] {
                var slit = Path()
                slit.move(to: CGPoint(x: x, y: start))
                slit.addLine(to: CGPoint(x: x, y: end))
                ctx.stroke(slit, with: .color(.black), style: StrokeStyle(lineWidth: 26, lineCap: .round))
            }
        }
        .aspectRatio(324 / 636, contentMode: .fit)
    }
}

// Reserve room for Cancel on both sides, even before recording starts.
private struct VoiceKey: View {
    let size: CGFloat
    let listening: Bool
    let level: CGFloat
    let reduceMotion: Bool

    private var meter: CGFloat {
        listening && !reduceMotion ? min(1, max(0, level)) : 0
    }

    var body: some View {
        GeometryReader { bounds in
            let height = min(size, bounds.size.width / 1.85)
            ZStack {
                Capsule().fill(listening ? Theme.gold : Theme.surface2)
                Capsule().strokeBorder(listening ? Theme.goldHi : Theme.gold.opacity(0.78), lineWidth: 1.5)
                HStack(spacing: height * 0.10) {
                    wave(height).scaleEffect(x: -1)
                    if listening {
                        RoundedRectangle(cornerRadius: height * 0.055, style: .continuous)
                            .fill(Theme.primaryFg)
                            .frame(width: height * 0.30, height: height * 0.30)
                    } else {
                        VoiceNib().frame(height: height * 0.65).offset(y: height * 0.022)
                    }
                    wave(height)
                }
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.10), value: meter)
        .frame(maxWidth: size * 1.94)
        .frame(height: size)
    }

    private func wave(_ height: CGFloat) -> some View {
        let peaks: [CGFloat] = [0.11, 0.28, 0.19, 0.37, 0.205, 0.085, 0.03]
        return HStack(spacing: height * 0.035) {
            ForEach(peaks.indices, id: \.self) { i in
                Capsule()
                    .fill(listening ? Theme.primaryFg : Theme.gold)
                    .opacity((listening ? 1 : 0.78) - Double(i) * 0.06)
                    .frame(width: height * 0.031,
                           height: height * max(0.031, peaks[i] * (listening ? 0.55 + meter * 1.1 : 1)))
            }
        }
    }
}

struct HoldButton: View {
    @Bindable var model: DictationModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var size: CGFloat = 200
    /// Resets by itself when the system cancels the touch (permission alert, call, Control Center).
    @GestureState private var pressed = false

    var body: some View {
        let listening = model.status == .listening
        // Keep the tablet's full 200 pt touch region around a smaller inked key.
        VoiceKey(size: min(size, 144), listening: listening,
                 level: listening && !reduceMotion ? CGFloat(model.level) : 0, reduceMotion: reduceMotion)
            .frame(height: size)
            .scaleEffect(!reduceMotion && pressed ? 0.975 : 1)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: pressed)
            .contentShape(Capsule())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .updating($pressed) { _, state, _ in state = true }
            )
            .onChange(of: pressed) { _, isDown in
                if isDown { model.press() } else { model.release() }
            }
            .onDisappear { if pressed { model.release() } }
            .accessibilityElement()
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(listening ? "Stop and write" : "Dictate")
            .accessibilityHint(listening ? "Writes the current recording." : "Starts listening. Activate again to write what you said.")
            .accessibilityIdentifier("silas.hold")
            .accessibilityAction { model.toggle() }
            .overlay(alignment: .trailing) {
                if listening {
                    Button {
                        model.cancel()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(Theme.text2)
                            .frame(width: 44, height: 44)
                            .background(Circle().fill(Theme.surface2))
                            .overlay(Circle().strokeBorder(Theme.lineStrong))
                    }
                    .offset(x: 56)
                    .accessibilityLabel("Cancel")
                    .keyboardShortcut(.escape, modifiers: [])
                }
            }
            .padding(.horizontal, 56)
    }
}

// MARK: - Status

struct StatusLine: View {
    @Bindable var model: DictationModel

    @ViewBuilder private var statusBadge: some View {
        if model.status == .ready && !model.canRecord {
            let denied = model.needsSettings
            if model.emptySetup {
                Image(systemName: denied ? "mic.slash" : "mic.fill")
                    .font(.system(size: 42)).foregroundStyle(denied ? Theme.red : Theme.gold).accessibilityHidden(true)
                Text(denied ? "Microphone is off" : "Set up dictation")
                    .font(.system(.title, design: .serif, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(denied ? Theme.red : Theme.goldInk)
                    .accessibilityIdentifier("silas.status")
                Text(denied ? "Turn on Microphone for Silas." : "Your audio stays on this device.")
                    .font(.subheadline).foregroundStyle(Theme.text2)
                    .fixedSize(horizontal: false, vertical: true)
            }
            let settings = model.emptySetup ? "Open Settings" : "Microphone off · Open Settings"
            Button(denied ? settings : "Allow microphone") { model.enableMicrophone() }
                .buttonStyle(PrimaryButton(prominent: model.emptySetup))
                .accessibilityIdentifier(denied ? "silas.settings.mic" : "silas.allow")
        } else if model.emptySetup {
            if case .error = model.status { Image(systemName: "exclamationmark.circle").font(.largeTitle).foregroundStyle(Theme.red) }
            Text(model.status.label)
                .font(.system(.title2, design: .serif, weight: .semibold))
                .accessibilityIdentifier("silas.status")
        } else {
            HStack(spacing: 10) {
                Circle().fill(dotColor).frame(width: 9, height: 9)
                Text(model.status.label)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(model.status == .ready ? Theme.ok : model.status == .listening ? Theme.gold : Theme.text)
                    .contentTransition(.numericText())
                if model.keyboardSession {
                    Text("· Keyboard")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Theme.text3)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(Capsule().fill(Theme.surface))
            .overlay(Capsule().strokeBorder(Theme.line))
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("silas.status")
        }
    }

    var body: some View {
        VStack(spacing: 8) {
            statusBadge.multilineTextAlignment(.center)

            switch model.status {
            case .loading, .writing:
                ProgressView().controlSize(.large).tint(Theme.goldHi)
            case .downloading(let p):
                VStack(spacing: 6) {
                    ProgressView(value: p > 0 ? p : nil).tint(Theme.gold).frame(maxWidth: 320)
                    Text("One download, about 480 MB. Then dictation works offline.")
                        .font(.subheadline)
                        .foregroundStyle(Theme.text2)
                        .multilineTextAlignment(.center)
                }
            case .error(let message):
                VStack(spacing: 8) {
                    Text(message).font(.subheadline).foregroundStyle(Theme.red)
                        .multilineTextAlignment(.center)
                    Button("Try again") { model.dismissError() }
                        .buttonStyle(PrimaryButton(prominent: model.emptySetup))
                }
            default:
                if model.hasFailedClip {
                    VStack(spacing: 8) {
                        Text(model.failedClipCount > 1 ? "\(model.failedClipCount) recordings couldn't be transcribed." : "A recording couldn't be transcribed.")
                            .font(.system(size: 14)).foregroundStyle(Theme.red)
                        HStack(spacing: 10) {
                            Button("Try again") { model.retryFailedClip() }
                                .buttonStyle(SecondaryButton())
                            Button("Discard", role: .destructive) { model.discardFailedClip() }
                                .buttonStyle(SecondaryButton())
                        }
                    }
                } else if let notice = model.notice {
                    Text(notice)
                        .font(.system(size: 14))
                        .foregroundStyle(Theme.text3)
                        .lineLimit(2)
                        .multilineTextAlignment(.center)
                        .animation(.default, value: model.notice)
                }
            }
            #if DEBUG
            if let result = model.selfTestResult {
                Text(result)
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.text3)
                    .accessibilityIdentifier("silas.selftest")
            }
            #endif
        }
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
    }

    private var dotColor: Color {
        switch model.status {
        case .ready: return Theme.ok
        case .listening: return Theme.red
        case .writing, .downloading, .loading: return Theme.gold
        case .error: return Theme.red
        }
    }
}

// MARK: - Transcript

struct TranscriptCard: View {
    @Bindable var model: DictationModel
    @Environment(\.openURL) private var openURL
    var compact = false
    var focusChanged: (Bool) -> Void = { _ in }
    @FocusState private var editing: Bool
    @State private var preview: SpokenFormatting?

    private var canExport: Bool {
        !live && !editing && !model.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var live: Bool { model.status == .listening || model.status == .writing }

    var body: some View {
        VStack(alignment: .leading, spacing: compact ? 4 : 12) {
            HStack {
                Text(model.status == .listening ? "LIVE" : "TRANSCRIPT")
                    .foregroundStyle(model.status == .listening ? Theme.goldHi : Theme.text2)
                    .sectionLabel()
                Spacer()
                if editing {
                    Button("Done") { editing = false }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("silas.done")
                } else if canExport {
                    formatAction.dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                }
            }
            ZStack(alignment: .topLeading) {
                if live {
                    ScrollView {
                        Text(model.preview.isEmpty ? "Your words will appear here." : model.preview)
                            .font(.title3)
                            .dynamicTypeSize(...(model.preview.isEmpty ? DynamicTypeSize.xxxLarge : .accessibility5))
                            .lineSpacing(5)
                            .foregroundStyle(model.preview.isEmpty ? Theme.text2 : Theme.text)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .accessibilityIdentifier("silas.preview")
                    }
                    .defaultScrollAnchor(model.preview.isEmpty ? .top : .bottom)
                } else {
                    if model.emptySetup && !editing {
                        Label("Type instead", systemImage: "square.and.pencil")
                            .font(.title3)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .foregroundStyle(Theme.text2)
                            .allowsHitTesting(false)
                    } else if model.text.isEmpty && !editing {
                        ViewThatFits(in: .vertical) {
                            VStack(spacing: 8) {
                                Text("Speak. Silas writes.")
                                    .font(.system(.title2, design: .serif, weight: .semibold))
                                Text("Or tap here to type.")
                                    .font(.body)
                                    .foregroundStyle(Theme.text2)
                            }
                            Text("Tap to type").font(.headline).foregroundStyle(Theme.text2)
                        }
                        .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .allowsHitTesting(false)
                    }
                    TextEditor(text: $model.text)
                        .font(.title3)
                        .lineSpacing(5)
                        .scrollContentBackground(.hidden)
                        .focused($editing)
                        .accessibilityIdentifier("silas.transcript")
                }
            }
            .frame(maxHeight: .infinity)

            if canExport {
                Divider()
                HStack(spacing: 12) {
                    copyButton
                    Spacer(minLength: 0)
                    shareButton
                    obsidianButton
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, compact ? 4 : 16)
        .card()
        .onChange(of: editing) { _, now in
            focusChanged(now)
            if !now { model.commitEdit() }
        }
        .onChange(of: model.selectedID) { preview = nil }
        .onChange(of: model.text) {
            preview = nil
        }
        .onChange(of: live) { if live { preview = nil } }
        .sheet(item: $preview) { edit in
            NavigationStack {
                ScrollView {
                    Text(edit.result)
                        .font(.title3)
                        .lineSpacing(5)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .accessibilityIdentifier("silas.formatted")
                }
                .background(Theme.bg)
                .navigationTitle("Spoken punctuation")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { preview = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Apply") {
                            model.applyFormatting(edit)
                            preview = nil
                        }
                        .accessibilityIdentifier("silas.apply")
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .tint(Theme.gold)
        }
    }

    @ViewBuilder private var formatAction: some View {
        if let undo = model.formatUndo, undo.matches(id: model.selectedID, text: model.text) {
            Button {
                model.undoFormatting()
            } label: {
                Label("Undo", systemImage: "arrow.uturn.backward").frame(minHeight: 44)
            }
            .accessibilityIdentifier("silas.undo")
        } else if let id = model.selectedID, let edit = SpokenFormatting(id: id, text: model.text) {
            Button { preview = edit } label: {
                Label("Format", systemImage: "textformat").frame(minHeight: 44)
            }
            .accessibilityIdentifier("silas.format")
            .accessibilityHint("Preview spoken punctuation and line breaks.")
        }
    }

    private var copyButton: some View {
        Button {
            model.copy()
        } label: {
            Label("Copy", systemImage: "doc.on.doc")
        }
        .buttonStyle(PrimaryButton())
    }

    private var shareButton: some View {
        ShareLink(item: model.text) {
            Label("Share", systemImage: "square.and.arrow.up")
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 21, weight: .medium))
        .frame(width: 44, height: 44)
        .simultaneousGesture(TapGesture().onEnded { model.commitEdit() })
    }

    private var obsidianButton: some View {
        Button {
            model.commitEdit()
            guard let url = model.obsidianURL else { return }
            openURL(url) { accepted in
                if !accepted { model.show("Obsidian didn't open. Is it installed?") }
            }
        } label: {
            Label("Save to Obsidian", systemImage: "square.and.arrow.down")
        }
        .labelStyle(.iconOnly)
        .font(.system(size: 21, weight: .medium))
        .frame(width: 44, height: 44)
    }
}

// MARK: - History

struct HistoryList: View {
    @Bindable var model: DictationModel
    let inSheet: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if !inSheet {
                Text("HISTORY")
                    .foregroundStyle(Theme.text2)
                    .sectionLabel()
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 10)
            }
            if model.history.isEmpty {
                Text("Your dictations will show up here.")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.text2)
                    .padding(.horizontal, 24)
                    .padding(.top, inSheet ? 16 : 0)
                Spacer()
            } else {
                List {
                    ForEach(model.history) { item in
                        HistoryRow(item: item, selected: item.id == model.selectedID)
                            .contentShape(Rectangle())
                            .onTapGesture {
                                model.select(item)
                                if inSheet { dismiss() }
                            }
                            .listRowBackground(Color.clear)
                            .listRowSeparatorTint(Theme.line)
                            .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                            .swipeActions {
                                Button(role: .destructive) {
                                    model.delete(item)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                            .accessibilityAddTraits(.isButton)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(inSheet ? Theme.bg : Color.clear)
        .navigationTitle(inSheet ? "History" : "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if inSheet {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}

struct HistoryRow: View {
    let item: Dictation
    let selected: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(item.date, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day().hour().minute())
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(selected ? Theme.goldInk : Theme.text3)
            Text(item.text)
                .font(.system(size: 16))
                .foregroundStyle(Theme.text)
                .lineLimit(3)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? Theme.goldSoft : Color.clear)
        )
    }
}
