import Foundation
import SwiftData
import Testing
@testable import Nibhrito

@MainActor struct DiaryTests {
    let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)

    /// Keep the result in a variable: entries die with their store.
    private func openStore() throws -> DiaryStore {
        let store = DiaryStore(directory: directory)
        try store.open()
        return store
    }

    private func entries(_ store: DiaryStore) throws -> [Entry] {
        try #require(store.container).mainContext.fetch(FetchDescriptor<Entry>(sortBy: [SortDescriptor(\.createdAt)]))
    }

    @Test func entrySurvivesReopening() throws {
        try openStore().add("আজ বৃষ্টি ছিল", mood: .calm)
        let reopened = try openStore()
        let saved = try entries(reopened)
        #expect(saved.map(\.transcript) == ["আজ বৃষ্টি ছিল"])
        #expect(saved.first?.mood == .calm)
        #expect(saved.first?.editedAt == nil)
    }

    @Test func editMarksEntryOnlyWhenChanged() throws {
        let store = try openStore()
        try store.add("এক", mood: nil)
        let entry = try #require(try entries(store).first)
        try store.update(entry, text: "এক", mood: nil)
        #expect(entry.editedAt == nil)
        try store.update(entry, text: "দুই", mood: .sad)
        #expect(entry.editedAt != nil)
        let reopened = try openStore()
        let saved = try #require(try entries(reopened).first)
        #expect(saved.transcript == "দুই")
        #expect(saved.mood == .sad)
    }

    @Test func deleteAndDeleteEverythingPersist() throws {
        let store = try openStore()
        for text in ["এক", "দুই", "তিন"] { try store.add(text, mood: nil) }
        try store.delete(try entries(store)[0])
        #expect(try entries(openStore()).count == 2)
        store.draft = "খসড়া"
        try store.persistDraft()
        try store.deleteEverything()
        let reopened = try openStore()
        #expect(try entries(reopened).isEmpty)
        #expect(reopened.draft.isEmpty)
    }

    @Test func draftSurvivesReopening() throws {
        let store = try openStore()
        store.draft = "অসমাপ্ত লেখা"
        try store.persistDraft()
        #expect(try openStore().draft == "অসমাপ্ত লেখা")
    }

    @Test func storeIsExcludedFromBackup() throws {
        _ = try openStore()
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test func unopenedStoreRefusesWrites() {
        #expect(throws: (any Error).self) { try DiaryStore(directory: directory).add("এক", mood: nil) }
    }

    @Test func groupsByMonthNewestFirst() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Asia/Dhaka"))
        let dates = ["2026-12-31T17:59:00Z", "2026-12-31T18:00:00Z", "2027-01-05T00:00:00Z"]
        let list = try dates.map { Entry(transcript: $0, createdAt: try Date($0, strategy: .iso8601)) }
        // 18:00 UTC is already January in Dhaka.
        #expect(list.byMonth(calendar: calendar).map { $0.entries.map(\.transcript) } == [[dates[2], dates[1]], [dates[0]]])
    }

    @Test func searchAndMoodFilterCombine() {
        let list = [Entry(transcript: "নতুন চাকরি", mood: .joyful), Entry(transcript: "চাকরি নিয়ে চিন্তা", mood: .anxious),
                    Entry(transcript: "বৃষ্টি", mood: .anxious)]
        #expect(list.matching(search: " চাকরি ", mood: nil).count == 2)
        #expect(list.matching(search: "চাকরি", mood: .anxious).map(\.transcript) == ["চাকরি নিয়ে চিন্তা"])
        #expect(list.matching(search: "", mood: nil).count == 3)
    }

    @Test func exportKeepsEverything() throws {
        let entry = Entry(transcript: "আজ ভালো দিন", mood: .calm, createdAt: Date(timeIntervalSince1970: 0))
        entry.summary = "সারাংশ"
        entry.question = "কেন?"
        entry.tags = ["কাজ"]
        let export = DiaryExport([entry])
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        #expect(try decoder.decode([DiaryExport.Item].self, from: export.json()) == export.items)
        let markdown = export.markdown(timeZone: .gmt)
        for part in ["## 1970-01-01 00:00:00", "আজ ভালো দিন", "> সারাংশ", "**কেন?**", "#কাজ"] {
            #expect(markdown.contains(part))
        }
    }
}

@MainActor struct AppLockTests {
    let defaults = UserDefaults(suiteName: UUID().uuidString)!

    init() { defaults.set(true, forKey: "setupDone") }

    @Test func doesNotLockBeforeSetup() {
        defaults.set(false, forKey: "setupDone")
        #expect(!AppLock(defaults: defaults) { false }.isLocked)
    }

    @Test func startsLockedAndUnlocksOnlyWithOwner() async {
        let denied = AppLock(defaults: defaults) { false }
        await denied.unlock()
        #expect(denied.isLocked && !denied.hasUnlocked)
        let allowed = AppLock(defaults: defaults) { true }
        await allowed.unlock()
        #expect(!allowed.isLocked && allowed.hasUnlocked)
    }

    @Test(arguments: [(59, false), (60, true)]) func locksAfterOneMinute(seconds: Int, locked: Bool) async {
        let lock = AppLock(defaults: defaults) { true }
        await lock.unlock()
        let start = ContinuousClock.now
        lock.didEnterBackground(now: start)
        lock.willEnterForeground(now: start + .seconds(seconds))
        #expect(lock.isLocked == locked)
    }

    @Test func turningOffNeedsOwnerAndPersists() async {
        let denied = AppLock(defaults: defaults) { false }
        await denied.setEnabled(false)
        #expect(denied.isEnabled)
        await AppLock(defaults: defaults) { true }.setEnabled(false)
        #expect(!AppLock(defaults: defaults) { false }.isLocked)
    }
}
