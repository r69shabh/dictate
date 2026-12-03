import SwiftUI
import WidgetKit
import ActivityKit

private let recordingRed = Color(red: 1, green: 0.33, blue: 0.33)
private let panelColor = Color(white: 0.12)

private struct Waveform: View {
    let state: DictationAttributes.ContentState
    var compact = false

    var body: some View {
        let count = compact ? 15 : 21
        let activeCount = compact ? count : 15
        HStack(spacing: compact ? 1.25 : 2.5) {
            ForEach(0..<count, id: \.self) { index in
                let samples = state.levels
                let measured = state.recording && index < activeCount && !samples.isEmpty
                let sample = measured ? CGFloat(samples[index * (samples.count - 1) / (activeCount - 1)]) / 31 : 0
                let radius: CGFloat = compact ? 1.7 : 3
                Capsule()
                    .fill(state.recording ? (index < activeCount ? recordingRed : Color(white: 0.38)) : .white)
                    .frame(width: radius, height: radius + sqrt(min(1, sample)) * (compact ? 9 : 19))
            }
        }.accessibilityHidden(true)
    }
}

@main
struct DictationWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: DictationAttributes.self) { context in
            // WidgetKit supplies the material behind this menu-bar presentation.
            HStack(spacing: 10) {
                detail(context)
                Spacer(minLength: 0)
                action(context)
            }
            .padding(.horizontal, 12)
            .frame(maxWidth: .infinity, minHeight: 54)
            .activityBackgroundTint(panelColor)
            .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    detail(context)
                        .frame(minHeight: 40, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing, priority: 1) {
                    action(context)
                        .frame(minHeight: 40, alignment: .trailing)
                }
            } compactLeading: {
                if context.state.recording {
                    Waveform(state: context.state, compact: true)
                } else {
                    Text(context.state.status).font(.caption.weight(.medium)).foregroundStyle(.white)
                }
            } compactTrailing: {
                glyph(context.state)
            } minimal: {
                glyph(context.state)
            }
        }
        .supplementalActivityFamilies([.medium])
    }

    @ViewBuilder
    private func detail(_ context: ActivityViewContext<DictationAttributes>) -> some View {
        if context.state.recording {
            Waveform(state: context.state)
        } else {
            VStack(alignment: .leading, spacing: 2) {
                Text(context.state.status).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                if let preview = context.state.resultPreview {
                    Text(verbatim: preview).font(.caption).foregroundStyle(Color(white: 0.8))
                        .lineLimit(1).privacySensitive()
                } else if let problem = context.state.problem {
                    Text(verbatim: problem).font(.caption).foregroundStyle(Color(white: 0.8)).lineLimit(2)
                }
            }
        }
    }

    @ViewBuilder
    private func action(_ context: ActivityViewContext<DictationAttributes>) -> some View {
        if context.state.recording, let url = context.attributes.stopURL {
            HStack(spacing: 6) {
                Text(context.state.listeningSince ?? context.attributes.started, style: .timer)
                    .font(.system(size: 15, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(recordingRed).frame(width: 48, alignment: .trailing)
                Link(destination: url) {
                    Image(systemName: "stop.circle").font(.system(size: 36, weight: .medium))
                        .symbolRenderingMode(.palette).foregroundStyle(recordingRed, .white)
                        .frame(width: 40, height: 40)
                }.accessibilityLabel("Stop recording")
            }
        } else if context.state.problem != nil, let session = context.state.resultSession {
            Link(destination: RecordingLink.details(session)) {
                Image(systemName: "exclamationmark.circle")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
            }.accessibilityLabel("Open error details")
        } else if let session = context.state.resultSession {
            Link(destination: RecordingLink.copy(session)) {
                Image(systemName: context.state.copied == true ? "checkmark.circle.fill" : "doc.on.doc")
                    .font(.system(size: 20, weight: .medium)).foregroundStyle(.white)
                    .frame(width: 40, height: 40)
            }.accessibilityLabel(context.state.copied == true ? "Copied. Copy again" : "Copy transcript")
        } else {
            glyph(context.state)
        }
    }

    private func glyph(_ state: DictationAttributes.ContentState) -> some View {
        let symbol = state.recording ? "mic.fill" : state.finished ? "checkmark.circle.fill" :
            state.problem != nil ? "exclamationmark.circle" : state.resultSession != nil ? "doc.on.doc" :
            state.needsAttention ? "exclamationmark.circle" : "ellipsis"
        return Image(systemName: symbol)
            .foregroundStyle(state.recording ? Color.orange : .white)
            .accessibilityLabel(state.status)
    }
}
