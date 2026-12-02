import Foundation
#if DICTATE_MACOS_27_3_SDK
import ActivityKit
#endif

@MainActor
final class MenuActivity {
    static var explanation: String {
        #if DICTATE_MACOS_27_3_SDK
        if #available(macOS 27.3, *) {
            return "Show a Live Activity while dictating. macOS places it in the menu bar or Dynamic Island on supported Macs."
        }
        #endif
        return "Show recording and insertion status beside the menu-bar waveform."
    }

    #if DICTATE_MACOS_27_3_SDK
    private var pending: Task<Void, Never>?
    private var activeID: String?
    private var cleanedUp = false
    private var lastPhase: Phase?
    private var lastEnabled = false
    private var lastStatus = ""

    @available(macOS 27.3, *)
    private nonisolated static func activity(withID id: String?) -> sending Activity<DictationAttributes>? {
        Activity<DictationAttributes>.activities.first { $0.id == id }
    }

    func sync(studio: Studio) {
        guard #available(macOS 27.3, *) else { return }
        let phase = studio.phase, enabled = studio.menuActivity, status = studio.status
        guard lastPhase != phase || lastEnabled != enabled || lastStatus != status else { return }
        lastPhase = phase
        lastEnabled = enabled
        lastStatus = status
        let previous = pending
        pending = Task {
            await previous?.value
            typealias Live = Activity<DictationAttributes>
            if !cleanedUp {
                for leftover in Live.activities { await leftover.end(nil, dismissalPolicy: .immediate) }
                cleanedUp = true
            }
            let activity = Self.activity(withID: activeID)
            let content = ActivityContent(state: DictationAttributes.ContentState(status: status, recording: phase == .listening),
                                          staleDate: nil)
            if enabled && [.preparing, .listening, .finishing].contains(phase) {
                if let activity {
                    await activity.update(content)
                } else {
                    do {
                        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                            studio.activityNotice = "Live Activities are disabled in macOS. Status appears beside the waveform."
                            studio.nativeActivityVisible = false
                            return
                        }
                        let activity = try Live.request(attributes: .init(started: .now), content: content, pushType: nil)
                        activeID = activity.id
                        studio.nativeActivityVisible = true
                        studio.activityNotice = ""
                    } catch {
                        studio.nativeActivityVisible = false
                        studio.activityNotice = "macOS couldn’t start a Live Activity. Status appears beside the waveform."
                    }
                }
            } else {
                if let activity {
                    let brieflyShowResult = enabled && [.done, .recover, .problem].contains(phase)
                    await activity.end(content, dismissalPolicy: brieflyShowResult ? .after(.now.addingTimeInterval(4)) : .immediate)
                }
                activeID = nil
                studio.nativeActivityVisible = false
                if !enabled { studio.activityNotice = "" }
            }
        }
    }

    func finish() async {
        guard #available(macOS 27.3, *) else { return }
        await pending?.value
        for activity in Activity<DictationAttributes>.activities {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
    }
    #else
    func sync(studio: Studio) {}
    func finish() async {}
    #endif
}
