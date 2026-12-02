import Foundation
#if DICTATE_MACOS_27_3_SDK
import ActivityKit
#endif

@MainActor
final class MenuActivity {
    static var supported: Bool {
        #if DICTATE_MACOS_27_3_SDK
        if #available(macOS 27.3, *) { return true }
        #endif
        return false
    }

    #if DICTATE_MACOS_27_3_SDK
    private var stateMonitor: Task<Void, Never>?
    private var lastSession: UUID?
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
        let phase = studio.phase, enabled = studio.usesLiveActivity, status = studio.status
        let session = studio.session
        guard lastSession != session || lastPhase != phase || lastEnabled != enabled || lastStatus != status else { return }
        lastSession = session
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
                guard studio.busy, studio.session == session, studio.usesLiveActivity, studio.activityNotice.isEmpty else { return }
                if let activity, activity.attributes.sessionID == session.uuidString {
                    await activity.update(content)
                } else {
                    stateMonitor?.cancel()
                    if let activity { await activity.end(nil, dismissalPolicy: .immediate) }
                    do {
                        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                            studio.activityNotice = "Live Activities are disabled in macOS. Using the floating bar for this recording."
                            return
                        }
                        let activity = try Live.request(attributes: .init(sessionID: session.uuidString, started: .now), content: content, pushType: nil)
                        activeID = activity.id
                        stateMonitor = Task {
                            for await state in activity.activityStateUpdates {
                                guard !Task.isCancelled, studio.busy, studio.session == session else { return }
                                if state == .dismissed || state == .ended {
                                    studio.activityNotice = "The Live Activity closed. Using the floating bar for this recording."
                                    return
                                }
                            }
                        }
                        studio.activityNotice = ""
                    } catch {
                        studio.activityNotice = "macOS couldn’t start a Live Activity. Using the floating bar for this recording."
                    }
                }
            } else {
                stateMonitor?.cancel()
                if let activity {
                    let brieflyShowResult = enabled && [.done, .recover, .problem].contains(phase)
                    await activity.end(content, dismissalPolicy: brieflyShowResult ? .after(.now.addingTimeInterval(4)) : .immediate)
                }
                activeID = nil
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
