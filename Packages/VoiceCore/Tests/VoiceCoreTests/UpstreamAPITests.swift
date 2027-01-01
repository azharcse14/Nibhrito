import Foundation
import LiteRTLM
import Testing
import TinyASR

// Pins the upstream calls that DECISIONS.md relies on. If a version bump changes
// either API, this file stops compiling or fails before any app code is touched.

private let missing = URL(fileURLWithPath: "/nonexistent/model")

@Test func tinyASRReadsVersion10ModelFiles() {
    #expect(Model.nativeVersion == 10)
}

@Test func tinyASRThrowsForMissingModel() {
    #expect(throws: TinyASRError.self) { try Model(asrURL: missing, vadURL: missing) }
}

@Test func liteRTLMThrowsForMissingModel() async throws {
    let engine = Engine(engineConfig: try EngineConfig(
        modelPath: missing.path, backend: .cpu(), cacheDir: NSTemporaryDirectory()))
    await #expect(throws: LiteRTLMError.self) { try await engine.initialize() }
}

/// Compile-time checks only: these paths need real model files (M3, M4).
private func speechAPI(model: Model, pcm: [Float]) throws -> [RecognitionEvent] {
    let session = try model.makeStreamingRecognizer(language: "bn")
    return try session.push(pcm) + session.finish()
}

private func replyAPI(modelPath: String) async throws {
    let engine = Engine(engineConfig: try EngineConfig(
        modelPath: modelPath, backend: .gpu, cacheDir: NSTemporaryDirectory()))
    try await engine.initialize()
    let conversation = try await engine.createConversation(with: ConversationConfig(
        systemMessage: Message("system"),
        samplerConfig: try SamplerConfig(topK: 40, topP: 0.95, temperature: 0.7)))
    for try await chunk in conversation.sendMessageStream(Message("prompt"), maxOutputTokens: 256) {
        _ = chunk.toString
    }
    try conversation.cancel()
    conversation.close()
}
