#if DICTATE_MACOS_27_3_SDK
import ActivityKit
import AppIntents
import Foundation

@available(macOS 27.3, *)
struct DictationAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let status: String
        let recording: Bool
    }
    let sessionID: String?
    let started: Date
}

@available(macOS 27.3, *)
struct StopDictationIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Stop Dictation"
    static let isDiscoverable = false
    @MainActor static var stop: ((String) -> Void)?
    @Parameter(title: "Recording") var sessionID: String

    init() {}
    init(sessionID: String) { self.sessionID = sessionID }

    @MainActor func perform() async throws -> some IntentResult {
        Self.stop?(sessionID)
        return .result()
    }
}
#endif
