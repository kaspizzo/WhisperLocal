import Foundation

protocol Transcribing: Sendable {
    func ensureLoaded() async throws
    func preview(samples: [Float], language: String?) async throws -> String
    func transcribe(samples: [Float], language: String?) async throws -> String
}
