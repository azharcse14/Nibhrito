import AVFoundation
import Foundation
import Testing
import TinyASR
@testable import VoiceCore

private func events(_ json: String) throws -> [RecognitionEvent] {
    try JSONDecoder().decode([RecognitionEvent].self, from: Data(json.utf8))
}

@Test func transcriptFoldsEvents() throws {
    var transcript = Transcript()
    #expect(transcript.apply(try events(#"[{"type":"partial","open":[{"text":"আজ","start":0,"end":1}],"tail":[{"text":"মেগ","start":1,"end":2}]}]"#)))
    #expect(transcript.text == "আজ মেগ")
    transcript.apply(try events(#"[{"type":"commit","words":[{"text":"আজ","start":0,"end":1},{"text":"মেঘ","start":1,"end":2},{"text":"।","start":2,"end":2,"join":true}]}]"#))
    #expect(transcript.text == "আজ মেঘ।")
    #expect(!transcript.apply(try events(#"[{"type":"eou","p":0.9,"at":2}]"#)))
    transcript.apply(try events(#"[{"type":"replace","words":[{"text":"শেষ","start":0,"end":1}]}]"#))
    #expect(transcript.text == "শেষ")
}

@Test(arguments: [(48000, 2), (44100, 1), (16000, 1), (8000, 1)] as [(Double, AVAudioChannelCount)])
func resamplerKeepsLengthPitchAndRange(rate: Double, channels: AVAudioChannelCount) throws {
    let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: channels))
    let resampler = try #require(Resampler(from: format))
    var output: [Float] = []
    for chunk in 0..<20 {
        let count = Int(rate / 20)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
        buffer.frameLength = AVAudioFrameCount(count)
        for channel in 0..<Int(channels) {
            for i in 0..<count { buffer.floatChannelData![channel][i] = Float(sin(2 * .pi * 440 * Double(chunk * count + i) / rate)) }
        }
        output += resampler.convert(buffer)
    }
    #expect(abs(output.count - 16000) < 400)
    #expect(output.allSatisfy { abs($0) <= 1 })
    let crossings = zip(output, output.dropFirst()).count { $0 < 0 && $1 >= 0 }
    #expect(abs(Double(crossings) / Double(output.count) * 16000 - 440) < 8)
}

/// Plays a file as if it were spoken, in 0.1 s pieces.
private final class FileAudio: AudioSource, @unchecked Sendable {
    let samples: [Float]
    init(_ url: URL) throws {
        let file = try AVAudioFile(forReading: url)
        let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
        try file.read(into: buffer)
        samples = Resampler(from: file.processingFormat)!.convert(buffer)
    }
    func start() -> AsyncThrowingStream<[Float], Error> {
        AsyncThrowingStream { output in
            for start in stride(from: 0, to: samples.count, by: 1600) { output.yield(Array(samples[start..<min(start + 1600, samples.count)])) }
            output.finish()
        }
    }
    func stop() {}
}

/// Needs TEST_RUNNER_ASR_DIR with bn.tzf, silero_vad.onnx and speech.wav (a sentence containing চাকরি).
@Test(.enabled(if: ProcessInfo.processInfo.environment["ASR_DIR"] != nil)) func recognizesBanglaLive() async throws {
    let folder = URL(filePath: try #require(ProcessInfo.processInfo.environment["ASR_DIR"]))
    let engine = TinyASRSpeechEngine(audio: try FileAudio(folder.appending(path: "speech.wav")))
    try await engine.load(model: folder.appending(path: "bn.tzf"), vad: folder.appending(path: "silero_vad.onnx"), language: "bn")
    for _ in 0..<2 {  // the loaded model must be reusable
        var partials: [String] = [], finals: [String] = []
        for try await event in engine.listen() {
            switch event {
            case .partial(let text): partials.append(text)
            case .final(let text): finals.append(text)
            }
        }
        print("partials: \(partials.count), final: \(finals)")
        #expect(partials.count > 3 && partials.first == "")
        #expect(finals.count == 1 && finals[0].contains("চাকরি"))
    }
    await #expect(throws: SpeechEngineError.modelUnreadable) {
        try await engine.load(model: folder.appending(path: "bn.tzf"), vad: folder.appending(path: "silero_vad.onnx"), language: "en")
    }
}

@Test func engineRefusesMissingModel() async throws {
    let engine = TinyASRSpeechEngine()
    let missing = URL(filePath: "/nonexistent")
    await #expect(throws: SpeechEngineError.modelUnreadable) { try await engine.load(model: missing, vad: missing, language: "bn") }
    await #expect(throws: SpeechEngineError.notLoaded) { for try await _ in engine.listen() {} }
}

private actor FakeSpeech: SpeechEngine {
    private(set) var loads = 0
    private(set) var unloads = 0
    private var failsToLoad: Bool
    private nonisolated let pipe = AsyncThrowingStream.makeStream(of: SpeechEvent.self)
    init(failsToLoad: Bool = false) { self.failsToLoad = failsToLoad }
    func load(model: URL, vad: URL, language: String) throws {
        loads += 1
        if failsToLoad { throw SpeechEngineError.modelUnreadable }
    }
    nonisolated func listen() -> AsyncThrowingStream<SpeechEvent, Error> { pipe.stream }
    nonisolated func send(_ event: SpeechEvent) { pipe.continuation.yield(event) }
    nonisolated func fail() { pipe.continuation.finish(throwing: SpeechEngineError.audioUnavailable) }
    nonisolated func end() { pipe.continuation.finish() }
    func stop() { pipe.continuation.yield(.final("আজ বৃষ্টি")); pipe.continuation.finish() }
    func unload() { unloads += 1 }
}

@MainActor @Suite(.timeLimit(.minutes(1))) struct VoiceSessionTests {
    let url = URL(filePath: "/model")

    private func wait(_ condition: () async -> Bool) async { while await !condition() { await Task.yield() } }

    @Test func stoppingKeepsTheFinalText() async {
        let speech = FakeSpeech(), session = VoiceSession(speech: speech)
        var text = ""
        session.start(model: url, vad: url, language: "bn") { text = $0 }
        #expect(session.state == .listening && session.isPreparing)
        speech.send(.partial(""))
        await wait { !session.isPreparing }
        speech.send(.partial("আজ"))
        await wait { text == "আজ" }
        await session.stop()
        await wait { session.state == .transcribed }
        #expect(text == "আজ বৃষ্টি")
        await session.releaseMemory()
        #expect(await speech.unloads == 1)
    }

    @Test func silenceReturnsToIdle() async {
        let speech = FakeSpeech(), session = VoiceSession(speech: speech)
        session.start(model: url, vad: url, language: "bn") { _ in Issue.record("no text expected") }
        speech.send(.final(""))
        speech.end()
        await wait { session.state != .listening }
        #expect(session.state == .idle)
    }

    @Test func failureKeepsEarlierText() async {
        let speech = FakeSpeech(), session = VoiceSession(speech: speech)
        var text = ""
        session.start(model: url, vad: url, language: "bn") { text = $0 }
        speech.send(.partial("আজ"))
        speech.fail()
        await wait { session.state != .listening }
        #expect(session.state == .failed("audioUnavailable") && text == "আজ")
    }

    @Test func loadFailureIsReported() async {
        let session = VoiceSession(speech: FakeSpeech(failsToLoad: true))
        session.start(model: url, vad: url, language: "bn") { _ in }
        await wait { session.state != .listening }
        #expect(session.state == .failed("modelUnreadable"))
    }

    @Test func stoppingBeforeTheMicrophoneIsLiveCancels() async {
        let speech = FakeSpeech(), session = VoiceSession(speech: speech)
        var text = ""
        session.start(model: url, vad: url, language: "bn") { text = $0 }
        await session.stop()
        #expect(session.state == .idle)
        speech.send(.partial("দেরি"))
        for _ in 0..<50 { await Task.yield() }
        #expect(text.isEmpty && session.state == .idle)
    }

    @Test func reflectionEndsInDoneAndCanBeCancelled() async {
        let session = VoiceSession(speech: FakeSpeech())
        session.reflect {}
        #expect(session.state == .reflecting)
        await wait { session.state == .done }
        var cancelled = false
        session.reflect {
            try? await Task.sleep(for: .seconds(60))
            cancelled = Task.isCancelled
        }
        await Task.yield()
        session.cancel()
        await wait { cancelled }
        #expect(session.state == .idle)
    }
}
