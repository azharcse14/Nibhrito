import Foundation

public enum SpeechEvent: Sendable, Equatable {
    case partial(String)
    case final(String)
}

public protocol SpeechEngine: Sendable {
    func load(model: URL, vad: URL, language: String) async throws
    func listen() -> AsyncThrowingStream<SpeechEvent, Error>
    func stop() async
    func unload() async
}
