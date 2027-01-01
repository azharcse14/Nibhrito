import Foundation

/// Downloads models with a URLSession that may be a background one, then verifies and installs them.
///
/// On disk, inside `directory`:
/// - `<name>`: installed and verified
/// - `staging/<name>.download`: fully received, not yet verified; picked up again at launch
/// - `staging/<name>.resume`: what is needed to continue a stopped download
///
/// `lock` guards `states`, `observers`, `stopping`, `installs` and `backgroundCompletion`.
public final class DownloadingModelStore: NSObject, ModelStore, @unchecked Sendable {
    /// Stored in the task itself, so it survives the app being killed.
    private struct Attempt: Codable {
        var id: String
        var wifiOnly: Bool
        var usesMirror = false
        var isResumed = false
    }

    private struct Resume: Codable {
        var attempt: Attempt
        var data: Data
    }

    public let catalog: [ModelSpec]
    private let directory: URL
    private let staging: URL
    private let physicalMemory: UInt64
    private let freeBytes: @Sendable (URL) -> Int64
    private var session: URLSession!
    private var reconnected: Task<Void, Never>!

    private let lock = NSLock()
    private var states: [String: ModelState] = [:]
    private var observers: [String: [UUID: AsyncStream<ModelState>.Continuation]] = [:]
    private var stopping: Set<String> = []
    private var installs = 0
    private var eventsDelivered = false
    private var backgroundCompletion: (@Sendable () -> Void)?

    public init(
        catalog: [ModelSpec],
        directory: URL = .applicationSupportDirectory.appending(path: "Models"),
        configuration: URLSessionConfiguration,
        physicalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory,
        freeBytes: @escaping @Sendable (URL) -> Int64 = DownloadingModelStore.availableBytes
    ) throws {
        self.catalog = catalog
        self.directory = directory
        self.physicalMemory = physicalMemory
        self.freeBytes = freeBytes
        staging = directory.appending(path: "staging")
        super.init()

        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        removeObsoleteFiles()
        for spec in catalog { states[spec.id] = stateOnDisk(spec) }

        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: queue)
        reconnected = Task { [weak self] in await self?.reconnect() }
    }

    public static func availableBytes(at url: URL) -> Int64 {
        let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage ?? 0
    }

    public var availableBytes: Int64 { freeBytes(directory) }

    /// Where the verified file is, or nil while it is missing or still arriving.
    public func installedURL(_ id: String) -> URL? {
        lock.withLock { if case .installed(let url) = states[id] { url } else { nil } }
    }

    public func isSuitable(_ spec: ModelSpec) -> Bool { spec.fits(physicalMemory: physicalMemory) }

    /// Call from the app delegate; `completion` runs once all events are handled and files installed.
    public func handleBackgroundEvents(completion: @escaping @Sendable () -> Void) {
        lock.withLock { backgroundCompletion = completion }
        finishBackgroundEventsIfIdle()
    }

    // MARK: ModelStore

    public func state(_ id: String) -> AsyncStream<ModelState> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let key = UUID()
            lock.withLock {
                observers[id, default: [:]][key] = continuation
                continuation.yield(states[id] ?? .notInstalled)
            }
            continuation.onTermination = { [weak self] _ in
                guard let self else { return }
                lock.withLock { _ = self.observers[id]?.removeValue(forKey: key) }
            }
        }
    }

    public func recommended() -> ModelSpec? {
        catalog.filter { $0.type == .llm && isSuitable($0) }.max { $0.minRamGB < $1.minRamGB }
    }

    public func download(_ id: String, wifiOnly: Bool) async throws {
        let spec = try spec(id)
        await reconnected.value
        guard freeBytes(directory) >= spec.requiredBytes else { throw ModelStoreError.noSpace }
        guard claim(id, as: .downloading(received: 0, total: spec.sizeBytes)) else { return }

        var attempt = Attempt(id: id, wifiOnly: wifiOnly)
        let saved = (try? Data(contentsOf: resumeURL(spec))).flatMap { try? JSONDecoder().decode(Resume.self, from: $0) }
        try? FileManager.default.removeItem(at: resumeURL(spec))
        // The network choice is baked into the resume data, so a changed choice starts over.
        if let saved, saved.attempt.wifiOnly == wifiOnly {
            attempt.usesMirror = saved.attempt.usesMirror
            attempt.isResumed = true
            start(session.downloadTask(withResumeData: saved.data), attempt, spec)
        } else {
            startFresh(attempt, spec)
        }
    }

    public func cancel(_ id: String) async {
        await reconnected.value
        for task in await session.allTasks where self.attempt(of: task)?.id == id {
            lock.withLock { _ = stopping.insert(id) }
            // The delegate receives the same resume data and stores it.
            await (task as? URLSessionDownloadTask)?.cancelByProducingResumeData()
        }
    }

    public func delete(_ id: String) async throws {
        let spec = try spec(id)
        await reconnected.value
        guard !isBusy(id) else { throw ModelStoreError.busy }
        for url in [installedURL(spec), resumeURL(spec), stagedURL(spec)] where FileManager.default.fileExists(atPath: url.path) {
            try FileManager.default.removeItem(at: url)
        }
        set(id, .notInstalled)
    }

    public func importFile(_ id: String, from source: URL) async throws {
        let spec = try spec(id)
        await reconnected.value
        guard freeBytes(directory) >= spec.requiredBytes else { throw ModelStoreError.noSpace }
        guard claim(id, as: .verifying) else { throw ModelStoreError.busy }
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        do {
            // Reject an obviously wrong file before copying gigabytes.
            let size = try source.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard size == Int(spec.sizeBytes) else { throw ModelStoreError.corrupted }
            try? FileManager.default.removeItem(at: stagedURL(spec))
            try FileManager.default.copyItem(at: source, to: stagedURL(spec))
            set(id, .installed(try install(spec)))
            try? FileManager.default.removeItem(at: resumeURL(spec))
        } catch {
            try? FileManager.default.removeItem(at: stagedURL(spec))
            let reason = error as? ModelStoreError ?? .storage
            set(id, .failed(reason.rawValue))
            throw reason
        }
    }

    // MARK: Files

    private func installedURL(_ spec: ModelSpec) -> URL { directory.appending(path: spec.fileName) }
    private func stagedURL(_ spec: ModelSpec) -> URL { staging.appending(path: spec.fileName + ".download") }
    private func resumeURL(_ spec: ModelSpec) -> URL { staging.appending(path: spec.fileName + ".resume") }

    private func stateOnDisk(_ spec: ModelSpec) -> ModelState {
        let url = installedURL(spec)
        return FileManager.default.fileExists(atPath: url.path) ? .installed(url) : .notInstalled
    }

    /// Drops models that the manifest no longer lists, and half-unpacked files.
    private func removeObsoleteFiles() {
        let keep = Set(catalog.flatMap { [installedURL($0), stagedURL($0), resumeURL($0), staging] }.map(\.lastPathComponent))
        for folder in [directory, staging] {
            let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
            for file in files where !keep.contains(file.lastPathComponent) { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// Verifies the staged file, unpacks it if needed, and moves it into place in one step.
    private func install(_ spec: ModelSpec) throws -> URL {
        let staged = stagedURL(spec), target = installedURL(spec)
        try ModelFile.verify(staged, sizeBytes: spec.sizeBytes, sha256: spec.sha256)
        var ready = staged
        if spec.compressed == .gzip {
            ready = staging.appending(path: spec.fileName + ".unpacked")
            try ModelFile.gunzip(staged, to: ready, expectedBytes: spec.unpackedBytes)
        }
        try? FileManager.default.removeItem(at: target)
        try FileManager.default.moveItem(at: ready, to: target)
        try? FileManager.default.removeItem(at: staged)
        return target
    }

    // MARK: State

    private func spec(_ id: String) throws -> ModelSpec {
        guard let spec = catalog.first(where: { $0.id == id }) else { throw ModelStoreError.unknownModel }
        return spec
    }

    private func set(_ id: String, _ state: ModelState) {
        lock.withLock {
            states[id] = state
            observers[id]?.values.forEach { $0.yield(state) }
        }
    }

    private func isBusy(_ id: String) -> Bool { lock.withLock { Self.isBusy(states[id]) } }

    private static func isBusy(_ state: ModelState?) -> Bool {
        switch state {
        case .downloading, .verifying: true
        default: false
        }
    }

    /// Moves to a busy state unless the model is already busy or installed.
    private func claim(_ id: String, as state: ModelState) -> Bool {
        lock.withLock {
            if Self.isBusy(states[id]) { return false }
            if case .installed = states[id] { return false }
            states[id] = state
            observers[id]?.values.forEach { $0.yield(state) }
            return true
        }
    }

    // MARK: Transfers

    private func attempt(of task: URLSessionTask) -> Attempt? {
        task.taskDescription.flatMap { try? JSONDecoder().decode(Attempt.self, from: Data($0.utf8)) }
    }

    private func startFresh(_ attempt: Attempt, _ spec: ModelSpec) {
        var attempt = attempt
        attempt.isResumed = false
        var request = URLRequest(url: attempt.usesMirror ? spec.mirrorUrl ?? spec.url : spec.url)
        request.allowsCellularAccess = !attempt.wifiOnly
        request.allowsExpensiveNetworkAccess = !attempt.wifiOnly
        start(session.downloadTask(with: request), attempt, spec)
    }

    private func start(_ task: URLSessionDownloadTask, _ attempt: Attempt, _ spec: ModelSpec) {
        task.taskDescription = (try? JSONEncoder().encode(attempt)).map { String(decoding: $0, as: UTF8.self) }
        // Speech files are small and make the app useful first.
        task.priority = spec.type == .llm ? URLSessionTask.lowPriority : URLSessionTask.highPriority
        task.resume()
    }

    private func reconnect() async {
        var running: Set<String> = []
        for task in await session.allTasks {
            guard let attempt = attempt(of: task), let spec = try? spec(attempt.id) else { task.cancel(); continue }
            running.insert(spec.id)
            _ = claim(spec.id, as: .downloading(received: task.countOfBytesReceived, total: spec.sizeBytes))
        }
        for spec in catalog where !running.contains(spec.id) && FileManager.default.fileExists(atPath: stagedURL(spec).path) {
            if claim(spec.id, as: .verifying) { finish(spec, Attempt(id: spec.id, wifiOnly: true)) }
        }
    }

    private func finish(_ spec: ModelSpec, _ attempt: Attempt) {
        lock.withLock { installs += 1 }
        set(spec.id, .verifying)
        Task.detached(priority: .utility) { [self] in
            do {
                set(spec.id, .installed(try install(spec)))
            } catch {
                try? FileManager.default.removeItem(at: stagedURL(spec))
                retryOrFail(spec, attempt, error as? ModelStoreError ?? .storage)
            }
            lock.withLock { installs -= 1 }
            finishBackgroundEventsIfIdle()
        }
    }

    private func retryOrFail(_ spec: ModelSpec, _ attempt: Attempt, _ reason: ModelStoreError) {
        guard spec.mirrorUrl != nil, !attempt.usesMirror, reason != .storage else {
            return set(spec.id, .failed(reason.rawValue))
        }
        var next = attempt
        next.usesMirror = true
        set(spec.id, .downloading(received: 0, total: spec.sizeBytes))
        startFresh(next, spec)
    }

    private func finishBackgroundEventsIfIdle() {
        let completion: (@Sendable () -> Void)? = lock.withLock {
            guard eventsDelivered, installs == 0, let completion = backgroundCompletion else { return nil }
            backgroundCompletion = nil
            eventsDelivered = false
            return completion
        }
        if let completion { DispatchQueue.main.async(execute: completion) }
    }
}

extension DownloadingModelStore: URLSessionDownloadDelegate {
    public func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didWriteData _: Int64,
                           totalBytesWritten received: Int64, totalBytesExpectedToWrite _: Int64) {
        guard let attempt = attempt(of: task), let spec = try? spec(attempt.id) else { return }
        set(spec.id, .downloading(received: received, total: spec.sizeBytes))
    }

    public func urlSession(_ session: URLSession, downloadTask task: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        guard let attempt = attempt(of: task), let spec = try? spec(attempt.id) else { return }
        let status = (task.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || status == 206 else {
            // Download links behind the redirect expire, so stale resume data ends here.
            if attempt.isResumed { startFresh(attempt, spec) } else { retryOrFail(spec, attempt, .network) }
            return
        }
        do {
            // The system deletes `location` as soon as this method returns.
            try? FileManager.default.removeItem(at: stagedURL(spec))
            try FileManager.default.moveItem(at: location, to: stagedURL(spec))
            finish(spec, attempt)
        } catch {
            set(spec.id, .failed(ModelStoreError.storage.rawValue))
        }
    }

    public func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error = error as? URLError, let attempt = attempt(of: task), let spec = try? spec(attempt.id) else { return }
        let stoppedByUser = lock.withLock { stopping.remove(spec.id) != nil }
        var canResume = false
        if let data = error.downloadTaskResumeData,
           let saved = try? JSONEncoder().encode(Resume(attempt: attempt, data: data)) {
            canResume = (try? saved.write(to: resumeURL(spec), options: .atomic)) != nil
        }
        if stoppedByUser {
            set(spec.id, .notInstalled)
        } else if error.code == .cancelled {
            // Typically the user swiped the app away.
            set(spec.id, .failed(ModelStoreError.interrupted.rawValue))
        } else if canResume {
            set(spec.id, .failed(ModelStoreError.network.rawValue))
        } else {
            retryOrFail(spec, attempt, .network)
        }
    }

    public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        lock.withLock { eventsDelivered = true }
        finishBackgroundEventsIfIdle()
    }
}
