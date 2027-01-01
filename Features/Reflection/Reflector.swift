import Accessibility
import Foundation
import Observation
import VoiceCore

/// Adds a summary and a question to an entry that is already saved.
@MainActor @Observable
final class Reflector {
    private(set) var entryID: UUID?

    @ObservationIgnored private let model: LanguageModel

    init(model: LanguageModel) { self.model = model }

    func reflect(on entry: Entry, in store: DiaryStore, session: VoiceSession) {
        // Checked here, in front of the only call that reaches the model.
        guard !DistressCheck.matches(entry.transcript) else { return }
        let text = entry.transcript, id = entry.id
        entryID = id
        session.reflect { [self] in
            defer { if entryID == id { entryID = nil } }
            guard let reflection = try? await Reflection.make(for: text, engine: await model.ready()) else { return }
            // The entry may have been edited or deleted meanwhile.
            guard !Task.isCancelled, entry.modelContext != nil, entry.transcript == text else { return }
            try? store.reflect(reflection, on: entry)
            AccessibilityNotification.Announcement(reflection.question).post()
        }
    }
}
