import Foundation
import Testing
import VoiceCore
@testable import Nibhrito

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "Asia/Dhaka")!
    calendar.firstWeekday = 1
    return calendar
}()

/// Noon in Dhaka.
private func day(_ text: String) -> Date { try! Date(text + "T06:00:00Z", strategy: .iso8601) }
private let now = day("2027-01-06")  // a Wednesday

struct DiaryQuestionTests {
    @Test func specExample() {
        let question = DiaryQuestion("গত মাসে চাকরি নিয়ে কী বলেছিলাম?", now: now, calendar: calendar)
        #expect(question.period == calendar.dateInterval(of: .month, for: day("2026-12-15")))
        #expect(question.keywords == ["চাকরি"])
    }

    @Test(arguments: [
        ("আজ কী হলো?", "2027-01-06", "2027-01-07"), ("আজকের বাজার", "2027-01-06", "2027-01-07"),
        ("গতকাল কেমন ছিলাম", "2027-01-05", "2027-01-06"), ("গত কাল", "2027-01-05", "2027-01-06"), ("কালকে কী করেছি", "2027-01-05", "2027-01-06"),
        ("গত পরশু", "2027-01-04", "2027-01-05"),
        ("গত সপ্তাহে", "2026-12-27", "2027-01-03"), ("এই সপ্তাহের কথা", "2027-01-03", "2027-01-10"),
        ("এ মাসে", "2027-01-01", "2027-02-01"), ("গত বছর", "2026-01-01", "2027-01-01"),
        ("জানুয়ারিতে", "2027-01-01", "2027-02-01"), ("জানুয়ারী মাসে", "2027-01-01", "2027-02-01"),
        ("ডিসেম্বরে কী লিখেছি", "2026-12-01", "2027-01-01"), ("মে মাসের কথা", "2026-05-01", "2026-06-01"),
        ("মার্চ ২০২৫", "2025-03-01", "2025-04-01"), ("আগস্ট 2026 এ", "2026-08-01", "2026-09-01"),
    ]) func periods(text: String, start: String, end: String) throws {
        let period = try #require(DiaryQuestion(text, now: now, calendar: calendar).period)
        #expect(period.start == calendar.startOfDay(for: day(start)) && period.end == calendar.startOfDay(for: day(end)))
    }

    @Test(arguments: ["মেয়ের স্কুল", "মেঘ", "কালো বিড়াল", "আজব ঘটনা", "জুতা", "সকাল"]) func lookalikesAreNotPeriods(text: String) {
        #expect(DiaryQuestion(text, now: now, calendar: calendar).period == nil)
    }

    @Test(arguments: [
        ("রাতে", "রাত"), ("অফিসের", "অফিস"), ("মায়ের", "মা"), ("মাকে", "মা"), ("বাবার", "বাবা"), ("বন্ধুরা", "বন্ধু"), ("বইগুলো", "বই"),
        ("বইগুলোর", "বই"), ("চাকরিটা", "চাকরি"), ("বাড়িতে", "বাড়ি"), ("ঢাকায়", "ঢাকা"), ("চাকরিটাকে", "চাকরির"), ("বাড়ি", "বা\u{09DC}ি"),
    ]) func endingsAreIgnored(a: String, b: String) throws {
        let first = try #require(BanglaText.words(a).first), second = try #require(BanglaText.words(b).first)
        #expect(!BanglaText.stems(first).isDisjoint(with: BanglaText.stems(second)))
    }

    @Test(arguments: [("চাকরি", "চাকর"), ("বই", "বউ"), ("মা", "মাছ")]) func differentWordsStayDifferent(a: String, b: String) {
        #expect(BanglaText.stems(a).isDisjoint(with: BanglaText.stems(b)))
    }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct AskTests {
    private func entry(_ text: String, _ date: String, tags: [String] = [], summary: String? = nil) -> Entry {
        let entry = Entry(transcript: text, createdAt: day(date))
        entry.tags = tags
        entry.summary = summary
        return entry
    }

    private func find(_ text: String, _ diary: [Entry]) -> [String] {
        KeywordRetriever().entries(for: DiaryQuestion(text, now: now, calendar: calendar), in: diary, now: now).map(\.transcript)
    }

    @Test func ranksByMatchesThenRecency() {
        let diary = [entry("চাকরিটা ছাড়তে চাই", "2026-06-01"), entry("চাকরির জন্য বসের সঙ্গে ঝগড়া", "2026-03-01"),
                     entry("নতুন চাকরি", "2027-01-05"), entry("বৃষ্টি", "2027-01-05")]
        #expect(find("চাকরি আর বস", diary) == ["চাকরির জন্য বসের সঙ্গে ঝগড়া", "নতুন চাকরি", "চাকরিটা ছাড়তে চাই"])
    }

    @Test func periodLimitsAndSufficesAlone() {
        let diary = [entry("চাকরি এক", "2026-12-10"), entry("চাকরি দুই", "2027-01-02"), entry("বৃষ্টি", "2026-12-20")]
        #expect(find("গত মাসে চাকরি নিয়ে কী বলেছিলাম?", diary) == ["চাকরি এক"])
        #expect(find("গত মাসে কী লিখেছিলাম?", diary) == ["বৃষ্টি", "চাকরি এক"])
        #expect(find("কী বলেছিলাম?", diary).isEmpty)
    }

    @Test func searchesTagsAndSummaryAndStopsAtFive() {
        #expect(find("ভ্রমণ", [entry("সাজেক গেলাম", "2026-12-10", tags: ["ভ্রমণ"]), entry("ট্রেন", "2026-12-11", summary: "ভ্রমণের দিন")]).count == 2)
        #expect(find("চা", (1...9).map { entry("চা \($0)", "2027-01-0\($0)") }).count == 5)
    }

    private func ask(_ text: String, _ diary: [Entry], _ engine: FakeReply, installed: Bool = true) async -> Asker {
        let asker = Asker(model: LanguageModel(engine: engine) { installed ? URL(filePath: "/model") : nil })
        asker.ask(text, in: diary, now: now)
        while asker.phase == .answering { await Task.yield() }
        return asker
    }

    @Test func answersWithSources() async {
        let engine = FakeReply("৫ জানুয়ারি চাকরি পেয়েছেন।")
        let asker = await ask("চাকরি কবে পেলাম?", [entry("চাকরি পেলাম", "2027-01-05"), entry("বৃষ্টি", "2027-01-04")], engine)
        #expect(asker.phase == .answered && asker.answer == "৫ জানুয়ারি চাকরি পেয়েছেন।" && asker.sources.map(\.transcript) == ["চাকরি পেলাম"])
        let prompt = await engine.prompts.first ?? ""
        #expect(prompt.contains("চাকরি পেলাম") && prompt.contains("জানুয়ারি") && prompt.contains("প্রশ্ন: চাকরি কবে পেলাম?") && !prompt.contains("বৃষ্টি"))
    }

    @Test func noMatchNeverCallsTheModel() async {
        let engine = FakeReply("বানানো উত্তর")
        let asker = await ask("পাহাড়ে কবে গেলাম?", [entry("চাকরি", "2027-01-05")], engine)
        #expect(asker.phase == .notFound && asker.sources.isEmpty && asker.answer.isEmpty)
        #expect(await engine.prompts.isEmpty)
    }

    @Test func withoutAWorkingModelSourcesRemain() async {
        let diary = [entry("চাকরি", "2027-01-05")]
        for (engine, installed) in [(FakeReply("ক"), false), (FakeReply("throw"), true), (FakeReply("ক", failsToLoad: true), true)] {
            let asker = await ask("চাকরি", diary, engine, installed: installed)
            #expect(asker.phase == .sourcesOnly && asker.sources.count == 1)
        }
    }

    @Test func distressIsKeptFromTheModel() async {
        let engine = FakeReply("ক", "খ")
        #expect(await ask("আমি মরতে চাই", [entry("মরতে চাই", "2027-01-05")], engine).phase == .support)
        let only = await ask("চাকরি", [entry("চাকরি গেল, আর বাঁচতে চাই না", "2027-01-05")], engine)
        #expect(only.phase == .sourcesOnly && only.sources.count == 1)
        #expect(await engine.prompts.isEmpty)
        let mixed = await ask("চাকরি", [entry("চাকরি গেল, আর বাঁচতে চাই না", "2027-01-05"), entry("চাকরি পেলাম", "2027-01-04")], engine)
        #expect(mixed.sources.count == 2)
        #expect(await engine.prompts.first?.contains("বাঁচতে") == false)
    }

    @Test func stoppingKeepsSources() async {
        let engine = FakeReply("hang")
        let asker = Asker(model: LanguageModel(engine: engine) { URL(filePath: "/model") })
        asker.ask("চাকরি", in: [entry("চাকরি", "2027-01-05")], now: now)
        while await engine.prompts.isEmpty { await Task.yield() }
        asker.stop()
        #expect(asker.phase == .sourcesOnly && asker.sources.count == 1)
    }

    @Test func longEntriesShareTheBudgetAndKeepTheKeyword() {
        let filler = String(repeating: "অন্য কথা। ", count: 600)
        let diary = [entry(filler + "চাকরি পেলাম। " + filler, "2027-01-05"), entry("চাকরি খুঁজছি", "2027-01-01"), entry(filler + "চাকরির খবর", "2027-01-03")]
        let prompt = Asker.prompt("চাকরি", DiaryQuestion("চাকরি", now: now, calendar: calendar), diary)
        #expect(prompt.count < 2700)
        for part in ["চাকরি পেলাম।", "চাকরি খুঁজছি", "চাকরির খবর"] { #expect(prompt.contains(part)) }
    }
}
