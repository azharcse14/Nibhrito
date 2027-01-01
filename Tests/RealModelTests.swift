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
