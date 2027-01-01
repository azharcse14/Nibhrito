import Foundation
import Observation

/// Drives one entry: idle -> listening -> transcribed -> reflecting -> done.
@MainActor @Observable
public final class VoiceSession {
    public private(set) var state: VoiceSessionState = .idle
    /// Listening was requested but the microphone is not live yet.
    public private(set) var isPreparing = false

    @ObservationIgnored private let speech: any SpeechEngine
    @ObservationIgnored private var loaded: URL?
    @ObservationIgnored private var task: Task<Void, Never>?

    public init(speech: any SpeechEngine) { self.speech = speech }

    /// `onText` receives everything heard so far, again and again, until listening ends.
    public func start(model: URL, vad: URL, language: String, onText: @escaping @MainActor (String) -> Void) {
        guard state != .listening else { return }
        task?.cancel()  // speaking again matters more than a reflection still being written
        state = .listening
        isPreparing = true
        task = Task {
            var heard = ""
            do {
                if loaded != model {
                    try await speech.load(model: model, vad: vad, language: language)
                    loaded = model
                }
                try Task.checkCancellation()
                for try await event in speech.listen() {
                    guard !Task.isCancelled else { return }
                    isPreparing = false
                    switch event {
                    case .partial(let text), .final(let text): heard = text
                    }
                    if !heard.isEmpty { onText(heard) }
                }
                guard !Task.isCancelled else { return }
                end(heard.isEmpty ? .idle : .transcribed)
            } catch {
                guard !Task.isCancelled else { return }
                end(.failed((error as? SpeechEngineError ?? .audioUnavailable).rawValue))
            }
        }
    }

    /// Finishes the sentence and keeps the text.
    public func stop() async {
        guard state == .listening else { return }
        if isPreparing { cancel() } else { await speech.stop() }
    }

    /// Runs the work that follows saving. Anything newer replaces it.
    public func reflect(_ work: @escaping @MainActor () async -> Void) {
        guard state != .listening else { return }
        task?.cancel()
        state = .reflecting
        task = Task {
            await work()
            guard !Task.isCancelled else { return }
            end(.done)
        }
    }

    /// Ends at once. Text already passed to `onText` stays with the caller.
    public func cancel() {
        task?.cancel()
        end(.idle)
    }

    /// Clears the result of the last recording. Work in progress goes on.
    public func reset() { if state != .listening, state != .reflecting { state = .idle } }

    /// For memory warnings; the model is loaded again on the next start.
    public func releaseMemory() async {
        guard state != .listening else { return }
        loaded = nil
        await speech.unload()
    }

    private func end(_ state: VoiceSessionState) {
        task = nil
        isPreparing = false
        self.state = state
    }
}
