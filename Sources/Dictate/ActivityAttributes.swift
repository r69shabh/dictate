import Foundation

enum RecordingLink {
    static func details(_ session: UUID) -> URL {
        URL(string: "dictate-recorder://details/" + session.uuidString)!
    }

    static func copy(_ session: UUID) -> URL {
        URL(string: "dictate-recorder://copy/" + session.uuidString)!
    }

    static func stop(_ session: UUID) -> URL {
        URL(string: "dictate-recorder://stop/" + session.uuidString)!
    }

    static func stops(_ session: UUID, url: URL) -> Bool {
        url == stop(session)
    }
}

#if DICTATE_MACOS_27_3_SDK
import ActivityKit
@available(macOS 27.3, *)
struct DictationAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        let status: String
        let recording: Bool
        var levels: [UInt8] = []
        var finished = false
        var needsAttention = false
        var listeningSince: Date?
        var resultPreview: String?
        var resultSession: UUID?
        var problem: String?
        var copied: Bool?

        enum CodingKeys: String, CodingKey { case status, recording, levels, finished, needsAttention, listeningSince, resultPreview, resultSession, copied, problem }

        init(status: String, recording: Bool) {
            self.status = status
            self.recording = recording
        }

        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            status = try values.decode(String.self, forKey: .status)
            recording = try values.decode(Bool.self, forKey: .recording)
            levels = try values.decodeIfPresent([UInt8].self, forKey: .levels) ?? []
            finished = try values.decodeIfPresent(Bool.self, forKey: .finished) ?? false
            needsAttention = try values.decodeIfPresent(Bool.self, forKey: .needsAttention) ?? false
            listeningSince = try values.decodeIfPresent(Date.self, forKey: .listeningSince)
            resultPreview = try values.decodeIfPresent(String.self, forKey: .resultPreview)
            resultSession = try values.decodeIfPresent(UUID.self, forKey: .resultSession)
            copied = try values.decodeIfPresent(Bool.self, forKey: .copied)
            problem = try values.decodeIfPresent(String.self, forKey: .problem)
        }
    }
    let sessionID: String?
    let started: Date

    var stopURL: URL? {
        guard let sessionID, let id = UUID(uuidString: sessionID) else { return nil }
        return RecordingLink.stop(id)
    }
}
#endif
