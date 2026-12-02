#if DICTATE_MACOS_27_3_SDK
import ActivityKit
import Foundation

@available(macOS 27.3, *)
struct DictationAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let status: String
        let recording: Bool
    }
    let started: Date
}
#endif
