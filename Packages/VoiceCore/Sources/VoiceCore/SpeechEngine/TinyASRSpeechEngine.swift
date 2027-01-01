import Foundation
import TinyASR

/// Native calls block, so the actor runs on its own queue instead of the shared thread pool.
public actor TinyASRSpeechEngine: SpeechEngine {
    private let queue = DispatchSerialQueue(label: "nibhrito.speech", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private let audio: any AudioSource
    private var model: Model?
    private var language = ""
    private var running: Task<Void, Never>?

    public init() { audio = Microphone() }
    init(audio: any AudioSource) { self.audio = audio }

    public func load(model: URL, vad: URL, language: String) throws {
        self.model = nil
        do {
            let loaded = try Model(asrURL: model, vadURL: vad, threads: Self.performanceCores)
            guard loaded.languages.contains(where: { $0.caseInsensitiveCompare(language) == .orderedSame }) else {
                throw SpeechEngineError.modelUnreadable
            }
            self.model = loaded
            self.language = language
        } catch { throw SpeechEngineError.modelUnreadable }
    }

    public nonisolated func listen() -> AsyncThrowingStream<SpeechEvent, Error> {
        AsyncThrowingStream { output in
            let task = Task { await begin(output) }
            output.onTermination = { _ in task.cancel() }
        }
    }

    /// The stream still delivers the remaining words and one `final` afterwards.
    public func stop() { audio.stop() }

    public func unload() { model = nil }

    private func begin(_ output: AsyncThrowingStream<SpeechEvent, Error>.Continuation) async {
        // One at a time: a cancelled recognition must release the microphone first.
        let previous = running
        let task = Task {
            await previous?.value
            do {
                try await recognize(output)
                output.finish()
            } catch { output.finish(throwing: error) }
        }
        running = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func recognize(_ output: AsyncThrowingStream<SpeechEvent, Error>.Continuation) async throws {
        guard let model else { throw SpeechEngineError.notLoaded }
        try Task.checkCancellation()
        let recognizer = try model.makeStreamingRecognizer(language: language)
        var transcript = Transcript()
        let samples = try audio.start()
        defer { audio.stop() }
        output.yield(.partial(""))
        for try await chunk in samples {
            if transcript.apply(try recognizer.push(chunk)) { output.yield(.partial(transcript.text)) }
        }
        try Task.checkCancellation()
        transcript.apply(try recognizer.finish())
        output.yield(.final(transcript.text))
    }

    private static let performanceCores: UInt32 = {
        var count: Int32 = 0
        var size = MemoryLayout<Int32>.size
        return sysctlbyname("hw.perflevel0.physicalcpu", &count, &size, nil, 0) == 0 && count > 0 ? UInt32(count) : 2
    }()
}

/// Folds TinyASR's events into the text heard so far.
struct Transcript {
    private var committed: [Word] = []
    private var provisional: [Word] = []

    var text: String { Word.render(committed + provisional).trimmingCharacters(in: .whitespacesAndNewlines) }

    /// Returns whether the text changed.
    @discardableResult mutating func apply(_ events: [RecognitionEvent]) -> Bool {
        let before = text
        for event in events {
            switch event.type {
            case "commit":
                committed += event.words ?? []
                provisional = []
            case "replace":
                committed = event.words ?? []
                provisional = []
            case "partial":
                provisional = (event.open ?? []) + (event.tail ?? [])
            default: break
            }
        }
        return text != before
    }
}
