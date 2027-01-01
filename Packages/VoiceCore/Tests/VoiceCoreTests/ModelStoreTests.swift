import CryptoKit
import Foundation
import Network
import Testing
@testable import VoiceCore

/// A loopback file server with range support. Sends slowly when asked, so a test can interrupt it.
private final class FileServer: @unchecked Sendable {
    private let listener = try! NWListener(using: .tcp, on: .any)
    private let queue = DispatchQueue(label: "server")
    private let files: [String: Data]
    private let slow: Bool
    private var seen: [String] = []
    private var connections: [NWConnection] = []  // a released connection drops unsent data
    var requests: [String] { queue.sync { seen } }
    var port: UInt16 { listener.port!.rawValue }

    init(_ files: [String: Data], slow: Bool = false) async {
        self.files = files
        self.slow = slow
        listener.newConnectionHandler = { [self] connection in
            connections.append(connection)
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { data, _, _, _ in
                self.respond(connection, String(decoding: data ?? Data(), as: UTF8.self))
            }
        }
        await withCheckedContinuation { ready in
            listener.stateUpdateHandler = { if case .ready = $0 { ready.resume() } }
            listener.start(queue: queue)
        }
    }

    func url(_ name: String) -> URL { URL(string: "http://127.0.0.1:\(port)/\(name)")! }

    private func respond(_ connection: NWConnection, _ request: String) {
        let path = String(request.split(separator: " ")[1].dropFirst())
        let range = request.split(separator: "\r\n").first { $0.lowercased().hasPrefix("range:") }
        let offset = range.flatMap { Int($0.split(separator: "=")[1].split(separator: "-")[0]) } ?? 0
        seen.append("\(path)@\(offset)")
        guard let file = files[path] else {
            return send(connection, Data("HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".utf8))
        }
        let status = range == nil ? "200 OK" : "206 Partial Content\r\nContent-Range: bytes \(offset)-\(file.count - 1)/\(file.count)"
        send(connection, Data("HTTP/1.1 \(status)\r\nContent-Length: \(file.count - offset)\r\nAccept-Ranges: bytes\r\nETag: \"1\"\r\nLast-Modified: Fri, 01 Jan 2027 00:00:00 GMT\r\nConnection: close\r\n\r\n".utf8))
        stream(connection, file, offset)
    }

    private func stream(_ connection: NWConnection, _ file: Data, _ offset: Int) {
        let end = min(offset + 65536, file.count)
        send(connection, file.subdata(in: offset..<end))
        guard end < file.count, connection.state == .ready else { return }
        queue.asyncAfter(deadline: .now() + (slow ? 0.02 : 0)) { self.stream(connection, file, end) }
    }

    /// Content-Length ends each response, so the connection can stay open.
    private func send(_ connection: NWConnection, _ data: Data) {
        connection.send(content: data, completion: .contentProcessed { _ in })
    }
}

private func sha(_ data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

@Suite(.timeLimit(.minutes(1))) struct ModelStoreTests {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
    let big = Data((0..<3_000_000).map { UInt8(truncatingIfNeeded: $0 &* 31 ^ ($0 >> 9)) })

    private func spec(_ url: URL, _ data: Data, id: String = "m", type: String = "llm", mirror: URL? = nil, sha256: String? = nil,
                      unpacked: Int? = nil, ram: Int = 3) throws -> ModelSpec {
        var json: [String: Any] = ["id": id, "type": type, "title": "t", "url": url.absoluteString, "sizeBytes": data.count,
                                   "sha256": sha256 ?? sha(data), "minRamGB": ram, "license": "MIT"]
        json["mirrorUrl"] = mirror?.absoluteString
        if let unpacked { json["compressed"] = "gzip"; json["unpackedBytes"] = unpacked }
        return try JSONDecoder().decode(ModelSpec.self, from: JSONSerialization.data(withJSONObject: json))
    }

    private func store(_ specs: ModelSpec..., memory: UInt64 = 8 << 30, free: Int64 = .max) throws -> DownloadingModelStore {
        try DownloadingModelStore(catalog: specs, directory: directory, configuration: .ephemeral,
                                  physicalMemory: memory, freeBytes: { _ in free })
    }

    /// Waits for the next state that is neither busy nor the starting one.
    private func outcome(_ store: DownloadingModelStore) async -> ModelState? {
        for await state in store.state("m") {
            switch state {
            case .installed, .failed: return state
            default: continue
            }
        }
        return nil
    }

    private func files() throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: directory.path).filter { $0 != "staging" }
    }

    @Test func installsVerifiedFileAndRemembersIt() async throws {
        let server = await FileServer(["m.litertlm": big])
        let spec = try spec(server.url("m.litertlm"), big)
        let first = try store(spec)
        try await first.download("m", wifiOnly: false)
        guard case .installed(let url) = await outcome(first) else { Issue.record("not installed"); return }
        #expect(try Data(contentsOf: url) == big)
        #expect(url.pathExtension == "litertlm")
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
        guard case .installed = await outcome(try store(spec)) else { Issue.record("forgotten after relaunch"); return }
        try await first.delete("m")
        #expect(try files().isEmpty)
    }

    @Test func rejectsWrongHash() async throws {
        let server = await FileServer(["m.litertlm": big])
        let store = try store(spec(server.url("m.litertlm"), big, sha256: String(repeating: "0", count: 64)))
        try await store.download("m", wifiOnly: false)
        guard case .failed("corrupted") = await outcome(store) else { Issue.record("accepted"); return }
        #expect(try files().isEmpty)
    }

    @Test func stoppedDownloadResumesWhereItWas() async throws {
        let server = await FileServer(["m.litertlm": big], slow: true)
        let spec = try spec(server.url("m.litertlm"), big)
        let first = try store(spec)
        try await first.download("m", wifiOnly: false)
        for await state in first.state("m") {
            if case .downloading(let received, _) = state, received > 300_000 { break }
        }
        await first.cancel("m")
        for await state in first.state("m") { if case .notInstalled = state { break } }

        // A new instance stands in for a relaunched app.
        let second = try store(spec)
        try await second.download("m", wifiOnly: false)
        guard case .installed(let url) = await outcome(second) else { Issue.record("not installed"); return }
        #expect(try Data(contentsOf: url) == big)
        let offsets = server.requests.compactMap { Int($0.split(separator: "@")[1]) }
        #expect(offsets.count == 2 && offsets[0] == 0 && offsets[1] > 0)
    }

    @Test func fallsBackToMirror() async throws {
        let server = await FileServer(["mirror.litertlm": big])
        let store = try store(spec(server.url("gone.litertlm"), big, mirror: server.url("mirror.litertlm")))
        try await store.download("m", wifiOnly: false)
        guard case .installed = await outcome(store) else { Issue.record("not installed"); return }
        #expect(server.requests == ["gone.litertlm@0", "mirror.litertlm@0"])
    }

    @Test func reportsMissingFile() async throws {
        let server = await FileServer([:])
        let store = try store(spec(server.url("gone.litertlm"), big))
        try await store.download("m", wifiOnly: false)
        guard case .failed("network") = await outcome(store) else { Issue.record("no failure"); return }
    }

    @Test func verifiesFileLeftByKilledApp() async throws {
        let spec = try spec(URL(string: "http://127.0.0.1:1/m.litertlm")!, big)
        let staging = directory.appending(path: "staging")
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        try big.write(to: staging.appending(path: spec.fileName + ".download"))
        guard case .installed = await outcome(try store(spec)) else { Issue.record("not installed"); return }
    }

    @Test func importsGzipAndUnpacks() async throws {
        // gzip of "hello\n"
        let gz = try #require(Data(base64Encoded: "H4sIAAAAAAAAA8tIzcnJ5wIAIDA6NgYAAAA="))
        let source = URL.temporaryDirectory.appending(path: UUID().uuidString)
        try gz.write(to: source)
        let store = try store(spec(URL(string: "https://example.com/a.tzf.gz")!, gz, unpacked: 6))
        try await store.importFile("m", from: source)
        guard case .installed(let url) = await outcome(store) else { Issue.record("not installed"); return }
        #expect(try String(contentsOf: url, encoding: .utf8) == "hello\n")
        #expect(url.pathExtension == "tzf")
        #expect(try files() == [url.lastPathComponent])
    }

    @Test func importRejectsWrongFile() async throws {
        let source = URL.temporaryDirectory.appending(path: UUID().uuidString)
        var wrong = big
        wrong[0] ^= 1
        try wrong.write(to: source)
        let store = try store(spec(URL(string: "https://example.com/a.litertlm")!, big))
        await #expect(throws: ModelStoreError.corrupted) { try await store.importFile("m", from: source) }
        #expect(try files().isEmpty)
    }

    @Test func refusesWithoutSpace() async throws {
        let spec = try spec(URL(string: "https://example.com/a.litertlm")!, big)
        let store = try store(spec, free: spec.requiredBytes - 1)
        await #expect(throws: ModelStoreError.noSpace) { try await store.download("m", wifiOnly: false) }
    }

    // Typical readings of phones sold as 4, 6 and 8 GB.
    @Test(arguments: [(3.7, nil), (5.5, "mid"), (7.4, "best")] as [(Double, String?)])
    func recommendsLargestModelThatFits(gib: Double, expected: String?) throws {
        let url = URL(string: "https://example.com/a.litertlm")!
        let store = try store(spec(url, big, id: "asr", type: "asr"), spec(url, big, id: "mid", ram: 6), spec(url, big, id: "best", ram: 8),
                              memory: UInt64(gib * 1_073_741_824))
        #expect(store.recommended()?.id == expected)
    }

    @Test func bundledManifestIsComplete() throws {
        let root = (0..<5).reduce(URL(filePath: #filePath)) { url, _ in url.deletingLastPathComponent() }
        let manifest = try ModelManifest.load(root.appending(path: "App/models.json"))
        #expect(manifest.models.map(\.id) == ["asr-bn", "vad", "llm-mid", "llm-best"])
        for model in manifest.models {
            #expect(model.sha256.count == 64 && model.sizeBytes > 0)
            #expect(model.url.scheme == "https" && !model.url.path.contains("/main/"))
            #expect((model.compressed == nil) == (model.unpackedBytes == nil))
        }
    }
}
