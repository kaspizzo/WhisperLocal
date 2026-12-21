import Combine

enum OverlayPhase: Equatable {
    case hidden
    case downloadingModel(progress: Double)
    case loadingModel
    case recording
    case transcribing
    case postProcessing
    case summarizing
    case injecting
    case error(String)
}

@MainActor
final class OverlayState: ObservableObject {
    @Published var phase: OverlayPhase = .hidden
    @Published var preview = ""
    @Published var heardSpeech = false
    @Published var countdown: Int?
    @Published var level: Float = 0
}
