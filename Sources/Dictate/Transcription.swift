import AVFoundation
import Accelerate
import AudioToolbox
import CoreAudio
import Speech

struct FlowError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum EngineChoice: String, CaseIterable, Identifiable {
    case dictation = "Dictation"
    case speech = "Speech"
    var id: Self { self }
}

struct SpokenLanguage: Identifiable {
    let locale: Locale
    let engines: [EngineChoice]
    var id: String { locale.identifier(.bcp47) }
    var name: String { Locale.current.localizedString(forIdentifier: id) ?? id }
    var nativeName: String { locale.localizedString(forIdentifier: id) ?? name }

    func matches(_ query: String) -> Bool {
        let aliases = ["bn": "Bengali Bangla", "or": "Odia Oriya", "pa": "Punjabi Panjabi"]
        let alias = aliases[locale.language.languageCode?.identifier ?? ""] ?? ""
        let names = [name, nativeName, id, alias].joined(separator: " ")
        return query.split(whereSeparator: \.isWhitespace).allSatisfy {
            names.localizedStandardContains(String($0))
        }
    }

    static func catalog(dictation: [Locale], speech: [Locale]) -> [Self] {
        let dictationIDs = Set(dictation.map { $0.identifier(.bcp47) })
        let speechIDs = Set(speech.map { $0.identifier(.bcp47) })
        return dictationIDs.union(speechIDs).map { id in
            var engines: [EngineChoice] = []
            if dictationIDs.contains(id) { engines.append(.dictation) }
            if speechIDs.contains(id) { engines.append(.speech) }
            return Self(locale: Locale(identifier: id), engines: engines)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func available() async -> [Self] {
        async let dictation = DictationTranscriber.supportedLocales
        async let speech = SpeechTranscriber.supportedLocales
        return await catalog(dictation: dictation, speech: speech)
    }

    func recognizer(preferring choice: EngineChoice) -> EngineChoice {
        engines.contains(choice) ? choice : engines[0]
    }
}

struct AudioDevice: Identifiable {
    let id: AudioDeviceID
    let uid: String
    let name: String

    static func inputs() -> [AudioDevice] {
        var address = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var size: UInt32 = 0
        let system = AudioObjectID(kAudioObjectSystemObject)
        guard AudioObjectGetPropertyDataSize(system, &address, 0, nil, &size) == noErr else { return [] }
        var ids = [AudioDeviceID](repeating: 0, count: Int(size) / MemoryLayout<AudioDeviceID>.size)
        guard !ids.isEmpty, AudioObjectGetPropertyData(system, &address, 0, nil, &size, &ids) == noErr else { return [] }
        return ids.compactMap { id in
            var streams = AudioObjectPropertyAddress(mSelector: kAudioDevicePropertyStreams,
                mScope: kAudioObjectPropertyScopeInput, mElement: kAudioObjectPropertyElementMain)
            var bytes: UInt32 = 0
            guard AudioObjectGetPropertyDataSize(id, &streams, 0, nil, &bytes) == noErr, bytes > 0 else { return nil }
            func string(_ selector: AudioObjectPropertySelector) -> String? {
                var key = AudioObjectPropertyAddress(mSelector: selector, mScope: kAudioObjectPropertyScopeGlobal,
                                                     mElement: kAudioObjectPropertyElementMain)
                var result: Unmanaged<CFString>?
                var length = UInt32(MemoryLayout.size(ofValue: result))
                guard AudioObjectGetPropertyData(id, &key, 0, nil, &length, &result) == noErr else { return nil }
                return result?.takeRetainedValue() as String?
            }
            guard let name = string(kAudioObjectPropertyName), let uid = string(kAudioDevicePropertyDeviceUID) else { return nil }
            return AudioDevice(id: id, uid: uid, name: name)
        }
    }
}

enum Recognizer {
    case dictation(DictationTranscriber)
    case speech(SpeechTranscriber)

    static func make(_ choice: EngineChoice, locale: Locale) async throws -> Self {
        switch choice {
        case .dictation:
            if let supported = await DictationTranscriber.supportedLocale(equivalentTo: locale) {
                return .dictation(DictationTranscriber(locale: supported, contentHints: [],
                    transcriptionOptions: [.punctuation], reportingOptions: [.volatileResults], attributeOptions: []))
            }
        case .speech:
            if let supported = await SpeechTranscriber.supportedLocale(equivalentTo: locale) {
                return .speech(SpeechTranscriber(locale: supported, preset: .progressiveTranscription))
            }
        }
        throw FlowError("This recognizer does not support the selected language on this Mac. Try another language or recognizer in Settings.")
    }

    var module: any SpeechModule {
        switch self {
        case .speech(let speech): speech
        case .dictation(let dictation): dictation
        }
    }

    var moduleLocale: Locale {
        switch self {
        case .speech(let value): value.selectedLocales.first ?? .current
        case .dictation(let value): value.selectedLocales.first ?? .current
        }
    }

    @MainActor
    func read(_ update: (String) -> Void) async throws -> String {
        var segments = TranscriptSegments(locale: moduleLocale)
        switch self {
        case .speech(let speech):
            for try await result in speech.results {
                segments.set(start: result.range.start.seconds, end: result.range.end.seconds, final: result.isFinal, text: String(result.text.characters))
                update(segments.text)
            }
        case .dictation(let dictation):
            for try await result in dictation.results {
                segments.set(start: result.range.start.seconds, end: result.range.end.seconds, final: result.isFinal, text: String(result.text.characters))
                update(segments.text)
            }
        }
        return segments.text
    }
}

/// Map the input's speech range (-60…-10 dBFS) to the height of the meter.
func microphoneLevel(_ buffer: AVAudioPCMBuffer) -> Double {
    let count = Int(buffer.frameLength)
    guard count > 0 else { return 0 }
    var rms: Float = 0
    for channel in 0..<Int(buffer.format.channelCount) {
        var level: Float = 0
        if let floats = buffer.floatChannelData {
            vDSP_rmsqv(floats[channel], buffer.stride, &level, vDSP_Length(count))
        } else {
            let shorts = buffer.int16ChannelData
            let ints = buffer.int32ChannelData
            guard shorts != nil || ints != nil else { return 0 }
            var sum: Float = 0
            for frame in 0..<count {
                let i = frame * buffer.stride
                let value = shorts.map { Float($0[channel][i]) / 32768 } ?? Float(ints![channel][i]) / 2147483648
                sum += value * value
            }
            level = sqrt(sum / Float(count))
        }
        rms = max(rms, level)
    }
    guard rms > 0 else { return 0 }
    return min(1, max(0, (20 * log10(Double(rms)) + 60) / 50))
}

/// Core Audio otherwise maps just the first input channel into a mono recognizer.
func microphoneConverter(from input: AVAudioFormat, to output: AVAudioFormat) -> AVAudioConverter? {
    guard let converter = AVAudioConverter(from: input, to: output) else { return nil }
    if input.channelCount > 1 && output.channelCount == 1 { converter.downmix = true }
    return converter
}

// AVAudioEngine invokes this object only on the serial input-tap callback.
// The output buffer is newly allocated and belongs to the analyzer after yield.
private final class AudioTap: @unchecked Sendable {
    let converter: AVAudioConverter
    let input: AsyncStream<AnalyzerInput>.Continuation
    let onLevel: @Sendable (Double) -> Void
    let onError: @Sendable () -> Void

    init(_ converter: AVAudioConverter, input: AsyncStream<AnalyzerInput>.Continuation,
         onLevel: @escaping @Sendable (Double) -> Void, onError: @escaping @Sendable () -> Void) {
        self.converter = converter
        self.input = input
        self.onLevel = onLevel
        self.onError = onError
    }

    func receive(_ buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }
        onLevel(microphoneLevel(buffer))
        let format = converter.outputFormat
        let capacity = ceil(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 32
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(capacity)) else { onError(); return }
        var supplied = false
        var failure: NSError?
        let status = converter.convert(to: out, error: &failure) { _, flag in
            if supplied { flag.pointee = .noDataNow; return nil }
            supplied = true
            flag.pointee = .haveData
            return buffer
        }
        guard status != .error else { onError(); return }
        if out.frameLength > 0, case .dropped = input.yield(AnalyzerInput(buffer: out)) { onError() }
    }
}

@MainActor
final class Recording {
    private let engine = AVAudioEngine()
    private var analyzer: SpeechAnalyzer?
    private var continuation: AsyncStream<AnalyzerInput>.Continuation?
    private var reader: Task<String, Error>?
    private var hasTap = false

    func start(recognizer: Recognizer, vocabulary: [String], deviceUID: String,
               preview: @escaping @MainActor (String) -> Void,
               level: @escaping @MainActor @Sendable (Double) -> Void,
               failed: @escaping @MainActor @Sendable (String) -> Void) async throws {
        let node = engine.inputNode
        if !deviceUID.isEmpty {
            guard var id = AudioDevice.inputs().first(where: { $0.uid == deviceUID })?.id,
                  let unit = node.audioUnit,
                  AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global,
                                       0, &id, UInt32(MemoryLayout.size(ofValue: id))) == noErr
            else { throw FlowError("The selected microphone is unavailable. Choose another in Settings.") }
        }
        let native = node.outputFormat(forBus: 0)
        guard native.sampleRate > 0, native.channelCount > 0,
              let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [recognizer.module], considering: native),
              let converter = microphoneConverter(from: native, to: format) else {
            throw FlowError("No compatible microphone input is available.")
        }
        try Task.checkCancellation()
        let analyzer = SpeechAnalyzer(modules: [recognizer.module])
        self.analyzer = analyzer
        let (stream, input) = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(128))
        continuation = input
        // Queue the opening words while the on-device analyzer warms up.
        let tap = AudioTap(converter, input: input, onLevel: { value in Task { @MainActor in level(value) } },
                           onError: { Task { @MainActor in failed("Audio capture was interrupted.") } })
        node.installTap(onBus: 0, bufferSize: 2048, format: native) { @Sendable buffer, _ in tap.receive(buffer) }
        hasTap = true
        engine.prepare()
        try engine.start()
        let context = AnalysisContext()
        context.contextualStrings[.general] = vocabulary
        try await analyzer.setContext(context)
        try await analyzer.prepareToAnalyze(in: format)
        try Task.checkCancellation()
        reader = Task {
            do { return try await recognizer.read(preview) }
            catch { if !Task.isCancelled { failed(error.localizedDescription) }; throw error }
        }
        try await analyzer.start(inputSequence: stream)
        try Task.checkCancellation()
    }

    func stopCapture() {
        if hasTap {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
            hasTap = false
        }
        continuation?.finish()
        continuation = nil
    }

    func finish() async throws -> String {
        stopCapture()
        try await analyzer?.finalizeAndFinishThroughEndOfInput()
        return try await reader?.value ?? ""
    }

    func cancel() {
        stopCapture()
        reader?.cancel()
        if let analyzer { Task { await analyzer.cancelAndFinishNow() } }
    }
}
