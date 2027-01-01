import Foundation

/// Both cases carry everything heard since `listen()`, not just the new words.
public enum SpeechEvent: Sendable, Equatable {
    /// The first one is empty and means the microphone is live.
    case partial(String)
    /// Comes once, last.
    case final(String)
}

/// Raw values travel in `VoiceSessionState.failed`; the app turns them into text.
public enum SpeechEngineError: String, Error, Sendable {
    case notLoaded, modelUnreadable, audioUnavailable
}

public protocol SpeechEngine: Sendable {
    func load(model: URL, vad: URL, language: String) async throws
    func listen() -> AsyncThrowingStream<SpeechEvent, Error>
    func stop() async
    func unload() async
}
