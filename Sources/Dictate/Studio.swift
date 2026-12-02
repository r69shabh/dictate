import AppKit
import SwiftUI
import AVFoundation
import Speech
import FoundationModels
import ApplicationServices

enum Phase { case idle, preparing, listening, finishing, done, recover, problem }
enum Page: String, CaseIterable, Identifiable {
    case settings = "Dictation"
    case language = "Speech & Language"
    case dictionary = "Dictionary"
    case transcript = "Transcript"

    var id: Self { self }

    var searchTerms: String {
        switch self {
        case .settings: "microphone input audio keyboard shortcuts hands-free paste clipboard writing style grammar proofread insertion permissions access live activities notifications dynamic island menu bar"
        case .language: "recognizer offline model download spoken language locale"
        case .dictionary: "vocabulary preferred spelling spoken forms names words"
        case .transcript: "last result copy clear practice original transcription"
        }
    }
}
enum Destination { case external, practice }
enum ModelState: Equatable { case checking, ready, missing, installing, problem(String) }

@MainActor @Observable
final class Studio {
    var languages: [Locale] = []
    var original = ""
    var outputNote = ""
    var phase: Phase = .idle
    var modelState: ModelState = .checking
    var preview = ""
    var last = ""
    var dictionarySpelling = ""
    var dictionarySpoken = ""
    var message = ""
    var meter = Array(repeating: 0.0, count: 12)
    var showOriginal = false { didSet { copied = false } }
    var lastFinished: Date?
    var shortcutWorks = true
    var copied = false
    var devices = AudioDevice.inputs()
    var localeID: String { didSet { defaults.set(localeID, forKey: "locale"); checkModel() } }
    var choice: EngineChoice { didSet { defaults.set(choice.rawValue, forKey: "recognizer"); checkModel() } }
    var shortcut: Shortcut { didSet { defaults.set(shortcut.rawValue, forKey: "shortcut"); updateShortcuts() } }
    var microphone: String { didSet { defaults.set(microphone, forKey: "microphone") } }
    var clean: Bool { didSet { defaults.set(clean, forKey: "clean") } }
    var vocabulary: [VocabularyWord] { didSet { defaults.set(try? JSONEncoder().encode(vocabulary), forKey: "vocabulary") } }
    @ObservationIgnored var showResult: (() -> Void)?
    @ObservationIgnored var presentBar: (() -> Void)?
    @ObservationIgnored var hideBar: (() -> Void)?
    @ObservationIgnored private var proofreader: LanguageModelSession?
    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var modelTask: Task<Void, Never>?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard
    private var session = UUID()
    private var insertionTarget: InsertionTarget?
    var accessHelp = ""
    var editorID: String {
        didSet { defaults.set(editorID, forKey: "permissionEditor"); refreshEditorAccess() }
    }
    var editorAccess = "Choose an editor to check access"
    var menuActivity: Bool { didSet { defaults.set(menuActivity, forKey: "menuActivity") } }
    var nativeActivityVisible = false
    var activityNotice = ""
    var editorChoices: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter {
            $0.activationPolicy == .regular && $0.bundleIdentifier != nil &&
            $0.bundleIdentifier != Bundle.main.bundleIdentifier && $0.bundleIdentifier != "com.apple.systempreferences"
        }.sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
    }
    var editorName: String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: editorID) {
            return url.deletingPathExtension().lastPathComponent
        }
        return editorID
    }
    private var startingClipboardCount: Int?
    private var destination: Destination = .external
    private var shortcutLatch = ShortcutLatch()

    init() {
        let d = UserDefaults.standard
        editorID = d.string(forKey: "permissionEditor") ?? "com.apple.TextEdit"
        menuActivity = d.bool(forKey: "menuActivity")
        localeID = d.string(forKey: "locale") ?? Locale.current.identifier(.bcp47)
        choice = EngineChoice(rawValue: d.string(forKey: "recognizer") ?? "") ?? .dictation
        shortcut = Shortcut(rawValue: d.string(forKey: "shortcut") ?? "") ?? .space
        microphone = d.string(forKey: "microphone") ?? ""
        clean = d.object(forKey: "clean") as? Bool ?? true
        vocabulary = (try? JSONDecoder().decode([VocabularyWord].self, from: d.data(forKey: "vocabulary") ?? Data())) ?? []
    }

    var busy: Bool { [.preparing, .listening, .finishing].contains(phase) }
    var canCancel: Bool { [.preparing, .listening, .finishing].contains(phase) }
    var cleanupAvailable: Bool {
        SystemLanguageModel.default.availability == .available && SystemLanguageModel.default.supportsLocale(Locale(identifier: localeID))
    }
    var status: String {
        switch phase {
        case .idle: "Ready"
        case .preparing: "Getting ready"
        case .listening: "Listening"
        case .finishing: "Finishing"
        case .done: destination == .practice ? "Practice complete" : (copied ? "Copied" : "Inserted")
        case .recover: "Ready to copy"
        case .problem: "Dictation paused"
        }
    }

    func configure() {
        Shortcuts.shared.event = { [weak self] id, down in
            guard let self else { return }
            if id == 3 {
                if down { cancel() }
                return
            }
            if shortcutLatch.firstPress(id, pressed: down) { toggle(.external) }
        }
        updateShortcuts()
        checkModel()
    }

    private func updateShortcuts() {
        shortcutLatch = ShortcutLatch()
        shortcutWorks = Shortcuts.shared.configure(shortcut)
    }

    func languageName(_ locale: Locale) -> String {
        Locale.current.localizedString(forIdentifier: locale.identifier) ?? locale.identifier
    }

    func checkModel(install: Bool = false) {
        modelTask?.cancel()
        modelState = install ? .installing : .checking
        let locale = Locale(identifier: localeID), selected = choice
        modelTask = Task {
            do {
                let supported = selected == .dictation ? await DictationTranscriber.supportedLocales : await SpeechTranscriber.supportedLocales
                try Task.checkCancellation()
                languages = supported.sorted { languageName($0).localizedStandardCompare(languageName($1)) == .orderedAscending }
                let recognizer = try await Recognizer.make(selected, locale: locale)
                let actual = recognizer.moduleLocale.identifier(.bcp47)
                if actual != localeID {
                    localeID = actual
                    return
                }
                if install, let request = try await AssetInventory.assetInstallationRequest(supporting: [recognizer.module]) {
                    try await request.downloadAndInstall()
                }
                let status = await AssetInventory.status(forModules: [recognizer.module])
                try Task.checkCancellation()
                switch status {
                case .installed: modelState = .ready
                case .supported, .downloading: modelState = .missing
                default: modelState = .problem("Choose another recognizer or language in Settings.")
                }
            } catch { if !Task.isCancelled { modelState = .problem(error.localizedDescription) } }
        }
    }

    func toggle(_ destination: Destination) {
        if phase == .preparing { cancel() }
        else if phase == .listening { stop() }
        else if !busy { start(destination) }
    }

    func start(_ destination: Destination) {
        guard !busy else { return }
        dismissTask?.cancel()
        session = UUID()
        let token = session
        self.destination = destination
        insertionTarget = destination == .external ? InsertionTarget.capture() : nil
        if destination == .external, let app = NSWorkspace.shared.frontmostApplication,
           app.activationPolicy == .regular, let id = app.bundleIdentifier,
           id != Bundle.main.bundleIdentifier, id != "com.apple.systempreferences" {
            if editorID != id { editorID = id } else { refreshEditorAccess() }
        }
        startingClipboardCount = destination == .external ? NSPasteboard.general.changeCount : nil
        preview = ""
        meter = Array(repeating: 0, count: 12)
        message = ""
        copied = false
        phase = .preparing
        presentBar?()
        Shortcuts.shared.allowCancel(true)
        let recording = Recording()
        self.recording = recording
        task = Task { [self] in
            do {
                let recognizer = try await Recognizer.make(choice, locale: Locale(identifier: localeID))
                guard await AssetInventory.status(forModules: [recognizer.module]) == .installed else {
                    throw FlowError("Open Settings and download the speech model first.")
                }
                try Task.checkCancellation()
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard granted else { throw FlowError("Allow microphone access in System Settings → Privacy & Security → Microphone.") }
                try Task.checkCancellation()
                try await recording.start(recognizer: recognizer, vocabulary: vocabulary.map(\.spelling), deviceUID: microphone,
                    preview: { [weak self] value in if self?.session == token { self?.preview = value } },
                    level: { [weak self] value in
                        guard let self, self.session == token, self.phase == .listening else { return }
                        self.meter.removeFirst()
                        self.meter.append(value)
                    },
                    failed: { [weak self] reason in if self?.session == token { self?.fail(reason) } })
                try Task.checkCancellation()
                guard session == token else { return }
                phase = .listening
                if clean && cleanupAvailable {
                    proofreader = Cleanup.makeSession()
                    proofreader?.prewarm()
                }
            } catch { if session == token { fail(error.localizedDescription) } }
        }
    }

    func stop() {
        if phase == .preparing { cancel(); return }
        guard phase == .listening, let recording else { return }
        recording.stopCapture()
        phase = .finishing
        meter = Array(repeating: 0, count: 12)
        let token = session
        watchdog = Task {
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled && session == token && phase == .finishing { fail("Recognition took too long.") }
        }
        task = Task {
            do {
                let raw = try await recording.finish()
                guard session == token else { return }
                guard !raw.isEmpty else { throw FlowError("No speech detected. Check your microphone and try again.") }
                watchdog?.cancel()
                let text = VocabularyWord.apply(vocabulary, to: raw)
                let result = clean ? await Cleanup.run(text, locale: Locale(identifier: localeID), words: vocabulary, prepared: proofreader) : Cleanup.Result(text: text, source: "As dictated")
                let final = result.text
                guard session == token else { return }
                watchdog?.cancel()
                proofreader = nil
                original = raw
                outputNote = result.source
                showOriginal = false
                lastFinished = .now
                last = final
                Shortcuts.shared.allowCancel(false)
                deliver(final, destination: destination, to: .general, startingCount: startingClipboardCount)
                self.recording = nil
                insertionTarget = nil
                startingClipboardCount = nil
            } catch { if session == token { fail(error.localizedDescription) } }
        }
    }

    func deliver(_ final: String, destination: Destination, to board: NSPasteboard, startingCount: Int?) {
        if destination == .external {
            guard insertionTarget?.insert(final, locale: Locale(identifier: localeID), board: board, startingCount: startingCount) == true else {
                phase = .recover
                message = "Dictate couldn’t confirm insertion. Check that the same text field is focused and that your editor is allowed in Dictation settings."
                return
            }
        }
        phase = .done
        dismiss(after: destination == .external ? 4 : 2)
    }

    func cancel() {
        guard canCancel else { return }
        resetSession()
        preview = ""
        phase = .idle
        close()
    }

    func interrupted() {
        if phase == .listening { fail("The microphone changed or disconnected.") }
    }

    private func fail(_ reason: String) {
        resetSession()
        message = reason
        if !preview.isEmpty { original = preview; last = preview; showOriginal = false; lastFinished = .now; outputNote = "Partial transcript"; phase = .recover }
        else { phase = .problem }
    }

    private func resetSession() {
        session = UUID()
        task?.cancel()
        proofreader = nil
        watchdog?.cancel()
        recording?.cancel()
        recording = nil
        insertionTarget = nil
        startingClipboardCount = nil
        meter = Array(repeating: 0, count: 12)
        Shortcuts.shared.allowCancel(false)
    }

    func close() {
        guard !busy else { return }
        dismissTask?.cancel()
        phase = .idle
        hideBar?()
    }

    func dismiss(after seconds: Double) {
        dismissTask?.cancel()
        dismissTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled { close() }
        }
    }

    func copyLast(originalVersion: Bool = false) {
        let value = originalVersion ? original : last
        guard !value.isEmpty else { return }
        copied = TranscriptPaste.write(value, to: .general)
        if copied && phase == .recover { phase = .done; dismiss(after: 4) }
    }

    func clearLast() { original = ""; last = ""; preview = ""; copied = false; if !busy { close() } }

    func refreshEditorAccess() {
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: editorID).first else {
            editorAccess = "Open " + editorName + " to check access"
            return
        }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.2)
        var role: CFTypeRef?
        switch AXUIElementCopyAttributeValue(root, kAXRoleAttribute as CFString, &role) {
        case .success: editorAccess = "Allowed"
        case .apiDisabled: editorAccess = "Permission needed"
        default: editorAccess = "Couldn’t verify access"
        }
    }

    func openEditorPermissions() {
        accessHelp = ""
        let pane = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!
        if !NSWorkspace.shared.open(pane) {
            accessHelp = "Open System Settings → Privacy & Security to choose where Dictate can type."
        }
    }

    func refreshDevices() { devices = AudioDevice.inputs() }
}
