import Foundation
#if DICTATE_MACOS_27_3_SDK
import ActivityKit
import OSLog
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
    private let logger = Logger(subsystem: "local.voiceflow.mac", category: "Live Activity")
    private var stateMonitor: Task<Void, Never>?
    private var lastSession: UUID?
    private var pending: Task<Void, Never>?
    private var activeID: String?
    private var cleanedUp = false
    private var lastPhase: Phase?
    private var lastEnabled = false
    private var lastStatus = ""
    private var lastMeterUpdate = ContinuousClock.now
    private var lastLevels: [UInt8] = []
    private var listeningSince: Date?
    private var announcedSession: UUID?
    private var meterUpdatePending = false
    private var waitingForVisibility = false

    @available(macOS 27.3, *)
    private nonisolated static func activity(withID id: String?) -> sending Activity<DictationAttributes>? {
        Activity<DictationAttributes>.activities.first { $0.id == id }
    }

    func sync(studio: Studio, refresh: Bool = false) {
        guard #available(macOS 27.3, *) else { return }
        let phase = studio.phase, enabled = studio.usesLiveActivity, status = studio.status
        let session = studio.session
        let changed = refresh || lastSession != session || lastPhase != phase || lastEnabled != enabled || lastStatus != status
        let now = ContinuousClock.now
        let samples = enabled && phase == .listening ? studio.meter : []
        if !changed {
            guard !samples.isEmpty, !meterUpdatePending, lastMeterUpdate.duration(to: now) >= .seconds(1) else { return }
        }
        let levels = samples.map { UInt8((min(1, max(0, $0)) * 31).rounded()) }
        guard changed || levels != lastLevels else { return }
        if phase == .listening && (lastPhase != .listening || lastSession != session) { listeningSince = .now }
        var state = DictationAttributes.ContentState(status: status, recording: phase == .listening)
        state.levels = levels
        state.listeningSince = listeningSince
        state.finished = phase == .done || (phase == .recover && studio.copied)
        state.needsAttention = phase == .recover || phase == .problem
        if phase == .done || phase == .recover, !studio.last.isEmpty {
            // ActivityKit limits the encoded state size. One grapheme can be many bytes.
            state.resultPreview = String(decoding: studio.last.prefix(100).utf8.prefix(512), as: UTF8.self)
            state.resultSession = studio.resultSession
            state.copied = studio.copied
        } else if phase == .problem {
            state.problem = studio.message
            state.resultSession = session
        }
        lastLevels = levels
        lastMeterUpdate = now
        if !changed { meterUpdatePending = true }
        lastSession = session
        lastPhase = phase
        lastEnabled = enabled
        lastStatus = status
        let previous = pending
        pending = Task {
            defer { if !changed { meterUpdatePending = false } }
            await previous?.value
            typealias Live = Activity<DictationAttributes>
            if !cleanedUp {
                for leftover in Live.activities { await leftover.end(nil, dismissalPolicy: .immediate) }
                cleanedUp = true
            }
            let activity = Self.activity(withID: activeID)
            let content = ActivityContent(state: state, staleDate: nil)
            if enabled && [.preparing, .listening, .finishing].contains(phase) {
                guard studio.phase == phase, studio.session == session, studio.usesLiveActivity else { return }
                // Retry once when capture starts, after an earlier preparation request.
                let canRetry = changed && phase == .listening && waitingForVisibility
                guard studio.activityNotice.isEmpty || canRetry else { return }
                if let activity, activity.attributes.sessionID == session.uuidString {
                    if phase == .listening && announcedSession != session {
                        announcedSession = session
                        await activity.update(content, alertConfiguration: .init(title: "Dictate", body: "Listening", sound: .default))
                    } else {
                        await activity.update(content)
                    }
                } else {
                    stateMonitor?.cancel()
                    if let activity { await activity.end(nil, dismissalPolicy: .immediate) }
                    do {
                        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
                            studio.activityNotice = "Live Activities are disabled in macOS. Use the dictation shortcut to stop."
                            return
                        }
                        let activity = try Live.request(attributes: .init(sessionID: session.uuidString, started: .now), content: content, pushType: nil)
                        activeID = activity.id
                        waitingForVisibility = false
                        if phase == .listening && announcedSession != session {
                            announcedSession = session
                            await activity.update(content, alertConfiguration: .init(title: "Dictate", body: "Listening", sound: .default))
                        }
                        stateMonitor = Task {
                            for await state in activity.activityStateUpdates {
                                guard !Task.isCancelled, studio.phase != .idle,
                                      studio.session == session || studio.resultSession == session else { return }
                                if state == .dismissed || state == .ended {
                                    studio.activityNotice = "The Live Activity closed. Use the dictation shortcut to stop."
                                    return
                                }
                            }
                        }
                        studio.activityNotice = ""
                    } catch ActivityAuthorizationError.visibility {
                        waitingForVisibility = true
                        studio.activityNotice = "macOS needs Dictate in front to start the Live Activity. The dictation shortcut still stops recording."
                    } catch {
                        waitingForVisibility = false
                        logger.error("ActivityKit request failed: \(String(describing: error), privacy: .public)")
                        studio.activityNotice = "macOS couldn’t start the Live Activity. Use the dictation shortcut to stop."
                    }
                }
            } else if enabled && [.done, .recover, .problem].contains(phase) {
                // Ended Live Activities can disappear immediately from the menu bar.
                // Keep the terminal state interactive until Studio dismisses it.
                guard studio.phase == phase, studio.session == session else { return }
                if let activity {
                    await activity.update(content)
                } else {
                    studio.activityNotice = "The Live Activity is unavailable. See the result in Transcript."
                }
            } else {
                stateMonitor?.cancel()
                waitingForVisibility = false
                if let activity {
                    await activity.end(nil, dismissalPolicy: .immediate)
                }
                activeID = nil
                if !enabled { studio.activityNotice = "" }
            }
        }
    }

    func becameActive(studio: Studio) {
        guard waitingForVisibility, studio.usesLiveActivity, studio.phase == .listening else { return }
        studio.activityNotice = ""
        sync(studio: studio, refresh: true)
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
    func becameActive(studio: Studio) {}
    func finish() async {}
    #endif
}
