import Foundation

public struct ReplyConfig: Sendable {
    public var system: String
    public var temperature: Double
    public var topK: Int
    public var topP: Double

    public init(system: String, temperature: Double, topK: Int, topP: Double) {
        self.system = system
        self.temperature = temperature
        self.topK = topK
        self.topP = topP
    }
}

public protocol ReplyEngine: Sendable {
    func load(model: URL) async throws
    func generate(_ prompt: String, config: ReplyConfig) -> AsyncThrowingStream<String, Error>
    func unload() async
}
