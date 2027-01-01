import Foundation
import Observation
import VoiceCore

/// Adds a summary and a question to an entry that is already saved.
@MainActor @Observable
final class Reflector {
    private(set) var entryID: UUID?

    @ObservationIgnored private let engine: any ReplyEngine
    @ObservationIgnored private let installedModel: @MainActor () -> URL?
    @ObservationIgnored private var loaded: URL?

    init(engine: any ReplyEngine = LiteRTReplyEngine(), installedModel: @escaping @MainActor () -> URL? = Reflector.bestInstalledModel) {
        self.engine = engine
        self.installedModel = installedModel
    }

    static func bestInstalledModel() -> URL? {
        let store = DownloadingModelStore.app
        return store.catalog.filter { $0.type == .llm }.sorted { $0.minRamGB > $1.minRamGB }
            .lazy.compactMap { store.installedURL($0.id) }.first
    }

    func reflect(on entry: Entry, in store: DiaryStore, session: VoiceSession) {
        // Checked here, in front of the only call that reaches the model.
        guard !DistressCheck.matches(entry.transcript) else { return }
        let text = entry.transcript, id = entry.id
        entryID = id
        session.reflect { [self] in
            defer { if entryID == id { entryID = nil } }
            guard let reflection = try? await Reflection.make(for: text, engine: await loadedEngine()) else { return }
            // The entry may have been edited or deleted meanwhile.
            guard !Task.isCancelled, entry.modelContext != nil, entry.transcript == text else { return }
            try? store.reflect(reflection, on: entry)
        }
    }

    /// For memory warnings and for leaving the screen; loaded again when next needed.
    func releaseMemory() async {
        loaded = nil
        await engine.unload()
    }

    private func loadedEngine() async -> (any ReplyEngine)? {
        guard let model = installedModel() else { return nil }
        if loaded != model {
            loaded = nil
            guard (try? await engine.load(model: model)) != nil else { return nil }
            loaded = model
        }
        return engine
    }
}
