import Foundation
import SwiftData
import SwiftUI

/// Picked by the user only; never inferred.
enum Mood: String, Codable, CaseIterable, Identifiable {
    case joyful, calm, neutral, sad, anxious

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .joyful: "আনন্দিত"
        case .calm: "শান্ত"
        case .neutral: "সাধারণ"
        case .sad: "বিষণ্ন"
        case .anxious: "উদ্বিগ্ন"
        }
    }

    var symbol: String {
        switch self {
        case .joyful: "sun.max"
        case .calm: "leaf"
        case .neutral: "circle"
        case .sad: "cloud.rain"
        case .anxious: "wind"
        }
    }
}

@Model
final class Entry {
    @Attribute(.unique) var id: UUID
    var createdAt: Date
    var editedAt: Date?
    var transcript: String
    var summary: String?
    var question: String?
    var mood: Mood?
    var tags: [String]

    init(transcript: String, mood: Mood? = nil, createdAt: Date = .now) {
        id = UUID()
        self.createdAt = createdAt
        self.transcript = transcript
        self.mood = mood
        tags = []
    }
}

struct MonthSection: Identifiable {
    let id: Date
    let entries: [Entry]
}

extension [Entry] {
    // ponytail: in-memory scan, move into a SwiftData predicate if thousands of entries feel slow
    func matching(search: String, mood: Mood?) -> [Entry] {
        let needle = search.trimmingCharacters(in: .whitespacesAndNewlines)
        return filter { entry in
            (mood == nil || entry.mood == mood)
                && (needle.isEmpty
                    || entry.transcript.localizedStandardContains(needle)
                    || entry.summary?.localizedStandardContains(needle) == true
                    || entry.tags.contains { $0.localizedStandardContains(needle) })
        }
    }

    /// Newest month first, newest entry first.
    func byMonth(calendar: Calendar = .current) -> [MonthSection] {
        Dictionary(grouping: self) { calendar.dateInterval(of: .month, for: $0.createdAt)!.start }
            .map { MonthSection(id: $0.key, entries: $0.value.sorted { $0.createdAt > $1.createdAt }) }
            .sorted { $0.id > $1.id }
    }
}
