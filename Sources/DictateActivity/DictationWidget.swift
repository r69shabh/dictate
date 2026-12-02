import SwiftUI
import WidgetKit
import ActivityKit

@main
struct DictationWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DictationAttributes.self) { context in
            HStack {
                glyph(context.state)
                Text(context.state.status)
                Spacer()
                if context.state.recording {
                    Text(context.attributes.started, style: .timer).monospacedDigit()
                    stopButton(context.attributes)
                }
            }.padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) { glyph(context.state) }
                DynamicIslandExpandedRegion(.center) { Text(context.state.status) }
                DynamicIslandExpandedRegion(.trailing) {
                    if context.state.recording { Text(context.attributes.started, style: .timer).monospacedDigit() }
                }
                DynamicIslandExpandedRegion(.bottom) {
                    if context.state.recording { stopButton(context.attributes) }
                }
            } compactLeading: {
                glyph(context.state)
            } compactTrailing: {
                if context.state.recording { Image(systemName: "waveform") } else { Text(context.state.status).lineLimit(1) }
            } minimal: {
                glyph(context.state)
            }
        }
    }

    @ViewBuilder private func stopButton(_ attributes: DictationAttributes) -> some View {
        if let id = attributes.sessionID {
            Button(intent: StopDictationIntent(sessionID: id)) {
                Label("Stop", systemImage: "stop.fill")
            }
        }
    }

    private func glyph(_ state: DictationAttributes.ContentState) -> some View {
        Image(systemName: state.recording ? "mic.fill" : "waveform").accessibilityLabel(state.status)
    }
}
