import SwiftUI

struct GeneralSettings: View {
    @Bindable var studio: Studio

    var body: some View {
        Form {
            Section("Keyboard shortcuts") {
                Picker("Hold to dictate", selection: $studio.shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.label).tag($0) }
                }
                LabeledContent("Hands-free", value: "⌃⌥⇧" + studio.shortcut.rawValue)
                if !studio.shortcutWorks { Text("Shortcut in use. Choose another combination.").foregroundStyle(.orange) }
            }
            Section("Audio input") {
                Picker("Microphone", selection: $studio.microphone) {
                    Text("System Default").tag("")
                    ForEach(studio.devices) { Text($0.name).tag($0.uid) }
                    if !studio.microphone.isEmpty && !studio.devices.contains(where: { $0.uid == studio.microphone }) {
                        Text("Disconnected microphone").tag(studio.microphone)
                    }
                }
            }
            Section("Writing") {
                Picker("Writing style", selection: $studio.clean) {
                    Text("As Dictated").tag(false)
                    Text("Proofread").tag(true)
                }.pickerStyle(.menu)
                if studio.clean {
                    Text(studio.cleanupAvailable
                         ? "Correct grammar and punctuation in the spoken language using Apple Intelligence."
                         : "Basic formatting is available. Apple Intelligence proofreading is unavailable for this Mac or language.")
                        .font(.callout).foregroundStyle(.secondary)
                }
            }
            Section {
                LabeledContent("Type into other apps") {
                    if studio.trusted { Label("Enabled", systemImage: "checkmark.circle").foregroundStyle(.secondary) }
                    else { Button("Allow Accessibility…") { studio.requestAccess() } }
                }
            } header: { Text("Text insertion") } footer: {
                Text("Hold \(studio.shortcut.label), speak when the microphone appears, then release to insert.")
            }
        }.formStyle(.grouped).disabled(studio.busy || studio.modelState == .installing)
    }
}

struct LanguageSettings: View {
    @Bindable var studio: Studio
    var body: some View {
        Form {
            Section("Recognition") {
                Picker("Recognizer", selection: $studio.choice) {
                    ForEach(EngineChoice.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("Spoken language", selection: $studio.localeID) {
                    if !studio.languages.contains(where: { $0.identifier(.bcp47) == studio.localeID }) {
                        Text(studio.languageName(Locale(identifier: studio.localeID))).tag(studio.localeID)
                    }
                    ForEach(studio.languages, id: \.identifier) { locale in
                        Text(studio.languageName(locale)).tag(locale.identifier(.bcp47))
                    }
                }
            }
            Section("On-device model") {
                LabeledContent("Model status") {
                    switch studio.modelState {
                    case .ready: Label("Installed", systemImage: "checkmark.circle").foregroundStyle(.secondary)
                    case .checking, .installing:
                        HStack { ProgressView().controlSize(.small); Text(studio.modelState == .installing ? "Downloading…" : "Checking…") }
                    case .missing: Button("Download") { studio.checkModel(install: true) }
                    case .problem: Button("Check Again") { studio.checkModel() }
                    }
                }
                if case .problem(let reason) = studio.modelState { Text(reason).font(.callout).foregroundStyle(.secondary) }
            }
        }.formStyle(.grouped).disabled(studio.busy || studio.modelState == .installing)
    }
}

struct DictionarySettings: View {
    @Bindable var studio: Studio
    var trimmed: String { studio.dictionarySpelling.trimmingCharacters(in: .whitespacesAndNewlines) }
    var body: some View {
        Form {
            Section("Add a word") {
                TextField("Preferred spelling", text: $studio.dictionarySpelling, prompt: Text("e.g. Priya"))
                TextField("Spoken form", text: $studio.dictionarySpoken, prompt: Text("Optional"))
                HStack { Spacer(); Button("Add Word") {
                    studio.vocabulary.append(.init(spelling: trimmed, spoken: studio.dictionarySpoken.trimmingCharacters(in: .whitespacesAndNewlines)))
                    studio.dictionarySpelling = ""
                    studio.dictionarySpoken = ""
                }.disabled(trimmed.isEmpty || studio.vocabulary.contains { $0.spelling.caseInsensitiveCompare(trimmed) == .orderedSame }) }
            }
            Section("Saved words") {
                if studio.vocabulary.isEmpty { Text("No words yet").foregroundStyle(.secondary) }
                ForEach(studio.vocabulary) { word in
                    LabeledContent {
                        if !word.spoken.isEmpty { Text(word.spoken).foregroundStyle(.secondary) }
                        Button { studio.vocabulary.removeAll { $0.id == word.id } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless).accessibilityLabel("Remove " + word.spelling)
                    } label: { Text(word.spelling) }
                }
            }
        }.formStyle(.grouped)
    }
}

struct TranscriptView: View {
    @Bindable var studio: Studio

    var body: some View {
        VStack(spacing: 0) {
            if !studio.message.isEmpty {
                Label(studio.message, systemImage: "exclamationmark.circle")
                    .font(.callout).foregroundStyle(.secondary)
                    .padding().frame(maxWidth: .infinity, alignment: .leading)
                Divider()
            }
            if studio.last.isEmpty && !studio.busy {
                VStack(spacing: 14) {
                    Image(systemName: "mic.fill")
                        .font(.system(size: 30, weight: .regular)).foregroundStyle(.secondary)
                        .frame(width: 56, height: 56).background(.quaternary, in: Circle())
                        .accessibilityHidden(true)
                    Text("Your last dictation").font(.title2.weight(.semibold))
                    Text("Hold \(studio.shortcut.label) to speak, or try it here.")
                        .foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Dictate Here", systemImage: "mic") { studio.toggle(.practice) }
                        .buttonStyle(.bordered).controlSize(.regular)
                        .disabled(studio.modelState != .ready)
                    if studio.modelState != .ready {
                        Text("Check the offline model in Speech & Language.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                HStack(spacing: 10) {
                    Image(systemName: studio.busy ? "waveform" : "text.document")
                        .foregroundStyle(.secondary)
                    Text(studio.busy ? studio.status : "Last dictation").font(.headline)
                    Spacer()
                    if !studio.busy, !studio.original.isEmpty, studio.original != studio.last {
                        Picker("Version", selection: $studio.showOriginal) {
                            Text("Final").tag(false)
                            Text("Original").tag(true)
                        }.pickerStyle(.segmented).labelsHidden().fixedSize()
                    }
                }.padding(.horizontal, 22).padding(.vertical, 14)
                Divider()
                ScrollView {
                    Text(studio.busy ? (studio.preview.isEmpty ? "…" : studio.preview)
                         : (studio.showOriginal ? studio.original : studio.last))
                        .font(.system(size: 16)).lineSpacing(5).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .topLeading).padding(24)
                }.frame(maxHeight: .infinity)
                HStack {
                    if studio.busy {
                        Button("Cancel") { studio.cancel() }.disabled(!studio.canCancel)
                        Spacer()
                        Button("Finish", systemImage: "stop.fill") { studio.stop() }.disabled(studio.phase != .listening)
                    } else {
                        Text(studio.showOriginal ? "As recognized" : studio.outputNote).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { studio.clearLast() } label: { Image(systemName: "trash") }.help("Clear transcript").accessibilityLabel("Clear transcript")
                        Button(studio.copied ? "Copied" : "Copy", systemImage: studio.copied ? "checkmark" : "document.on.document") {
                            studio.copyLast(originalVersion: studio.showOriginal)
                        }
                    }
                }.padding(.horizontal, 20).padding(.vertical, 10)
            }
            Divider()
            HStack {
                Label("In memory until you quit", systemImage: "lock")
                Spacer()
                if let date = studio.lastFinished, !studio.last.isEmpty && !studio.busy { Text(date, style: .time) }
            }.font(.caption).foregroundStyle(.secondary).padding(.horizontal, 18).frame(height: 31)
        }.background(Color(nsColor: .textBackgroundColor))
    }
}

struct RecordingBar: View {
    @Bindable var studio: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    static let size = CGSize(width: 142, height: 36)

    var body: some View {
        HStack(spacing: 10) {
            switch studio.phase {
            case .listening:
                Image(systemName: "mic.fill").foregroundStyle(.orange)
                HStack(spacing: 2) {
                    ForEach(studio.meter.indices, id: \.self) { i in
                        Capsule().fill(.white).frame(width: 2.5, height: reduceMotion ? 6 : 3 + 17 * studio.meter[i])
                    }
                }.frame(width: 52, height: 21).accessibilityHidden(true)
                Button { studio.stop() } label: {
                    Image(systemName: "stop.fill").font(.system(size: 8, weight: .bold))
                        .frame(width: 20, height: 20).background(.white.opacity(0.17), in: Circle())
                }.help("Finish dictation").accessibilityLabel("Finish dictation")
            case .finishing, .delivery, .preparing:
                ProgressView().controlSize(.mini)
                Text(studio.phase == .delivery ? "Inserting" : studio.phase == .preparing ? "Preparing" : "Finishing")
            case .recover:
                Button { studio.copyLast() } label: { Label(studio.copied ? "Copied" : "Copy text", systemImage: "doc.on.doc") }
                Button { studio.close() } label: { Image(systemName: "xmark.circle.fill") }.help("Dismiss")
            case .problem:
                Button { studio.showResult?(); studio.close() } label: { Label("View details", systemImage: "exclamationmark.circle") }
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                Text(studio.status)
            case .idle: Image(systemName: "waveform")
            }
        }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(.white)
            .frame(width: Self.size.width, height: Self.size.height)
            .background(Capsule().fill(Color(white: 0.105).opacity(opaque ? 1 : 0.88)))
            .glassEffect(.regular, in: .capsule)
            .overlay { Capsule().strokeBorder(.white.opacity(0.19), lineWidth: 0.75) }
            .environment(\.colorScheme, .dark)
            .accessibilityElement(children: .contain).accessibilityLabel(studio.status).help(studio.status)
    }
}
