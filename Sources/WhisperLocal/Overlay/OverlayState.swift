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
    case result
    case error(String)
}

@MainActor
final class OverlayState: ObservableObject {
    @Published var phase: OverlayPhase = .hidden
    @Published var result = ""
    var copyResult: (() -> Void)?
    var dismissResult: (() -> Void)?
    @Published var preview = ""
    @Published var heardSpeech = false
    @Published var countdown: Int?
    @Published var level: Float = 0
}
