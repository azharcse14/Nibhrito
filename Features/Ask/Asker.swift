import Foundation
import Observation
import VoiceCore

@MainActor @Observable
final class Asker {
    enum Phase: Equatable { case idle, answering, answered, sourcesOnly, notFound, support }

    private(set) var phase = Phase.idle
    private(set) var answer = ""
    private(set) var sources: [Entry] = []

    @ObservationIgnored private let model: LanguageModel
    @ObservationIgnored private let retriever: any DiaryRetriever
    @ObservationIgnored private var task: Task<Void, Never>?

    static let config = ReplyConfig(system: """
        শুধু নিচের লেখাগুলো থেকে উত্তর দাও। উত্তর না থাকলে বলো "লেখায় পাইনি"। প্রতিটি তথ্যের সঙ্গে তারিখ উল্লেখ করো।
        """, temperature: 0.3, topK: 40, topP: 0.95)

    init(model: LanguageModel, retriever: any DiaryRetriever = KeywordRetriever()) {
        self.model = model
        self.retriever = retriever
    }

    func ask(_ text: String, in diary: [Entry], now: Date = .now) {
        task?.cancel()
        answer = ""
        sources = []
        guard !DistressCheck.matches(text) else { return phase = .support }
        let question = DiaryQuestion(text, now: now)
        sources = retriever.entries(for: question, in: diary, now: now)
        guard !sources.isEmpty else { return phase = .notFound }

        // Entries that sound like self-harm are shown as sources but never sent to the model.
        let readable = sources.filter { !DistressCheck.matches($0.transcript) }
        guard !readable.isEmpty else { return phase = .sourcesOnly }
        let prompt = Self.prompt(text, question, readable)
        phase = .answering
        task = Task {
            var reply = ""
            if let engine = await model.ready(), !Task.isCancelled {
                do {
                    for try await chunk in engine.generate(prompt, config: Self.config) {
                        guard !Task.isCancelled else { return }
                        reply += chunk
                        answer = reply
                    }
                } catch {}  // whatever arrived stays on screen, above its sources
            }
            guard !Task.isCancelled else { return }
            phase = reply.isEmpty ? .sourcesOnly : .answered
        }
    }

    /// Keeps the sources and the part of the answer that is already there.
    func stop() {
        guard phase == .answering else { return }
        task?.cancel()
        phase = answer.isEmpty ? .sourcesOnly : .answered
    }

    func clear() {
        task?.cancel()
        phase = .idle
        answer = ""
        sources = []
    }

    /// ponytail: shares a character budget instead of counting tokens; 2400 is known to fit the context.
    static func prompt(_ text: String, _ question: DiaryQuestion, _ entries: [Entry], budget: Int = 2400) -> String {
        let keywords = question.keywords.map(BanglaText.stems)
        let style = Date.FormatStyle.dateTime.day().month(.wide).year().locale(Locale(identifier: "bn_BD"))
        // Short entries leave their unused share to the longer ones after them.
        var left = budget, excerpts: [(Date, String)] = []
        for (index, entry) in entries.sorted(by: { $0.transcript.count < $1.transcript.count }).enumerated() {
            let excerpt = excerpt(entry.transcript, keywords, limit: left / (entries.count - index))
            left -= excerpt.count
            excerpts.append((entry.createdAt, excerpt))
        }
        // Question first and entries named as the user's own words: with the real model, other
        // layouts often got "not found" although the answer was there. See DECISIONS.md.
        return "আমার প্রশ্ন: \(text.prefix(500))\n\nআমার ডায়েরিতে যা বলেছিলাম:\n\n"
            + excerpts.sorted { $0.0 < $1.0 }.map { "[\($0.0.formatted(style))]\n\($0.1)" }.joined(separator: "\n\n")
    }

    /// The part of a long entry around the first keyword.
    private static func excerpt(_ text: String, _ keywords: [Set<String>], limit: Int) -> String {
        guard text.count > limit else { return text }
        let words = text.split(whereSeparator: \.isWhitespace)
        let hit = words.first { word in
            BanglaText.words(String(word)).contains { form in keywords.contains { !$0.isDisjoint(with: BanglaText.stems(form)) } }
        }
        let position = hit.map { text.distance(from: text.startIndex, to: $0.startIndex) } ?? 0
        let start = min(max(0, position - limit / 3), text.count - limit)
        return (start > 0 ? "…" : "") + text.dropFirst(start).prefix(limit) + (start + limit < text.count ? "…" : "")
    }
}
