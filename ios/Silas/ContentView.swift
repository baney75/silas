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
                        StatusLine(model: model)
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
                            VStack(spacing: 18) {
                                if model.canRecord {
                                    HoldButton(model: model, size: 200)
                                    Hint(model: model)
                                }
                                StatusLine(model: model)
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
        HStack(spacing: 12) {
            Image("Mark")
                .resizable()
                .frame(width: 34, height: 34)
                .accessibilityHidden(true)
            Text("Silas").font(Theme.serif(28))
                .accessibilityAddTraits(.isHeader)
            Spacer()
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
        Group {
            if model.status == .listening && model.handsFree {
                Text("Hands-free. Tap again to write.")
            } else if model.status == .listening {
                Text("Release to write")
            } else {
                Text("Hold to speak · Tap for hands-free")
            }
        }
        .font(.system(size: 15))
        .foregroundStyle(Theme.text2)
        .multilineTextAlignment(.center)
    }
}

// MARK: - Hold button

struct HoldButton: View {
    @Bindable var model: DictationModel
    var size: CGFloat = 200
    /// Resets by itself when the system cancels the touch (permission alert, call, Control Center).
    @GestureState private var pressed = false

    var body: some View {
        let listening = model.status == .listening
        ZStack {
            // Glow that follows the voice.
            Circle()
                .fill(Theme.gold.opacity(0.16))
                .frame(width: size, height: size)
                .scaleEffect(listening ? 1.08 + CGFloat(model.level) * 0.35 : 1)
                .opacity(listening ? 1 : 0)
                .animation(.easeOut(duration: 0.12), value: model.level)
            Circle()
                .fill(listening ? Theme.gold : Theme.surface2)
                .overlay(Circle().strokeBorder(listening ? Theme.goldHi : Theme.goldLine, lineWidth: 2))
                .frame(width: size, height: size)
                .shadow(color: .black.opacity(0.5), radius: 16, y: 8)
            Image(systemName: listening ? "waveform" : "mic.fill")
                .font(.system(size: size * 0.32, weight: .medium))
                .foregroundStyle(listening ? Theme.primaryFg : Theme.gold)
                .symbolEffect(.variableColor.iterative, isActive: listening)
        }
        .scaleEffect(pressed ? 0.96 : 1)
        .animation(.spring(response: 0.25, dampingFraction: 0.7), value: pressed)
        .animation(.easeInOut(duration: 0.2), value: model.status)
        .contentShape(Circle())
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
            if compact && canExport {
                // One toolbar leaves room for a complete paragraph in a short window.
                HStack(spacing: 8) {
                    formatAction
                    Spacer(minLength: 0)
                    copyButton
                    shareButton
                    obsidianButton
                }
                .labelStyle(.iconOnly)
                .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
            } else {
                HStack {
                    Text(model.status == .listening ? "LIVE" : "TRANSCRIPT")
                        .foregroundStyle(model.status == .listening ? Theme.goldHi : Theme.text3)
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
            }
            ZStack(alignment: .topLeading) {
                if live {
                    ScrollView {
                        Text(model.preview.isEmpty ? "Your words will appear here." : model.preview)
                            .font(.title3)
                            .lineSpacing(5)
                            .foregroundStyle(model.preview.isEmpty ? Theme.text3 : Theme.text2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .accessibilityIdentifier("silas.preview")
                    }
                    .defaultScrollAnchor(.bottom)
                } else {
                    if model.emptySetup && !editing {
                        Label("Type instead", systemImage: "square.and.pencil")
                            .font(.title3)
                            .dynamicTypeSize(...DynamicTypeSize.xxxLarge)
                            .foregroundStyle(Theme.text2)
                            .allowsHitTesting(false)
                    } else if model.text.isEmpty && !editing {
                        ViewThatFits(in: .vertical) {
                            VStack(spacing: 12) {
                                Image(systemName: "square.and.pencil")
                                    .font(.largeTitle)
                                    .foregroundStyle(Theme.gold)
                                    .accessibilityHidden(true)
                                Text("Tap to type")
                                    .font(.system(.title2, design: .serif, weight: .semibold))
                                Text("Edit a word to teach Silas your spelling.")
                                    .font(.body)
                                    .foregroundStyle(Theme.text2)
                            }
                            Text("Tap to type").font(.headline)
                        }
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

            if canExport && !compact {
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
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Preview").font(.headline).foregroundStyle(Theme.goldInk)
                        Text(edit.result)
                            .accessibilityIdentifier("silas.formatted")
                        Divider().padding(.vertical, 4)
                        Text("Original").font(.headline).foregroundStyle(Theme.text2)
                        Text(edit.source)
                            .foregroundStyle(Theme.text2)
                            .accessibilityIdentifier("silas.original")
                    }
                    .font(.title3)
                    .lineSpacing(5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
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
                Label("Undo", systemImage: "arrow.uturn.backward").frame(minWidth: 44, minHeight: 44)
            }
            .accessibilityIdentifier("silas.undo")
        } else if let id = model.selectedID, let edit = SpokenFormatting(id: id, text: model.text) {
            Button { preview = edit } label: {
                Label("Format", systemImage: "textformat").frame(minWidth: 44, minHeight: 44)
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
                    .sectionLabel()
                    .padding(.horizontal, 24)
                    .padding(.top, 24)
                    .padding(.bottom, 10)
            }
            if model.history.isEmpty {
                Text("Your dictations will show up here.")
                    .font(.system(size: 16))
                    .foregroundStyle(Theme.text3)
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
