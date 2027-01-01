import Foundation
import VoiceCore

/// The one loaded language model, shared by everything that needs it: two copies would not fit in memory.
@MainActor
final class LanguageModel {
    private let engine: any ReplyEngine
    private let installedModel: @MainActor () -> URL?
    private var loaded: URL?
    private var loading: Task<Bool, Never>?

    init(engine: any ReplyEngine = LiteRTReplyEngine(),
         installedModel: @escaping @MainActor () -> URL? = LanguageModel.bestInstalled) {
        self.engine = engine
        self.installedModel = installedModel
    }

    static func bestInstalled() -> URL? {
        let store = DownloadingModelStore.app
        return store.catalog.filter { $0.type == .llm }.sorted { $0.minRamGB > $1.minRamGB }
            .lazy.compactMap { store.installedURL($0.id) }.first
    }

    /// Loads if needed. Nil when no model is installed or it cannot be loaded.
    func ready() async -> (any ReplyEngine)? {
        guard let model = installedModel() else { return nil }
        if let loading { _ = await loading.value }
        if loaded == model { return engine }
        loaded = nil
        let task = Task { [engine] in (try? await engine.load(model: model)) != nil }
        loading = task
        let succeeded = await task.value
        loading = nil
        guard succeeded else { return nil }
        loaded = model
        return engine
    }

    /// For memory warnings and for leaving the screen; loaded again when next needed.
    func release() async {
        if let loading { _ = await loading.value }
        loaded = nil
        await engine.unload()
    }
}
