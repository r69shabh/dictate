import AppKit
import SwiftUI
import AVFoundation
import Speech
import FoundationModels
import ApplicationServices
import OSLog

enum Phase { case idle, preparing, listening, finishing, done, recover, problem }
enum Page: String, CaseIterable, Identifiable {
    case settings = "Dictation"
    case language = "Speech & Language"
    case dictionary = "Dictionary"
    case transcript = "Transcript"

    var id: Self { self }

    var searchTerms: String {
        switch self {
        case .settings: "microphone input audio keyboard shortcuts hands-free paste clipboard writing style automatic grammar correction punctuation proofread insertion permissions access live activities notifications dynamic island menu bar recording indicator floating bar"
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
    private(set) var languages: [SpokenLanguage] = []
    var selectedLanguage: SpokenLanguage? {
        languages.first { $0.id == Locale(identifier: localeID).identifier(.bcp47) }
    }
    var original = ""
    var outputNote = ""
    var phase: Phase = .idle
    var modelState: ModelState = .checking
    private(set) var modelLocale: Locale?
    var preview = ""
    var last = ""
    var dictionarySpelling = ""
    var dictionarySpoken = ""
    var message = ""
    private static let meterSampleCount = 24
    var meter = Array(repeating: 0.0, count: meterSampleCount)
    var showOriginal = false { didSet { copied = false } }
    var lastFinished: Date?
    var shortcutWorks = true
    private var insertionOutcome = InsertionOutcome.failed
    var copied = false
    private(set) var resultSession: UUID?
    static let resultDisplaySeconds: Double = 15
    var devices = AudioDevice.inputs()
    var localeID: String { didSet { defaults.set(localeID, forKey: "locale"); checkModel() } }
    var choice: EngineChoice { didSet { defaults.set(choice.rawValue, forKey: "recognizer"); checkModel() } }
    var shortcut: Shortcut { didSet { defaults.set(shortcut.rawValue, forKey: "shortcut"); updateShortcuts() } }
    var microphone: String { didSet { defaults.set(microphone, forKey: "microphone") } }
    var clean: Bool { didSet { defaults.set(clean, forKey: "clean") } }
    var vocabulary: [VocabularyWord] { didSet { defaults.set(try? JSONEncoder().encode(vocabulary), forKey: "vocabulary") } }
    @ObservationIgnored var showResult: (() -> Void)?
    @ObservationIgnored private var proofreader: DraftProofreader?
    @ObservationIgnored private var recording: Recording?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var watchdog: Task<Void, Never>?
    @ObservationIgnored private var modelTask: Task<Void, Never>?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    @ObservationIgnored private var typingAccessTask: Task<Void, Never>?
    private let defaults: UserDefaults
    private(set) var session = UUID()
    private var lastEditorPID: pid_t?
    private(set) var openedTypingSettings = false
    var typingSetupError = ""
    private(set) var askedForTypingAccess = false
    private(set) var insertionNeedsTypingAccess = false
    private(set) var hasTypingAccess = false
    private(set) var hasLimitedTypingAccess = false
    var usesLiveActivity: Bool { didSet { defaults.set(usesLiveActivity, forKey: "menuActivity") } }
    var showsFloatingBar: Bool {
        phase != .idle && !usesLiveActivity
    }
    var activityNotice = ""
    private var destination: Destination = .external
    private var shortcutLatch = ShortcutLatch()

    init(defaults d: UserDefaults = .standard) {
        defaults = d
        usesLiveActivity = MenuActivity.supported && d.bool(forKey: "menuActivity")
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
        case .done:
            if copied { "Copied" }
            else if destination == .practice { "Practice complete" }
            else { insertionOutcome == .pasteSent ? "Paste sent" : "Inserted" }
        case .recover: copied ? "Copied" : "Ready to copy"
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

    private func selectedRecognizer() async throws -> Recognizer {
        if languages.isEmpty {
            let available = await SpokenLanguage.available()
            try Task.checkCancellation()
            languages = available
        }
        let engine = selectedLanguage?.recognizer(preferring: choice) ?? choice
        return try await Recognizer.make(engine, locale: Locale(identifier: localeID))
    }

    func checkModel(install: Bool = false) {
        modelTask?.cancel()
        modelState = install ? .installing : .checking
        modelLocale = nil
        modelTask = Task {
            do {
                let recognizer = try await selectedRecognizer()
                try Task.checkCancellation()
                modelLocale = recognizer.moduleLocale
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
        resultSession = nil
        let token = session
        self.destination = destination
        let editor = destination == .external ? NSWorkspace.shared.frontmostApplication : nil
        insertionNeedsTypingAccess = false
        lastEditorPID = nil
        if let editor, editor.activationPolicy == .regular, editor.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastEditorPID = editor.processIdentifier
        }
        preview = ""
        meter = Array(repeating: 0, count: Self.meterSampleCount)
        message = ""
        copied = false
        phase = .preparing
        activityNotice = ""
        Shortcuts.shared.allowCancel(true)
        let recording = Recording()
        self.recording = recording
        task = Task { [self] in
            do {
                let recognizer = try await selectedRecognizer()
                guard await AssetInventory.status(forModules: [recognizer.module]) == .installed else {
                    throw FlowError("Open Settings and download the speech model first.")
                }
                try Task.checkCancellation()
                let granted = await AVCaptureDevice.requestAccess(for: .audio)
                guard granted else { throw FlowError("Allow microphone access in System Settings → Privacy & Security → Microphone.") }
                try Task.checkCancellation()
                try await recording.start(recognizer: recognizer, vocabulary: VocabularyWord.recognitionHints(vocabulary), deviceUID: microphone,
                    preview: { [weak self] value in
                        guard let self, self.session == token else { return }
                        self.preview = value
                        if self.phase == .listening, let proofreader = self.proofreader {
                            proofreader.preview(VocabularyWord.apply(proofreader.vocabulary, to: value))
                        }
                    },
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
                    proofreader = DraftProofreader(locale: Locale(identifier: localeID), vocabulary: vocabulary)
                }
            } catch { if session == token { fail(error.localizedDescription) } }
        }
    }

    func editorActivated(_ app: NSRunningApplication?) {
        guard busy, let app, app.activationPolicy == .regular,
              app.processIdentifier != ProcessInfo.processInfo.processIdentifier else { return }
        lastEditorPID = app.processIdentifier
    }

    func handleRecordingLink(_ url: URL, pasteboard: NSPasteboard = .general) {
        if phase == .problem, url == RecordingLink.details(session) {
            showResult?()
            close()
            return
        }
        if let resultSession, url == RecordingLink.copy(resultSession),
           phase == .done || phase == .recover {
            copyLast(to: pasteboard)
            return
        }
        guard phase == .listening, RecordingLink.stops(session, url: url) else { return }
        stop(fromActivity: true)
    }

    func formatTranscript(_ raw: String) async -> Cleanup.Result {
        let text = VocabularyWord.apply(vocabulary, to: raw)
        guard clean else { return .init(text: text, source: "As dictated") }
        let locale = Locale(identifier: localeID)
        if let proofreader, proofreader.locale == locale, proofreader.vocabulary == vocabulary {
            return await proofreader.finish(text)
        }
        guard cleanupAvailable else { return await Cleanup.run(text, locale: locale, words: vocabulary) }
        proofreader?.cancel()
        let fresh = DraftProofreader(locale: locale, vocabulary: vocabulary)
        proofreader = fresh
        return await fresh.finish(text)
    }

    func stop(fromActivity: Bool = false) {
        if phase == .preparing { cancel(); return }
        guard phase == .listening, let recording else { return }
        let board = NSPasteboard.general
        let stopClipboardCount = board.changeCount
        let copySince = usesLiveActivity ? stopClipboardCount : nil
        recording.stopCapture()
        if let proofreader, clean {
            proofreader.begin(VocabularyWord.apply(proofreader.vocabulary, to: preview))
        }
        phase = .finishing
        meter = Array(repeating: 0, count: Self.meterSampleCount)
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
                let result = await formatTranscript(raw)
                let final = result.text
                guard session == token else { return }
                if fromActivity { await restoreEditorAfterActivity() }
                guard session == token else { return }
                watchdog?.cancel()
                proofreader = nil
                original = raw
                outputNote = result.source
                showOriginal = false
                lastFinished = .now
                last = final
                Shortcuts.shared.allowCancel(false)
                let editor = destination == .external ? NSWorkspace.shared.frontmostApplication : nil
                let target = await InsertionTarget.resolve(in: editor)
                guard session == token, !Task.isCancelled else { return }
                if destination == .external {
                    Logger(subsystem: "local.voiceflow.mac", category: "Insertion").info("Resolved focused editor: \(target != nil); target application: \(editor?.bundleIdentifier ?? "none", privacy: .private)")
                }
                await deliver(final, destination: destination, to: board, startingCount: stopClipboardCount,
                              copySince: copySince, target: target, bundleID: editor?.bundleIdentifier)
                if session == token { self.recording = nil }
            } catch { if session == token { fail(error.localizedDescription) } }
        }
    }

    private func restoreEditorAfterActivity() async {
        // A widget link can activate Dictate after its URL is delivered.
        let front = NSWorkspace.shared.frontmostApplication
        let isRecordingControl = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier
            || ["com.apple.controlcenter", "com.apple.systemuiserver"].contains(front?.bundleIdentifier ?? "")
        guard isRecordingControl, let editorPID = lastEditorPID,
              let editor = NSRunningApplication(processIdentifier: editorPID) else { return }
        NSApp.yieldActivation(to: editor)
        guard editor.activate() else { return }
        let deadline = ContinuousClock.now.advanced(by: .milliseconds(350))
        while lastEditorPID == editorPID, NSWorkspace.shared.frontmostApplication?.processIdentifier != editorPID,
              !Task.isCancelled, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    func deliver(_ final: String, destination: Destination, to board: NSPasteboard, startingCount: Int?,
                 copySince: Int? = nil, target: InsertionTarget? = nil, bundleID: String? = nil) async {
        let token = session
        var outcome = InsertionOutcome.failed
        var stagedPasteCount: Int?
        if destination == .external, let target {
            let result = await target.insert(final, locale: Locale(identifier: localeID), board: board,
                                             startingCount: copySince ?? startingCount)
            outcome = result.outcome
            stagedPasteCount = result.pasteboardChangeCount
        }
        guard session == token, !Task.isCancelled else { return }
        resultSession = token
        // The browser may still be consuming this item after it accepts Paste.
        if let stagedPasteCount {
            copied = board.changeCount == stagedPasteCount
        } else if let copySince {
            copied = TranscriptPaste.write(final, to: board, ifUnchangedSince: copySince)
        }
        insertionOutcome = outcome
        if destination == .practice || outcome != .failed {
            phase = .done
        } else {
            phase = .recover
            insertionNeedsTypingAccess = bundleID.map { !Self.typingAccess(for: $0) } ?? false
            message = insertionNeedsTypingAccess
                ? "Allow typing access to insert into the selected app."
                : "Dictate couldn’t confirm a paste. Focus an editable field when dictation finishes."
        }
        if copied || outcome != .failed { close() }
        else { dismiss(after: Self.resultDisplaySeconds) }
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
        let failedSession = session
        resetSession()
        message = reason
        if !preview.isEmpty { original = preview; last = preview; showOriginal = false; lastFinished = .now; outputNote = "Partial transcript"; resultSession = failedSession; phase = .recover }
        else { phase = .problem }
        dismiss(after: phase == .recover ? Self.resultDisplaySeconds : 8)
    }

    private func resetSession() {
        session = UUID()
        task?.cancel()
        proofreader?.cancel()
        proofreader = nil
        watchdog?.cancel()
        recording?.cancel()
        recording = nil
        meter = Array(repeating: 0, count: Self.meterSampleCount)
        Shortcuts.shared.allowCancel(false)
    }

    func close() {
        guard !busy else { return }
        dismissTask?.cancel()
        phase = .idle
    }

    func dismiss(after seconds: Double) {
        dismissTask?.cancel()
        let deadline = ContinuousClock.now.advanced(by: .seconds(seconds))
        dismissTask = Task {
            try? await Task.sleep(until: deadline, clock: .continuous)
            if !Task.isCancelled { close() }
        }
    }

    func copyLast(originalVersion: Bool = false, to board: NSPasteboard = .general) {
        let value = originalVersion ? original : last
        guard !value.isEmpty else { return }
        copied = TranscriptPaste.write(value, to: board)
        if copied && (phase == .recover || phase == .done) {
            close()
        }
    }

    func clearLast() { original = ""; last = ""; preview = ""; copied = false; if !busy { close() } }

    private static func typingAccess(for bundleID: String? = nil, prompt: Bool = false) -> Bool {
        var options: [String: Any] = ["AXTrustedCheckOptionPrompt": prompt]
        #if DICTATE_MACOS_27_3_SDK
        if #available(macOS 27.3, *) {
            options[kAXTrustedCheckOptionTargetBundleIdentifier as String] =
                bundleID.map { $0 as CFString } ?? kAXTrustedCheckTargetAllApplications
        }
        #endif
        return AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    func refreshTypingAccess() {
        hasTypingAccess = Self.typingAccess()
        hasLimitedTypingAccess = !hasTypingAccess && AXIsProcessTrusted()
        if hasTypingAccess { typingSetupError = "" }
        if hasTypingAccess && insertionNeedsTypingAccess {
            insertionNeedsTypingAccess = false
            message = ""
        }
    }

    func requestTypingAccess() {
        refreshTypingAccess()
        guard !hasTypingAccess else { return }
        typingSetupError = ""
        let firstRequest = !askedForTypingAccess
        if firstRequest {
            askedForTypingAccess = true
            _ = Self.typingAccess(prompt: true)
        }
        if #available(macOS 27.3, *) {
            openTypingPermissions()
        } else if !firstRequest {
            openTypingPermissions()
        }
        typingAccessTask?.cancel()
        typingAccessTask = Task { [weak self] in
            for _ in 0..<120 {
                do { try await Task.sleep(for: .seconds(1)) } catch { return }
                guard let self else { return }
                refreshTypingAccess()
                if hasTypingAccess { return }
            }
        }
    }

    private func openTypingPermissions() {
        let pane = "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension?Privacy_Accessibility"
        if let url = URL(string: pane), NSWorkspace.shared.open(url) {
            openedTypingSettings = true
        } else {
            typingSetupError = "System Settings couldn’t open. Choose Privacy & Security in System Settings to manage typing access."
        }
    }

    func restartForTypingAccess() {
        refreshTypingAccess()
        guard !busy, !hasTypingAccess else { return }
        let alert = NSAlert()
        alert.messageText = "Restart Dictate to recheck access?"
        alert.informativeText = last.isEmpty ? "Dictate will reopen these settings." : "Restarting clears the latest in-app transcript. Your clipboard is preserved."
        alert.addButton(withTitle: "Restart Dictate")
        alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn, !busy else { return }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.arguments = ["--typing-setup"]
        Shortcuts.shared.unregisterAll()
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { _, error in
            Task { @MainActor in
                if error != nil {
                    self.updateShortcuts()
                    self.typingSetupError = "Dictate couldn’t reopen. Quit and open Dictate to check access again."
                } else {
                    NSApp.terminate(nil)
                }
            }
        }
    }

    func refreshDevices() { devices = AudioDevice.inputs() }
}
