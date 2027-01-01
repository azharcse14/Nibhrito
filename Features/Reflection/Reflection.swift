import Foundation
import VoiceCore

struct Reflection: Equatable, Sendable {
    var summary: String?
    var question: String
    var tags: [String] = []

    static let config = ReplyConfig(system: """
        তুমি একজন শান্ত, মনোযোগী শ্রোতা। ব্যবহারকারীর ডায়েরির লেখা পড়ে শুধু এই JSON দাও:
        {"summary":"সর্বোচ্চ ২ বাক্য","question":"একটি খোলা প্রশ্ন","tags":["সর্বোচ্চ ৩টি"]}
        নিয়ম: লেখায় যা নেই তা যোগ করবে না। উপদেশ, রোগ নির্ণয় বা বিচার করবে না। সহজ বাংলায় লেখো।
        """, temperature: 0.5, topK: 40, topP: 0.95)

    /// Models like to wrap JSON in prose or code fences, so this takes the outermost braces.
    init?(reply: String) {
        struct Reply: Decodable { var summary: String; var question: String; var tags: [String]? }
        guard let start = reply.firstIndex(of: "{"), let end = reply.lastIndex(of: "}"), start < end,
              let parsed = try? JSONDecoder().decode(Reply.self, from: Data(reply[start...end].utf8)) else { return nil }
        let clean = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines) }
        let summary = clean(parsed.summary), question = clean(parsed.question)
        // Seen from a real small model: the instructions' own placeholders, and the summary again as the question.
        guard !summary.isEmpty, question.hasSuffix("?"), question != summary,
              !summary.contains("সর্বোচ্চ ২ বাক্য"), !question.contains("একটি খোলা প্রশ্ন") else { return nil }
        self.summary = summary
        self.question = question
        tags = Array((parsed.tags ?? []).map { clean($0.replacingOccurrences(of: "#", with: "")) }
            .filter { !$0.isEmpty && $0.count <= 20 && !$0.contains("সর্বোচ্চ") }.prefix(3))
    }

    init(question: String) { self.question = question }

    /// ponytail: a character limit instead of counting tokens. Keeps the start and the end of a
    /// very long entry. Too long a prompt makes the engine throw, which ends in a bundled question.
    static func prompt(for text: String, limit: Int = 2400) -> String {
        text.count <= limit ? text : text.prefix(limit / 2) + "\n…\n" + text.suffix(limit / 2)
    }

    /// Asks at most twice, then falls back to a bundled question. Throws only when cancelled.
    static func make(for text: String, engine: (any ReplyEngine)?) async throws -> Reflection {
        if let engine {
            do {
                for _ in 0..<2 {
                    var reply = ""
                    for try await chunk in engine.generate(prompt(for: text), config: config) { reply += chunk }
                    try Task.checkCancellation()
                    if let reflection = Reflection(reply: reply) { return reflection }
                }
            } catch { try Task.checkCancellation() }
        }
        return Reflection(question: String(localized: bundledQuestions.randomElement()!))
    }

    static let bundledQuestions: [LocalizedStringResource] = [
        "আজকের কোন মুহূর্তটা মনে রাখতে চান?",
        "আজ কোন কাজটা আপনাকে একটু হালকা করেছে?",
        "এই মুহূর্তে আপনার শরীর কেমন লাগছে?",
        "আজ কার কথা সবচেয়ে বেশি মনে পড়েছে?",
        "কোন কথাটা আজ বলতে চেয়েও বলা হয়নি?",
        "আজ কী আপনাকে অবাক করেছে?",
        "আজকের দিনটা এক শব্দে কেমন ছিল, আর কেন?",
        "আজ কোন জিনিসটা যেমন ভেবেছিলেন তেমন হয়নি?",
        "আজ কিসের জন্য কৃতজ্ঞ লাগছে?",
        "কোন চিন্তাটা আজ বারবার ফিরে এসেছে?",
        "আজ নিজের কোন দিকটা ভালো লেগেছে?",
        "আজ কখন সবচেয়ে শান্ত ছিলেন?",
        "আগামীকালের কোন জিনিসটার জন্য অপেক্ষা করছেন?",
        "আজ কোন সিদ্ধান্তটা নিতে সময় লেগেছে?",
        "আজ কী আপনার শক্তি কমিয়ে দিয়েছে?",
        "এই লেখাটা পড়লে এক বছর পরে কী মনে হবে?",
        "আজ কোন শব্দ, গন্ধ বা দৃশ্য মনে গেঁথে আছে?",
        "আজ কার সঙ্গে কথা বলে ভালো লেগেছে?",
        "এখন আপনার সবচেয়ে বেশি কী দরকার?",
        "আজকের দিনটা আবার পেলে কী একই রাখতেন?",
    ]
}
