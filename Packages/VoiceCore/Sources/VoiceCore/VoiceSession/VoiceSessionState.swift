public enum VoiceSessionState: Sendable, Equatable {
    case idle, listening, transcribed, reflecting, done
    case failed(String)
}
