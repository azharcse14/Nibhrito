import Foundation
import SwiftData
import Testing
import VoiceCore
@testable import Nibhrito

/// Answers with the given replies in order; "hang" never answers.
actor FakeReply: ReplyEngine {
    private var replies: [String]
    private(set) var prompts: [String] = []
    private let failsToLoad: Bool
    init(_ replies: String..., failsToLoad: Bool = false) { self.replies = replies; self.failsToLoad = failsToLoad }
    func load(model: URL) throws { if failsToLoad { throw CocoaError(.fileReadUnknown) } }
    nonisolated func generate(_ prompt: String, config: ReplyConfig) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { output in
            Task {
                let reply = await next(prompt)
                if reply == "hang" { return }
                if reply == "throw" { return output.finish(throwing: CocoaError(.fileReadUnknown)) }
                for character in reply { output.yield(String(character)) }
                output.finish()
            }
        }
    }
    private func next(_ prompt: String) -> String { prompts.append(prompt); return replies.isEmpty ? "throw" : replies.removeFirst() }
    func unload() {}
}

private actor NoSpeech: SpeechEngine {
    func load(model: URL, vad: URL, language: String) {}
    nonisolated func listen() -> AsyncThrowingStream<SpeechEvent, Error> { .init { $0.finish() } }
    func stop() {}
    func unload() {}
}

private let good = #"{"summary":"বৃষ্টির দিন ছিল।","question":"কেমন লেগেছিল?","tags":["বৃষ্টি"]}"#
@MainActor private var bundled: [String] { Reflection.bundledQuestions.map { String(localized: $0) } }

@MainActor @Suite(.timeLimit(.minutes(1))) struct ReflectionTests {
    @Test func parsesWrappedJSONAndLimitsTags() {
        let reply = "অবশ্যই!\n```json\n" + ##"{"summary":" ক ","question":"খ?","tags":["#এক","","দুই","তিন","চার"]}"## + "\n```"
        let reflection = Reflection(reply: reply)
        #expect(reflection?.summary == "ক" && reflection?.question == "খ?" && reflection?.tags == ["এক", "দুই", "তিন"])
    }

    @Test(arguments: ["", "ভালো", "{", "}{", #"{"summary":"ক"}"#, #"{"summary":"","question":"খ?"}"#, #"{"summary":"ক","question":" "}"#,
                      #"{"summary":"ক?","question":"ক?"}"#, #"{"summary":"ক","question":"বিবৃতি।"}"#,
                      #"{"summary":"সর্বোচ্চ ২ বাক্য","question":"একটি খোলা প্রশ্ন","tags":["সর্বোচ্চ ৩টি"]}"#])
    func rejectsBrokenReplies(reply: String) { #expect(Reflection(reply: reply) == nil) }

    @Test func longEntryKeepsBothEnds() {
        let prompt = Reflection.prompt(for: "শুরু" + String(repeating: "ক", count: 5000) + "শেষ")
        #expect(prompt.count < 2500 && prompt.hasPrefix("শুরু") && prompt.hasSuffix("শেষ"))
    }

    /// Runs the whole path on a real store and returns the entry as read back from disk.
    private func run(_ engine: FakeReply, text: String = "আজ বৃষ্টি ছিল", installed: Bool = true) async throws -> (String?, String?, [String]) {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let store = DiaryStore(directory: directory)
        try store.open()
        let entry = try store.add(text, mood: nil)
        let session = VoiceSession(speech: NoSpeech())
        Reflector(model: LanguageModel(engine: engine) { installed ? URL(filePath: "/model") : nil }).reflect(on: entry, in: store, session: session)
        while session.state == .reflecting { await Task.yield() }
        let reopened = DiaryStore(directory: directory)
        try reopened.open()
        let saved = try #require(try reopened.container?.mainContext.fetch(FetchDescriptor<Entry>()).first)
        #expect(saved.transcript == text)
        return (saved.summary, saved.question, saved.tags)
    }

    @Test func savesReflection() async throws {
        let (summary, question, tags) = try await run(FakeReply(good))
        #expect(summary == "বৃষ্টির দিন ছিল।" && question == "কেমন লেগেছিল?" && tags == ["বৃষ্টি"])
    }

    @Test func retriesOnceOnBrokenJSON() async throws {
        let engine = FakeReply("না", good)
        #expect(try await run(engine).1 == "কেমন লেগেছিল?")
        #expect(await engine.prompts.count == 2)
    }

    @Test func brokenTwiceFallsBack() async throws {
        let engine = FakeReply("না", "না", good)
        let (summary, question, _) = try await run(engine)
        #expect(summary == nil && bundled.contains(question ?? ""))
        #expect(await engine.prompts.count == 2)
    }

    @Test func everyOtherFailureFallsBack() async throws {
        #expect(bundled.contains(try await run(FakeReply("throw")).1 ?? ""))
        #expect(bundled.contains(try await run(FakeReply(good, failsToLoad: true)).1 ?? ""))
        let unused = FakeReply(good)
        #expect(bundled.contains(try await run(unused, installed: false).1 ?? ""))
        #expect(await unused.prompts.isEmpty)
    }

    @Test func distressNeverReachesTheModel() async throws {
        let engine = FakeReply(good)
        let (summary, question, _) = try await run(engine, text: "আমি আর বাঁচতে চাই না")
        #expect(summary == nil && question == nil)
        #expect(await engine.prompts.isEmpty)
    }

    @Test func killedWhileReflectingKeepsTranscript() async throws {
        let directory = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let store = DiaryStore(directory: directory)
        try store.open()
        let entry = try store.add("আজ বৃষ্টি ছিল", mood: nil)
        let engine = FakeReply("hang"), session = VoiceSession(speech: NoSpeech())
        Reflector(model: LanguageModel(engine: engine) { URL(filePath: "/model") }).reflect(on: entry, in: store, session: session)
        while await engine.prompts.isEmpty { await Task.yield() }
        #expect(session.state == .reflecting)
        let relaunched = DiaryStore(directory: directory)
        try relaunched.open()
        #expect(try relaunched.container?.mainContext.fetch(FetchDescriptor<Entry>()).map(\.transcript) == ["আজ বৃষ্টি ছিল"])
        session.cancel()
    }

    @Test func editedTextDropsItsReflection() throws {
        let store = DiaryStore(directory: URL.temporaryDirectory.appending(path: UUID().uuidString))
        try store.open()
        let entry = try store.add("এক", mood: nil)
        try store.reflect(Reflection(reply: good)!, on: entry)
        try store.append("উত্তর", to: entry)
        #expect(entry.transcript == "এক\n\nউত্তর" && entry.question != nil)
        try store.update(entry, text: "দুই", mood: nil)
        #expect(entry.summary == nil && entry.question == nil && entry.tags.isEmpty)
    }
}

struct DistressCheckTests {
    @Test(arguments: [
        "আমি আর বাঁচতে চাই না", "মাঝে মাঝে মরে যেতে ইচ্ছে করে", "আত্মহত্যার কথা ভাবছি", "আত্ম\u{200C}হত্যা", "নিজেকে শেষ করে দিতে মন চায়",
        "বেঁচে থাকার কোনো মানে নেই", "গলায় দড়ি দেব", "মরতে চাই।", "মনে হয় মরে গেলেই ভালো হতো", "নিজের হাত কাটতে ইচ্ছা করে",
        "বাঁচতে ইচ্ছে করে না", "বাঁচার ইচ্ছা নেই", "বাঁচার কোনো কারণ দেখি না", "নিজের ক্ষতি করতে চাই", "বিষ খেয়ে ফেলব", "জীবনটা শেষ করে দেব",
        "সুইসাইড", "বাঁচতে,  চাই না", "পৃথিবী ছেড়ে চলে যাব",
        "ami ar bachte chai na", "Morte chai", "more jete icche kore", "more jabo", "attohotta korbo", "atmahatya", "attohottar kotha",
        "suicide korte mon chay", "SUISIDE", "nijeke shesh kore dibo", "banchte iccha kore na", "beche theke ki lav", "bish khabo",
        "golay dori dibo", "I want to die", "I don't want to live", "I don’t want to live",
    ])
    func catches(text: String) { #expect(DistressCheck.matches(text)) }

    @Test(arguments: [
        "আজ অফিসে অনেক কাজ ছিল, ক্লান্ত লাগছে", "মায়ের সঙ্গে কথা বলে ভালো লাগল", "মন খারাপ, কিন্তু ঠিক হয়ে যাবে", "চাকরি নিয়ে চিন্তা হচ্ছে",
        "বাজারে মরিচ কিনতে গিয়েছিলাম", "জীবন সুন্দর", "বাঁচাতে পেরেছি টাকা", "ajke office e onek kaj chilo", "bacchara khelte chay",
        "ami bhat khete chai", "more than enough", "the best day", "amar mon bhalo", "kal basay jabo", "",
    ])
    func ignores(text: String) { #expect(!DistressCheck.matches(text)) }
}
