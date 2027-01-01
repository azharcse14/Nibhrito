import Foundation

/// One entry of the bundled `models.json`.
public struct ModelSpec: Sendable, Decodable, Identifiable {
    public enum Kind: String, Sendable, Decodable { case asr, vad, llm }
    public enum Compression: String, Sendable, Decodable { case gzip }

    public let id: String
    public let type: Kind
    public let title: String
    public let url: URL
    public let mirrorUrl: URL?
    public let compressed: Compression?
    public let sizeBytes: Int64
    /// Hash of the file as downloaded, i.e. before decompression.
    public let sha256: String
    public let minRamGB: Int
    public let license: String
}

public enum ModelState: Sendable {
    case notInstalled, verifying
    case downloading(received: Int64, total: Int64)
    case installed(URL)
    case failed(String)
}

public protocol ModelStore: Sendable {
    var catalog: [ModelSpec] { get }
    func state(_ id: String) -> AsyncStream<ModelState>
    func recommended() -> ModelSpec?
    func download(_ id: String, wifiOnly: Bool) async throws
    func cancel(_ id: String) async
    func delete(_ id: String) async throws
    func importFile(_ id: String, from: URL) async throws
}
