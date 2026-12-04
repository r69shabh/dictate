import AppKit
import AVFoundation
import SwiftUI
import FoundationModels

private func replacementOfProvisionalSpeech() {
    var parts = TranscriptSegments()
    parts.set(start: 0, end: 1.4, text: "See you on")
    parts.set(start: 0, end: 1.6, text: "See you Monday.")
    parts.set(start: 1.6, end: 2.7, text: " At noon")
    parts.set(start: 1.6, end: 3, text: " At nine.")
    precondition(parts.text == "See you Monday. At nine.")
}

private func replacesOnlyCompleteDictionaryTerms() {
    let words = [VocabularyWord(spelling: "Qubit", spoken: "cue bit"),
                 VocabularyWord(spelling: "Rishabh", spoken: "rishab")]
    precondition(VocabularyWord.recognitionHints(words) == ["Qubit", "Rishabh", "cue bit", "rishab"])
    precondition(VocabularyWord.apply(words, to: "Cue bit, rishab and rishabhika.") == "Qubit, Rishabh and rishabhika.")
}

private func protectsAmountsAndMeaning() {
    let original = "um I might not send $2.50 to Priya"
    precondition(Cleanup.accepts("I might not send $2.50 to Priya.", original: original, words: []))
    precondition(!Cleanup.accepts("I might send $2.50 to Priya.", original: original, words: []))
    precondition(!Cleanup.accepts("I might not send $250 to Priya.", original: original, words: []))
    precondition(!Cleanup.accepts("I might not send 2.50 to Priya.", original: original, words: []))
    precondition(!Cleanup.accepts("I might not send $2.50 to Ryan.", original: original, words: []))
}

private func protectsTermsAndURLs() {
    let word = VocabularyWord(spelling: "VoiceFlow", spoken: "")
    precondition(!Cleanup.accepts("Send Dictate", original: "send VoiceFlow", words: [word]))
    precondition(!Cleanup.accepts("Open https://example.org/b", original: "open https://example.org/a", words: []))
}

private func benchmarkCountsWordErrors() {
    precondition(Benchmark.distance(["one", "two", "three"], ["one", "too"]) == 2)
    precondition(Benchmark.distance([], ["one"]) == 1)
    precondition(Benchmark.words("HELLO, world.") == ["hello", "world"])
}

private func grammarAndLanguage() {
    let english = Locale(identifier: "en-US")
    precondition(Cleanup.accepts("They are ready.", original: "they is ready", words: []))
    precondition(Cleanup.basic("they is ready", locale: english) == "They are ready.")
    precondition(Cleanup.basic("i finished the draft. can you read it", locale: english) == "I finished the draft. Can you read it?")
    precondition(Cleanup.basic("when i get home i will call", locale: english) == "When I get home I will call.")
    precondition(Cleanup.basic("I I think we can go", locale: english) == "I think we can go.")
    precondition(Cleanup.basic("iPhone works. macOS works too", locale: english) == "iPhone works. macOS works too.")
    precondition(Cleanup.accepts("I am here. We don’t have the files.", original: "I'm here we do not have the files", words: []))
    precondition(Cleanup.accepts("I can't send it.", original: "I I cannot send it", words: []))
    precondition(!Cleanup.accepts("I can send it.", original: "I I cannot send it", words: []))
    precondition(!Cleanup.accepts("I really mean it.", original: "I really really mean it", words: []))
    precondition(!Cleanup.accepts("She will send it.", original: "She might send it.", words: []))
    precondition(Cleanup.basic("je suis ici", locale: Locale(identifier: "fr-FR")) == "je suis ici")
    precondition(Cleanup.accepts("I went to the office yesterday. My manager asked me to send the report. Can you check it?",
                                 original: "i went to office yesterday and my manager ask me to send report can you check it", words: []))
    precondition(Cleanup.accepts("It doesn’t work in the browser. The Notes app works fine.",
                                 original: "it don't work in the browser but the notes app work fine", words: []))
    precondition(!Cleanup.accepts("I went to the office today.", original: "i went to office yesterday", words: []))
    precondition(!Cleanup.accepts("We have a few options.", original: "we have few options", words: []))
    precondition(Cleanup.accepts("Send it.", original: "send it um", words: []))
    var japanese = TranscriptSegments(locale: Locale(identifier: "ja-JP"))
    japanese.set(start: 0, end: 1, final: true, text: "今日")
    japanese.set(start: 1, end: 2, text: "は晴れです。")
    precondition(japanese.text == "今日は晴れです。")
    var englishParts = TranscriptSegments()
    englishParts.set(start: 0, end: 2, final: true, text: "Good morning.")
    englishParts.set(start: 2, end: 3, text: "How are you?")
    precondition(englishParts.text == "Good morning. How are you?")
    englishParts.set(start: 0, end: 1, text: "Old guess")
    precondition(englishParts.text == "Good morning. How are you?")
}

@MainActor private func proofreadsFinalSpeech() {
    let locale = Locale(identifier: "en-IN")
    for (spoken, expected) in [
        ("she didn't went home", "She didn't go home."),
        ("he don't know why", "He doesn't know why."),
        ("there is three things to fix", "There are three things to fix."),
        ("we was about to leave", "We were about to leave.")
    ] {
        precondition(Cleanup.fallback(spoken, locale: locale, words: [], reason: "Test").text == expected)
    }
    precondition(Cleanup.basic("there is two-factor authentication", locale: locale) == "There is two-factor authentication.")
    precondition(Cleanup.accepts("One of the files is missing.", original: "one of the file is missing", words: []))
    precondition(Cleanup.accepts("These files are ready.", original: "these file are ready", words: []))
    precondition(!Cleanup.accepts("The file is missing.", original: "the files are missing", words: []))
    precondition(!Cleanup.accepts("These notes are ready.", original: "these file are ready", words: []))
    let partial = Cleanup.validatedEdit("These files are ready. Send $250 to Priya.",
                                        original: "These file are ready. Send $25 to Priya.",
                                        locale: locale, vocabulary: [])
    precondition(partial?.text == "These files are ready. Send $25 to Priya.")
    precondition(DraftProofreader.sameDraft("send the report", "send the report."))
    for revised in ["send the report?", "do not send the report.", "send a report."] {
        precondition(!DraftProofreader.sameDraft("send the report", revised))
    }
}

private func preservesBothMicrophoneChannels() {
    let stereo = AVAudioFormat(standardFormatWithSampleRate: 48000, channels: 2)!
    let mono = AVAudioFormat(standardFormatWithSampleRate: 16000, channels: 1)!
    for active in 0..<2 {
        let converter = microphoneConverter(from: stereo, to: mono)!
        let input = AVAudioPCMBuffer(pcmFormat: stereo, frameCapacity: 4800)!
        input.frameLength = input.frameCapacity
        for index in 0..<Int(input.frameLength) {
            input.floatChannelData![active][index] = sin(Float(index) / 12) * 0.25
            input.floatChannelData![1 - active][index] = 0
        }
        let output = AVAudioPCMBuffer(pcmFormat: mono, frameCapacity: 2000)!
        var supplied = false
        var error: NSError?
        let status = converter.convert(to: output, error: &error) { _, flag in
            if supplied { flag.pointee = .endOfStream; return nil }
            supplied = true
            flag.pointee = .haveData
            return input
        }
        precondition(status != .error && microphoneLevel(output) > 0.2)
    }
}

private func metersQuietSpeechOnEitherChannel() {
    for type in [AVAudioCommonFormat.pcmFormatFloat32, .pcmFormatInt16] {
        for interleaved in [false, true] {
            let format = AVAudioFormat(commonFormat: type, sampleRate: 48000, channels: 2, interleaved: interleaved)!
            let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 128)!
            buffer.frameLength = 128
            func sample(_ amplitude: Float) -> Double {
                for channel in 0..<2 {
                    for frame in 0..<Int(buffer.frameLength) {
                        let value = channel == 1 ? amplitude : 0
                        let i = frame * buffer.stride
                        buffer.floatChannelData?[channel][i] = value
                        buffer.int16ChannelData?[channel][i] = Int16(value * 32767)
                    }
                }
                return microphoneLevel(buffer)
            }
            precondition(sample(0) == 0)
            let quiet = sample(0.01)
            precondition(quiet > 0.2 && quiet < sample(0.1) && sample(1) == 1)
        }
    }
}

@MainActor private func recordingIndicatorSelection() {
    let previous = UserDefaults.standard.object(forKey: "menuActivity")
    defer { UserDefaults.standard.set(previous, forKey: "menuActivity") }
    let studio = Studio()
    studio.usesLiveActivity = false
    precondition(!studio.showsFloatingBar)
    studio.phase = .listening
    precondition(studio.showsFloatingBar)
    studio.usesLiveActivity = true
    precondition(Studio().usesLiveActivity == MenuActivity.supported)
    for phase: Phase in [.preparing, .listening, .finishing, .done, .recover, .problem] {
        studio.phase = phase
        precondition(!studio.showsFloatingBar)
    }
    studio.activityNotice = "Live Activity unavailable"
    precondition(!studio.showsFloatingBar)
    studio.close()
    precondition(!studio.showsFloatingBar)
}

@MainActor private func stableIndicatorSize() {
    let model = Studio()
    let expected = RecordingBar.size
    for phase: Phase in [.preparing, .listening, .finishing, .recover, .done, .problem] {
        model.phase = phase
        model.preview = String(repeating: "Long transcript नमस्ते ", count: 100)
        model.last = String(repeating: "Final transcript नमस्ते ", count: 100)
        model.message = String(repeating: "A detailed error. ", count: 100)
        let host = NSHostingView(rootView: RecordingBar(studio: model))
        precondition(host.fittingSize == expected, "Indicator resized during " + model.status)
    }
}

@MainActor private func tryPasteInEditor() async {
    let board = NSPasteboard.withUniqueName()
    defer { board.releaseGlobally() }
    let studio = Studio()
    studio.last = "नमस्ते 👋"
    precondition(TranscriptPaste.write(studio.last, to: board))
    let editor = NSTextView()
    editor.string = "Before OLD after"
    editor.setSelectedRange(NSRange(location: 7, length: 3))
    precondition(editor.readSelection(from: board, type: .string))
    precondition(editor.string == "Before नमस्ते 👋 after")

    let firstCopy = board.changeCount
    precondition(TranscriptPaste.write("A newer copy", to: board))
    precondition(!TranscriptPaste.write("Another result", to: board, ifUnchangedSince: firstCopy))
    await studio.deliver("Another result", destination: .external, to: board, startingCount: firstCopy)
    precondition(studio.phase == .recover && board.string(forType: .string) == "A newer copy")
    await studio.deliver("Practice", destination: .practice, to: board, startingCount: nil)
    precondition(board.string(forType: .string) == "A newer copy")

    studio.close()
}

@main enum RegressionChecks {
    @MainActor private static func completedRecordingActions() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let studio = Studio()
        studio.last = "An editable result."
        await studio.deliver(studio.last, destination: .external, to: board, startingCount: nil)
        precondition(studio.phase == .recover && studio.resultSession == studio.session)
        let link = RecordingLink.copy(studio.session)
        studio.handleRecordingLink(RecordingLink.copy(UUID()), pasteboard: board)
        precondition(board.string(forType: .string) == nil && !studio.copied)
        studio.handleRecordingLink(link, pasteboard: board)
        precondition(board.string(forType: .string) == studio.last && studio.copied && studio.phase == .idle)
        precondition(!studio.showsFloatingBar && studio.last == "An editable result.")
        studio.close()
        let writes = board.changeCount
        studio.handleRecordingLink(link, pasteboard: board)
        precondition(board.changeCount == writes)
        let partial = Studio()
        let interruptedID = partial.session
        partial.phase = .listening
        partial.preview = "Partial result"
        partial.interrupted()
        precondition(partial.resultSession == interruptedID)
        partial.handleRecordingLink(RecordingLink.copy(interruptedID), pasteboard: board)
        precondition(board.string(forType: .string) == "Partial result" && partial.phase == .idle && partial.copied)
        partial.close()
    }

    @MainActor private static func copyWhenStopping() async {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let studio = Studio()
        let final = "नमस्ते from Dictate."
        studio.last = final
        let stopCount = board.changeCount
        await studio.deliver(final, destination: .external, to: board, startingCount: nil, copySince: stopCount)
        precondition(studio.phase == .idle && studio.copied)
        precondition(board.string(forType: .string) == final)
        studio.close()

        let practice = Studio()
        practice.last = final
        let practiceStopCount = board.changeCount
        precondition(TranscriptPaste.write("Copied after Stop", to: board))
        await practice.deliver(final, destination: .practice, to: board, startingCount: nil, copySince: practiceStopCount)
        precondition(practice.phase == .done && !practice.copied)
        precondition(board.string(forType: .string) == "Copied after Stop")
        practice.close()
    }

    @MainActor private static func languageAndWritingPreferences() async {
        let shared = Locale(identifier: "en_US")
        let catalog = SpokenLanguage.catalog(dictation: [shared, Locale(identifier: "ar-SA")],
                                            speech: [shared, Locale(identifier: "ta-IN")])
        precondition(catalog.count == 3)
        let english = catalog.first { $0.id == "en-US" }!
        precondition(english.recognizer(preferring: .speech) == .speech)
        precondition(english.recognizer(preferring: .dictation) == .dictation)
        let tamil = catalog.first { $0.id == "ta-IN" }!
        precondition(tamil.matches("தமிழ்") && tamil.matches("ta-IN"))
        precondition(tamil.recognizer(preferring: .dictation) == .speech)
        precondition(catalog.first { $0.id == "ar-SA" }?.recognizer(preferring: .speech) == .dictation)

        let suite = "DictateTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("en-IN", forKey: "locale")
        defaults.set(false, forKey: "clean")
        let studio = Studio(defaults: defaults)
        precondition(!studio.clean && studio.localeID == "en-IN")
        let raw = "they is ready can you call"
        let asDictated = await studio.formatTranscript(raw)
        precondition(asDictated.text == raw && asDictated.source == "As dictated")
        studio.clean = true
        precondition(Studio(defaults: defaults).clean)
        let corrected = await studio.formatTranscript("they is ready")
        precondition(corrected.text.lowercased().contains("they are ready"))
        studio.clean = false
        precondition(!Studio(defaults: defaults).clean)
    }

    @MainActor static func main() async {
        await languageAndWritingPreferences()
        replacementOfProvisionalSpeech()
        replacesOnlyCompleteDictionaryTerms()
        protectsAmountsAndMeaning()
        protectsTermsAndURLs()
        benchmarkCountsWordErrors()
        grammarAndLanguage()
        let english = Locale(identifier: "en-US")
        await tryPasteInEditor()
        precondition(InsertionTarget.isPasteMenuItem(key: "v", modifiers: nil, title: "Coller"))
        precondition(InsertionTarget.isPasteMenuItem(key: nil, modifiers: nil, title: "Paste"))
        precondition(!InsertionTarget.isPasteMenuItem(key: "v", modifiers: 1, title: "Paste and Match Style"))
        await copyWhenStopping()
        await completedRecordingActions()
        precondition(InsertionTarget.spaced("Next.", before: ".", after: nil, locale: english) == " Next.")
        precondition(InsertionTarget.spaced("word", before: " ", after: ",", locale: english) == "word")
        precondition(InsertionTarget.spaced("今日", before: "は", after: "が", locale: Locale(identifier: "ja-JP")) == "今日")
        var latch = ShortcutLatch()
        precondition(latch.firstPress(1, pressed: true))
        precondition(!latch.firstPress(1, pressed: true))
        precondition(!latch.firstPress(1, pressed: false))
        precondition(latch.firstPress(1, pressed: true))
        let navigation = SettingsNavigation()
        navigation.search = "offline model"
        precondition(navigation.matches == [.language])
        navigation.search = "dynamic island"
        precondition(navigation.matches == [.settings])
        navigation.search = "impossible query"
        precondition(navigation.matches.isEmpty)
        navigation.select(.language)
        navigation.select(.transcript)
        navigation.move(-1)
        precondition(navigation.page == .language && navigation.canGoForward && navigation.search.isEmpty)
        navigation.select(.dictionary)
        precondition(!navigation.canGoForward)
        let studio = Studio()
        let stopLink = RecordingLink.stop(studio.session)
        precondition(RecordingLink.stops(studio.session, url: stopLink))
        precondition(!RecordingLink.stops(UUID(), url: stopLink))
        precondition(!RecordingLink.stops(studio.session, url: URL(string: "dictate-recorder://stop/")!))
        studio.phase = .listening
        studio.cancel()
        precondition(studio.phase == .idle)
        precondition(Cleanup.basic("why does she have the file", locale: english) == "Why does she have the file?")
        proofreadsFinalSpeech()
        preservesBothMicrophoneChannels()
        metersQuietSpeechOnEitherChannel()
        recordingIndicatorSelection()
        stableIndicatorSize()
        let settings = SettingsWindow(studio: Studio())
        precondition(settings.window?.level == .normal && settings.window?.hidesOnDeactivate == false)
        let interrupted = Studio()
        interrupted.phase = .listening
        interrupted.interrupted()
        precondition(interrupted.phase == .problem)
        let details = Studio()
        details.phase = .listening
        details.interrupted()
        var openedDetails = false
        details.showResult = { openedDetails = true }
        details.handleRecordingLink(RecordingLink.details(UUID()))
        precondition(!openedDetails && details.phase == .problem)
        details.handleRecordingLink(RecordingLink.details(details.session))
        precondition(openedDetails && details.phase == .idle && !details.message.isEmpty)
        let deadline = ContinuousClock.now.advanced(by: .seconds(11))
        while interrupted.phase == .problem, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(100))
        }
        precondition(interrupted.phase == .idle && !interrupted.message.isEmpty)
        print("All dictation regression checks passed.")
        if CommandLine.arguments.contains("--proofread") {
            let input = "they is ready and we has the files"
            let result = await Cleanup.run(input, locale: Locale(identifier: "en-US"), words: [])
            print("On-device proofreading available: " + String(SystemLanguageModel.default.isAvailable))
            print("Proofread sample (" + result.source + "): " + result.text)
            for source in ["i went to office yesterday and my manager ask me to send report can you check it",
                           "it don't work in the browser but the notes app work fine",
                           "she didn't went to the meeting yesterday can you send her the notes",
                           "there is three things we need to fix the first one is the search bar"] {
                let correction = await Cleanup.run(source, locale: english, words: [])
                print("Grammar (\(correction.source)): \(correction.text)")
            }
            let protected = "I might not send Priya $2.50 on Friday."
            let unchanged = await Cleanup.run(protected, locale: Locale(identifier: "en-US"), words: [])
            precondition(unchanged.text.lowercased().contains("might not") && unchanged.text.contains("$2.50") && unchanged.text.contains("Priya") && unchanged.text.contains("Friday"))
            print("Protected details (" + unchanged.source + "): " + unchanged.text)
            precondition(result.text.lowercased().contains("they are ready") && result.text.lowercased().contains("we have the files"))
            let passage = "I I finished the draft can you read it before lunch"
            let sentences = await Cleanup.run(passage, locale: english, words: [])
            print("Statement and question (" + sentences.source + "): " + sentences.text)
            if sentences.source == "Apple Intelligence" {
                precondition(sentences.text.contains(".") && sentences.text.hasSuffix("?"))
            }
        }
    }
}
