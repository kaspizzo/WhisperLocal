import SwiftUI

struct OverlayView: View {
    @ObservedObject var state: OverlayState

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                indicator
                Text(label)
                    .font(.system(size: 13, weight: .medium, design: .rounded))
                    .lineLimit(1)
                if state.phase == .result {
                    Spacer()
                    Button("Kopieren") { state.copyResult?() }
                        .buttonStyle(.borderedProminent)
                    Button { state.dismissResult?() } label: { Image(systemName: "xmark") }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Verwerfen")
                }
                if state.phase == .recording, let seconds = state.countdown {
                    Spacer()
                    Text("Stops in \(seconds)s")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
            }
            if state.phase == .result {
                ScrollView {
                    Text(verbatim: state.result)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 62)
            } else if state.phase == .recording && !state.preview.isEmpty {
                Text(verbatim: state.preview)
                    .font(.system(size: 16))
                    .lineLimit(3)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .padding(.horizontal, 4)
    }

    @ViewBuilder private var indicator: some View {
        switch state.phase {
        case .downloadingModel(let progress):
            ProgressView(value: progress)
                .progressViewStyle(.circular)
                .controlSize(.small)
        case .loadingModel, .transcribing, .postProcessing, .summarizing:
            ProgressView().controlSize(.small)
        case .recording:
            Circle().fill(.red).frame(width: 10, height: 10)
                .scaleEffect(1 + CGFloat(min(state.level * 4, 1)))
                .animation(.easeOut(duration: 0.1), value: state.level)
        case .injecting:
            Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .result:
            Image(systemName: "doc.on.doc")
        case .error:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
        case .hidden:
            EmptyView()
        }
    }

    private var label: String {
        switch state.phase {
        case .hidden: return ""
        case .downloadingModel(let progress):
            return String(format: "Downloading model %.0f%%", progress * 100)
        case .loadingModel: return "Loading model\u{2026}"
        case .recording: return state.heardSpeech ? "Recording…" : "Listening…"
        case .transcribing: return "Transcribing\u{2026}"
        case .postProcessing: return "Cleaning up\u{2026}"
        case .summarizing: return "Summarizing…"
        case .injecting: return "Inserting"
        case .result: return "Diktat zum Kopieren"
        case .error(let msg): return msg
        }
    }
}
