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
    /// Size after decompression; nil when the file is used as downloaded.
    public let unpackedBytes: Int64?
    /// Hash of the file as downloaded, i.e. before decompression.
    public let sha256: String
    public let minRamGB: Int
    public let license: String

    /// Space to have free before starting: some slack, plus room to unpack.
    public var requiredBytes: Int64 { sizeBytes + sizeBytes / 5 + (unpackedBytes ?? 0) }

    /// `physicalMemory` reports less than the advertised size, hence the 10% tolerance.
    public func fits(physicalMemory: UInt64) -> Bool {
        Double(physicalMemory) >= Double(minRamGB) * 0.9 * 1_073_741_824
    }

    /// Carries part of the hash, so a changed manifest entry counts as not installed.
    var fileName: String {
        let source = compressed == nil ? url : url.deletingPathExtension()
        return "\(id)-\(sha256.prefix(8)).\(source.pathExtension)"
    }
}

public struct ModelManifest: Sendable, Decodable {
    public let schema: Int
    public let models: [ModelSpec]

    public static func load(_ url: URL) throws -> ModelManifest {
        let manifest = try JSONDecoder().decode(ModelManifest.self, from: Data(contentsOf: url))
        guard manifest.schema == 1 else { throw CocoaError(.fileReadUnknown) }
        return manifest
    }
}

/// Raw values travel in `ModelState.failed`; the app turns them into text.
public enum ModelStoreError: String, Error, Sendable {
    case unknownModel, busy, noSpace, network, interrupted, corrupted, storage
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
    /// Returns once the download has started; follow `state` for the outcome.
    func download(_ id: String, wifiOnly: Bool) async throws
    /// Stops a download but keeps what has arrived, so the next `download` resumes.
    func cancel(_ id: String) async
    func delete(_ id: String) async throws
    /// Accepts the same file the manifest's URL serves, still compressed if it is there.
    func importFile(_ id: String, from: URL) async throws
}
