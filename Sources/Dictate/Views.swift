import SwiftUI

private struct TypingAccessButton: View {
    let studio: Studio

    var body: some View {
        Button(studio.askedForTypingAccess ? "Open Typing Settings…" : "Set Up Typing…") {
            studio.requestTypingAccess()
        }
    }
}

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
                Toggle("Automatically correct grammar", isOn: $studio.clean)
                    .toggleStyle(.switch)
                Text(studio.clean
                     ? (studio.cleanupAvailable
                        ? "Apple Intelligence proofreads the transcript before insertion."
                        : "Apple Intelligence proofreading is unavailable for this language or Mac. Dictate applies basic formatting where supported.")
                     : "Use the recognizer’s wording and punctuation. Your dictionary spellings still apply.")
                    .font(.callout).foregroundStyle(.secondary)
            }.disabled(studio.busy)
            Section {
                LabeledContent("Typing access") {
                    if studio.hasTypingAccess {
                        Label("Allowed", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.secondary)
                    } else {
                        if studio.hasLimitedTypingAccess { Text("Selected apps").foregroundStyle(.secondary) }
                        TypingAccessButton(studio: studio)
                    }
                }
                if studio.openedTypingSettings && !studio.hasTypingAccess {
                    LabeledContent("Already enabled in System Settings?") {
                        Button("Restart Dictate…") { studio.restartForTypingAccess() }.disabled(studio.busy)
                    }
                }
                if !studio.typingSetupError.isEmpty { Text(studio.typingSetupError) }
            } header: { Text("Insert at cursor") } footer: {
                if studio.hasTypingAccess {
                    Text("Ready to type into the focused text field.")
                } else if studio.askedForTypingAccess {
                    if #available(macOS 27.3, *) {
                        Text("Select Dictate. To enable typing across apps, choose “Control Your Entire Mac and All Apps.” If Dictate is missing, use + to select it. Return here to check access.")
                    } else {
                        Text("Turn on Dictate in Accessibility, then return here to check access.")
                    }
                } else {
                    Text("Allow Dictate to insert finished dictation into the app where you’re typing.")
                }
            }
            Section {
                Picker("Show recording as", selection: $studio.usesLiveActivity) {
                    Text("Floating Bar").tag(false)
                    Text("Live Activity").tag(true)
                }.pickerStyle(.segmented).disabled(studio.busy || !MenuActivity.supported)
            } header: { Text("Recording indicator") } footer: {
                if !MenuActivity.supported {
                    Text("Live Activities require macOS 27.3 or later and a build with the Dictate widget.")
                } else if studio.usesLiveActivity {
                    Text(studio.activityNotice.isEmpty ? "Stop from the Live Activity to copy the finished transcript." : studio.activityNotice)
                } else {
                    Text("A floating bar with a Stop button appears at the bottom of your screen.")
                }
            }
        }.formStyle(.grouped)
        .onAppear { studio.refreshTypingAccess() }
    }
}

@MainActor @Observable
final class LanguageSelection: Identifiable {
    var query = ""
    var languageID: String?

    init(current: String?) { languageID = current }
}

private struct SpokenLanguagePicker: View {
    let studio: Studio
    @Environment(\.dismiss) private var dismiss
    @Bindable var selection: LanguageSelection

    var body: some View {
        let matches = studio.languages.filter { $0.matches(selection.query) }
        VStack(alignment: .leading, spacing: 12) {
            Text("Spoken language").font(.headline)
            TextField("Search languages or regions", text: $selection.query)
                .textFieldStyle(.roundedBorder)
            List(matches, selection: $selection.languageID) { language in
                VStack(alignment: .leading, spacing: 2) {
                    Text(language.name)
                    if language.name != language.nativeName {
                        Text(language.nativeName).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tag(language.id)
            }
            .overlay { if matches.isEmpty { ContentUnavailableView.search(text: selection.query) } }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Select") {
                    guard let id = selection.languageID, matches.contains(where: { $0.id == id }) else { return }
                    studio.localeID = id
                    dismiss()
                }
                .disabled(studio.busy || !matches.contains { $0.id == selection.languageID })
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20).frame(width: 390, height: 440)
    }
}

struct LanguageSettings: View {
    @Bindable var studio: Studio
    @Bindable var navigation: SettingsNavigation
    var body: some View {
        Form {
            Section("Recognition") {
                LabeledContent("Spoken language") {
                    Button {
                        navigation.languagePicker = LanguageSelection(current: studio.selectedLanguage?.id)
                    } label: {
                        Text(studio.languageName(Locale(identifier: studio.localeID)) + "…")
                    }
                    .disabled(studio.languages.isEmpty)
                    .accessibilityHint("Choose a language or region for dictation")
                }
                if let language = studio.selectedLanguage, language.engines.count == 1 {
                    LabeledContent("Recognizer", value: language.recognizer(preferring: studio.choice).rawValue)
                } else {
                    Picker("Recognizer", selection: $studio.choice) {
                        ForEach(EngineChoice.allCases) { Text($0.rawValue).tag($0) }
                    }
                }
            }
            Section("On-device model") {
                if let locale = studio.modelLocale, locale.identifier(.bcp47) != studio.localeID {
                    LabeledContent("Recognition language", value: studio.languageName(locale))
                }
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
        .sheet(item: $navigation.languagePicker) { selection in
            SpokenLanguagePicker(studio: studio, selection: selection)
        }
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
                Section {
                    Label(studio.message, systemImage: "exclamationmark.circle").textSelection(.enabled)
                    if studio.insertionNeedsTypingAccess {
                        TypingAccessButton(studio: studio)
                    }
                }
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
            } footer: { Text("Dictate keeps the latest transcript until you quit. Copied text stays on the clipboard until replaced.") }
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
    static let size = CGSize(width: 240, height: 46)

    var body: some View {
        HStack(spacing: 10) {
            switch studio.phase {
            case .listening:
                Circle().fill(.red).frame(width: 7, height: 7).accessibilityHidden(true)
                RecordingWaveform(samples: studio.meter, reduceMotion: reduceMotion)
                    .frame(maxWidth: .infinity).frame(height: 22)
                Divider().frame(height: 16)
                Button { studio.stop() } label: {
                    Label("Stop", systemImage: "stop.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .fixedSize().padding(.horizontal, 3).frame(minHeight: 28).contentShape(Rectangle())
                }.help("Stop recording and finish dictation")
            case .finishing, .preparing:
                ProgressView().controlSize(.mini)
                Text(studio.phase == .preparing ? "Preparing" : "Finishing")
            case .recover:
                Text(studio.last).lineLimit(1).truncationMode(.tail)
                Button { studio.copyLast() } label: {
                    Image(systemName: studio.copied ? "checkmark" : "doc.on.doc")
                }.accessibilityLabel(studio.copied ? "Copied" : "Copy text")
                Button { studio.close() } label: { Image(systemName: "xmark.circle.fill") }.help("Dismiss")
            case .problem:
                Button { studio.showResult?(); studio.close() } label: {
                    Label(studio.message, systemImage: "exclamationmark.circle")
                        .lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                }.help("Open error details in Transcript")
                Button { studio.close() } label: { Image(systemName: "xmark.circle.fill") }
                    .accessibilityLabel("Dismiss").help("Dismiss")
            case .done:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.mint)
                Button { studio.showResult?() } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(studio.status).font(.caption2).foregroundStyle(.secondary)
                        Text(studio.last).lineLimit(1).truncationMode(.tail)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.help("Open the full transcript")
                Button { studio.copyLast() } label: { Image(systemName: studio.copied ? "checkmark" : "doc.on.doc") }
                    .accessibilityLabel(studio.copied ? "Copied" : "Copy transcript").help("Copy transcript")
            case .idle: Image(systemName: "waveform")
            }
        }.padding(.horizontal, 12).buttonStyle(.plain).font(.system(size: 12, weight: .medium)).foregroundStyle(.primary)
            .frame(width: Self.size.width, height: Self.size.height)
            .glassEffect(.regular, in: .capsule)
            .accessibilityElement(children: .contain).accessibilityLabel(studio.status).help(studio.status)
    }
}

struct RecordingWaveform: View {
    let samples: [Double]
    let reduceMotion: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Group {
            if reduceMotion {
                Image(systemName: "waveform").font(.system(size: 17, weight: .medium))
            } else {
                HStack(spacing: 0) {
                    ForEach(samples.indices, id: \.self) { index in
                        Capsule()
                            .frame(width: 2.5, height: 3 + 18 * samples[index])
                            .frame(maxWidth: .infinity)
                    }
                }
            }
        }
        .foregroundStyle(colorScheme == .dark
                         ? Color(red: 1, green: 0.36, blue: 0.35)
                         : Color(red: 0.76, green: 0.16, blue: 0.20))
        .clipped()
        .accessibilityHidden(true)
    }
}
