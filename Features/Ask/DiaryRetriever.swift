import Foundation

/// Finds the entries that may answer a question, best first. Embeddings can replace the keyword version.
@MainActor protocol DiaryRetriever {
    func entries(for question: DiaryQuestion, in diary: [Entry], now: Date) -> [Entry]
}

struct KeywordRetriever: DiaryRetriever {
    static let limit = 5

    // ponytail: reads every entry per question; build an index if years of entries make this slow
    func entries(for question: DiaryQuestion, in diary: [Entry], now: Date = .now) -> [Entry] {
        guard question.period != nil || !question.keywords.isEmpty else { return [] }
        let keywords = question.keywords.map(BanglaText.stems)
        return diary.compactMap { entry -> (Entry, Double)? in
            if let period = question.period, !(period.start..<period.end).contains(entry.createdAt) { return nil }
            var score = 0.0
            if !keywords.isEmpty {
                let fields = [entry.transcript, entry.summary ?? "", entry.tags.joined(separator: " ")].map { text in
                    BanglaText.words(text).reduce(into: Set<String>()) { $0.formUnion(BanglaText.stems($1)) }
                }
                for keyword in keywords { score += Double(fields.count { !$0.isDisjoint(with: keyword) }) }
                guard score > 0 else { return nil }
            }
            // At most half a match, so recency only settles near ties.
            let days = max(0, now.timeIntervalSince(entry.createdAt)) / 86400
            return (entry, score + 0.5 * exp(-days / 90))
        }
        .sorted { $0.1 > $1.1 }
        .prefix(Self.limit).map(\.0)
    }
}
