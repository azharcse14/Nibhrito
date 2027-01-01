import Foundation
import Observation
import SwiftData

/// Owns the encrypted on-disk diary. Every write is explicit, so a failure reaches the user.
@MainActor @Observable
final class DiaryStore {
    private(set) var container: ModelContainer?
    /// Unsaved text on the Today screen. Kept here so it survives a failed save.
    var draft = ""

    @ObservationIgnored private let directory: URL
    private var draftURL: URL { directory.appending(path: "draft.txt") }
    private var context: ModelContext {
        get throws {
            guard let container else { throw CocoaError(.fileReadNoPermission) }
            return container.mainContext
        }
    }

    init(directory: URL = .applicationSupportDirectory.appending(path: "Diary")) {
        self.directory = directory
    }

    /// Throws while the phone is locked, because the files are then unreadable. Safe to call again.
    func open() throws {
        guard container == nil else { return }
        let files = FileManager.default
        // New files inherit the folder's protection class, including SQLite's -wal and -shm.
        let protection: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.complete]
        try files.createDirectory(at: directory, withIntermediateDirectories: true, attributes: protection)
        try files.setAttributes(protection, ofItemAtPath: directory.path)
        var folder = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)

        let opened = try ModelContainer(for: Entry.self, configurations: ModelConfiguration(
            url: directory.appending(path: "diary.store"), cloudKitDatabase: .none))
        opened.mainContext.autosaveEnabled = false
        if draft.isEmpty, files.fileExists(atPath: draftURL.path) {
            draft = try String(contentsOf: draftURL, encoding: .utf8)
        }
        container = opened
    }

    @discardableResult func add(_ text: String, mood: Mood?) throws -> Entry {
        let context = try context
        let entry = Entry(transcript: text, mood: mood)
        context.insert(entry)
        try commit(context)
        return entry
    }

    /// Adds the answer to the reflective question below what is already there.
    func append(_ text: String, to entry: Entry) throws {
        entry.transcript += "\n\n" + text
        entry.editedAt = .now
        try commit(try context)
    }

    func reflect(_ reflection: Reflection, on entry: Entry) throws {
        entry.summary = reflection.summary
        entry.question = reflection.question
        entry.tags = reflection.tags
        try commit(try context)
    }

    func update(_ entry: Entry, text: String, mood: Mood?) throws {
        guard text != entry.transcript || mood != entry.mood else { return }
        if text != entry.transcript {
            // They described the old text.
            entry.summary = nil
            entry.question = nil
            entry.tags = []
        }
        entry.transcript = text
        entry.mood = mood
        entry.editedAt = .now
        try commit(try context)
    }

    func delete(_ entry: Entry) throws {
        let context = try context
        context.delete(entry)
        try commit(context)
    }

    func deleteEverything() throws {
        let context = try context
        for entry in try context.fetch(FetchDescriptor<Entry>()) { context.delete(entry) }
        try commit(context)
        draft = ""
        try persistDraft()
    }

    /// Called when the app leaves the screen, so a killed app does not lose typed text.
    func persistDraft() throws {
        guard container != nil else { return }
        if draft.isEmpty {
            if FileManager.default.fileExists(atPath: draftURL.path) {
                try FileManager.default.removeItem(at: draftURL)
            }
        } else {
            try Data(draft.utf8).write(to: draftURL, options: [.atomic, .completeFileProtection])
        }
    }

    private func commit(_ context: ModelContext) throws {
        do { try context.save() } catch {
            context.rollback()
            throw error
        }
    }
}
