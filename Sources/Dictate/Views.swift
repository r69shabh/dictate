import SwiftUI

struct GeneralSettings: View {
    @Bindable var studio: Studio

    var body: some View {
        Form {
            Section("Keyboard shortcuts") {
                Picker("Start or stop dictation", selection: $studio.shortcut) {
                    ForEach(Shortcut.allCases) { Text($0.label).tag($0) }
                }
                .disabled(studio.busy)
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
            }.disabled(studio.busy)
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
            }.disabled(studio.busy)
            Section {
                LabeledContent("Type into other apps") {
                    if studio.trusted { Label("Enabled", systemImage: "checkmark.circle").foregroundStyle(.secondary) }
                    else { Button("Open Accessibility Settings…") { studio.requestAccess() } }
                }
                if !studio.trusted && !studio.accessHelp.isEmpty {
                    VStack(alignment: .leading, spacing: 7) {
                        Text(studio.accessHelp).foregroundStyle(.secondary)
                        Button("Show Dictate in Finder", systemImage: "folder") { studio.revealApp() }
                    }
                }
            } header: { Text("Text insertion") } footer: {
                Text("Press \(studio.shortcut.label) once or click the menu-bar microphone. Click Stop when you’re finished.")
            }
        }.formStyle(.grouped)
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
        Form {
            if !studio.message.isEmpty {
                Section { Label(studio.message, systemImage: "exclamationmark.circle").textSelection(.enabled) }
            }
            Section {
                if studio.busy {
                    Label(studio.status, systemImage: "waveform")
                    Text(studio.preview.isEmpty ? "…" : studio.preview)
                        .font(.body).textSelection(.enabled)
                } else if !studio.last.isEmpty {
                    if studio.original != studio.last && !studio.original.isEmpty {
                        Picker("Show", selection: $studio.showOriginal) {
                            Text("Final text").tag(false)
                            Text("Original").tag(true)
                        }
                    }
                    Text(studio.showOriginal ? studio.original : studio.last)
                        .font(.system(size: 14)).lineSpacing(4).textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, 5)
                    HStack {
                        Text(studio.showOriginal ? "As recognized" : studio.outputNote)
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button { studio.clearLast() } label: { Image(systemName: "trash") }
                            .accessibilityLabel("Clear transcript").help("Clear transcript")
                        Button(studio.copied ? "Copied" : "Copy", systemImage: studio.copied ? "checkmark" : "doc.on.doc") {
                            studio.copyLast(originalVersion: studio.showOriginal)
                        }
                    }
                } else {
                    Label("No dictation yet", systemImage: "text.document").foregroundStyle(.secondary)
                }
            } header: {
                HStack {
                    Text(studio.busy ? "Current dictation" : "Latest dictation")
                    Spacer()
                    if !studio.busy, !studio.last.isEmpty, let date = studio.lastFinished {
                        Text(date, style: .time).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } footer: { Text("Only the latest transcript is kept, until you quit Dictate.") }
            Section {
                HStack {
                    if studio.busy {
                        Button("Cancel") { studio.cancel() }.disabled(!studio.canCancel)
                        Spacer()
                        Button("Stop", systemImage: "stop.fill") { studio.stop() }
                            .disabled(studio.phase != .listening)
                    } else {
                        Button("Dictate Here", systemImage: "mic.fill") { studio.toggle(.practice) }
                            .disabled(studio.modelState != .ready)
                        Spacer()
                        Text(studio.shortcut.label).foregroundStyle(.secondary)
                    }
                }
                if studio.modelState != .ready {
                    Text("Check the offline model in Speech & Language.").font(.callout).foregroundStyle(.secondary)
                }
            }
        }.formStyle(.grouped)
    }
}

struct RecordingBar: View {
    @Bindable var studio: Studio
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityReduceTransparency) private var opaque
    static let size = CGSize(width: 164, height: 38)

    var body: some View {
        HStack(spacing: 10) {
            switch studio.phase {
            case .listening:
                Circle().fill(.red).frame(width: 7, height: 7).accessibilityHidden(true)
                HStack(spacing: 2) {
                    ForEach(studio.meter.indices, id: \.self) { i in
                        Capsule().fill(.primary).frame(width: 2, height: reduceMotion ? 5 : 3 + 17 * studio.meter[i])
                    }
                }.frame(width: 46, height: 21).accessibilityHidden(true)
                Divider().frame(height: 16)
                Button { studio.stop() } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(minWidth: 46, minHeight: 28).contentShape(Rectangle())
                }.help("Stop recording and finish dictation")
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
        }.buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary)
            .frame(width: Self.size.width, height: Self.size.height)
            .background { if opaque { Capsule().fill(.background) } }
            .glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .contain).accessibilityLabel(studio.status).help(studio.status)
    }
}
