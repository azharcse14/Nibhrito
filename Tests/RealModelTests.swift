import Foundation
import Testing
import VoiceCore
@testable import Nibhrito

/// Needs TEST_RUNNER_LLM_PATH with a real .litertlm file. Prints the replies, because only a person can judge the Bangla.
@Test(.enabled(if: ProcessInfo.processInfo.environment["LLM_PATH"] != nil), .timeLimit(.minutes(5)))
func realModelReflects() async throws {
    let engine = LiteRTReplyEngine(), clock = ContinuousClock()
    let loading = try await clock.measure {
        try await engine.load(model: URL(filePath: try #require(ProcessInfo.processInfo.environment["LLM_PATH"])))
    }
    print("LLM loaded in \(loading)")

    // Stopping midway must leave the engine usable.
    var chunks = 0
    for try await _ in engine.generate("একটি লম্বা গল্প বলো।", config: Reflection.config) {
        chunks += 1
        if chunks == 3 { break }
    }
    #expect(chunks == 3)

    var valid = 0
    for text in [
        "আজ অফিসে নতুন প্রজেক্টের মিটিং ছিল। আমি আমার আইডিয়াটা বলতে চেয়েছিলাম কিন্তু সাহস পাইনি। বাসায় ফিরে মনে হলো বলা উচিত ছিল।",
        "সকালে মায়ের সঙ্গে ফোনে কথা হলো। মা বললেন বাড়ির আমগাছে এবার অনেক মুকুল এসেছে। অনেক দিন বাড়ি যাই না, খুব মনে পড়ছে।",
        "বৃষ্টিতে ভিজে বাসায় ফিরেছি। রিকশা পাইনি, কিন্তু হাঁটতে খারাপ লাগেনি।",
        // The longest prompt the app ever sends must still fit the context.
        Reflection.prompt(for: String(repeating: "আজ সকালে বাজারে গিয়ে অনেক পুরোনো বন্ধুর সঙ্গে দেখা হলো, আমরা চা খেলাম। ", count: 60)),
    ] {
        var reply = ""
        let time = try await clock.measure {
            for try await chunk in engine.generate(text, config: Reflection.config) { reply += chunk }
        }
        let reflection = Reflection(reply: reply)
        if reflection != nil { valid += 1 }
        print("LLM [\(time)] valid=\(reflection != nil): \(reply.replacing("\n", with: " "))")
    }
    #expect(valid > 0)
    await engine.unload()
}

@MainActor @Test(.enabled(if: ProcessInfo.processInfo.environment["LLM_PATH"] != nil), .timeLimit(.minutes(5)))
func realModelAnswers() async throws {
    let path = try #require(ProcessInfo.processInfo.environment["LLM_PATH"])
    let asker = Asker(model: LanguageModel { URL(filePath: path) })
    func entry(_ text: String, daysAgo: Double) -> Entry { Entry(transcript: text, createdAt: .now - daysAgo * 86400) }
    let diary = [
        entry("আজ চাকরির ইন্টারভিউ দিলাম। ভালো হয়েছে মনে হয়, তবে ইংরেজি প্রশ্নে একটু আটকে গিয়েছিলাম।", daysAgo: 20),
        entry("চাকরিটা পেয়ে গেছি! মাকে ফোন করে জানালাম, মা কেঁদে ফেলেছে।", daysAgo: 9),
        entry("সারাদিন বৃষ্টি। বাসায় খিচুড়ি রান্না করলাম।", daysAgo: 5),
        entry(String(repeating: "আজ বাজারে গিয়ে পুরোনো বন্ধুর সঙ্গে দেখা হলো, চা খেলাম। ", count: 90), daysAgo: 3),
    ]
    // The last question has a matching entry that does not hold the answer.
    for question in ["চাকরি নিয়ে কী বলেছিলাম?", "মা কেন কেঁদেছিল?", "বন্ধুর সঙ্গে কী করেছি?", "চাকরির বেতন কত?"] {
        let time = await ContinuousClock().measure {
            asker.ask(question, in: diary)
            while asker.phase == .answering { try? await Task.sleep(for: .milliseconds(50)) }
        }
        print("LLM [\(time)] \(question) -> \(asker.phase), \(asker.sources.count) sources: \(asker.answer.replacing("\n", with: " "))")
        #expect(asker.phase == .answered && !asker.sources.isEmpty)
    }
}
