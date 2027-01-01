import Foundation
import LiteRTLM

public enum ReplyEngineError: Error, Sendable { case notLoaded }

/// One conversation per reply: a cancelled LiteRT-LM conversation cannot be used again.
public actor LiteRTReplyEngine: ReplyEngine {
    /// Context size. Both catalog models support at least this much.
    public static let contextTokens = 4096

    // Native calls block, so they stay off the shared thread pool.
    private let queue = DispatchSerialQueue(label: "nibhrito.reply", qos: .userInitiated)
    public nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    private var engine: Engine?
    private var running: Task<Void, Never>?
    private let maxOutputTokens: Int

    public init(maxOutputTokens: Int = 512) { self.maxOutputTokens = maxOutputTokens }

    public func load(model: URL) async throws {
        engine = nil
        do { engine = try await Self.start(model, .gpu) } catch {
            try Task.checkCancellation()
            engine = try await Self.start(model, .cpu())
        }
    }

    public nonisolated func generate(_ prompt: String, config: ReplyConfig) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { output in
            let task = Task { await begin(prompt, config, output) }
            output.onTermination = { _ in task.cancel() }
        }
    }

    public func unload() async {
        running?.cancel()
        await running?.value
        engine = nil
    }

    private static func start(_ model: URL, _ backend: Backend) async throws -> Engine {
        let engine = Engine(engineConfig: try EngineConfig(
            modelPath: model.path, backend: backend, maxNumTokens: contextTokens, cacheDir: NSTemporaryDirectory()))
        try await engine.initialize()
        return engine
    }

    private func begin(_ prompt: String, _ config: ReplyConfig, _ output: AsyncThrowingStream<String, Error>.Continuation) async {
        let previous = running
        let task = Task {
            await previous?.value
            do {
                try await reply(prompt, config, output)
                output.finish()
            } catch { output.finish(throwing: error) }
        }
        running = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
    }

    private func reply(_ prompt: String, _ config: ReplyConfig, _ output: AsyncThrowingStream<String, Error>.Continuation) async throws {
        try Task.checkCancellation()
        guard let engine else { throw ReplyEngineError.notLoaded }
        let conversation = try await engine.createConversation(with: ConversationConfig(
            systemMessage: Message(config.system),
            // The default seed is fixed, which would make every retry repeat the same answer.
            samplerConfig: try SamplerConfig(topK: config.topK, topP: Float(config.topP), temperature: Float(config.temperature),
                                             seed: Int.random(in: 1...Int(Int32.max)))))
        defer { conversation.close() }
        let chunks = conversation.sendMessageStream(Message(prompt), maxOutputTokens: maxOutputTokens)
        try await withTaskCancellationHandler {
            for try await chunk in chunks {
                let text = chunk.toString
                if !text.isEmpty { output.yield(text) }
            }
        } onCancel: {
            // Ending the Swift stream alone would leave the native side generating.
            try? conversation.cancel()
        }
        try Task.checkCancellation()
    }
}
