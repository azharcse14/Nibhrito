import AVFoundation

/// Delivers 16 kHz mono samples in [-1, 1]. The stream ends when `stop` is called.
protocol AudioSource: Sendable {
    func start() throws -> AsyncThrowingStream<[Float], Error>
    func stop()
}

/// Keeps nothing: samples go to the stream and are never written anywhere.
final class Microphone: AudioSource, @unchecked Sendable {
    // Guards everything below.
    private let queue = DispatchQueue(label: "nibhrito.microphone")
    private var engine: AVAudioEngine?
    private var output: AsyncThrowingStream<[Float], Error>.Continuation?
    private var observers: [NSObjectProtocol] = []

    func start() throws -> AsyncThrowingStream<[Float], Error> {
        let (stream, output) = AsyncThrowingStream.makeStream(of: [Float].self)
        try queue.sync {
            guard engine == nil else { throw SpeechEngineError.audioUnavailable }
            self.output = output
            do {
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.record, mode: .default, options: [.allowBluetoothHFP])
                try session.setActive(true)
                try startEngine()
            } catch {
                finish()
                throw SpeechEngineError.audioUnavailable
            }
            observe()
        }
        return stream
    }

    func stop() { queue.sync { finish() } }

    private func startEngine() throws {
        // A new engine each time: after a route change the old one keeps the old input format.
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard let resampler = Resampler(from: format), let output else { throw SpeechEngineError.audioUnavailable }
        input.installTap(onBus: 0, bufferSize: 4096, format: format) { @Sendable buffer, _ in
            let samples = resampler.convert(buffer)
            if !samples.isEmpty { output.yield(samples) }
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    private func stopEngine() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
    }

    private func finish(throwing error: Error? = nil) {
        guard let output else { return }
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        stopEngine()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        output.finish(throwing: error)
        self.output = nil
    }

    private func observe() {
        func on(_ name: Notification.Name, _ action: @escaping @Sendable (Microphone, Notification) -> Void) {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                guard let self else { return }
                nonisolated(unsafe) let note = note
                queue.async { action(self, note) }
            })
        }
        // A call or an alarm: end normally, so what was said so far is kept.
        on(AVAudioSession.interruptionNotification) { mic, note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            if type == AVAudioSession.InterruptionType.began.rawValue { mic.finish() }
        }
        // Headphones came or went: carry on with the new input.
        on(.AVAudioEngineConfigurationChange) { mic, note in
            guard let engine = mic.engine, note.object as? AVAudioEngine === engine else { return }
            mic.stopEngine()
            do { try mic.startEngine() } catch { mic.finish(throwing: SpeechEngineError.audioUnavailable) }
        }
        on(AVAudioSession.mediaServicesWereResetNotification) { mic, _ in
            mic.finish(throwing: SpeechEngineError.audioUnavailable)
        }
    }
}

/// Stateful, so chunk borders do not click. Called from one audio thread at a time.
final class Resampler: @unchecked Sendable {
    private static let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    private let converter: AVAudioConverter

    init?(from format: AVAudioFormat) {
        guard format.sampleRate > 0, format.channelCount > 0,
              let converter = AVAudioConverter(from: format, to: Self.target) else { return nil }
        self.converter = converter
    }

    func convert(_ buffer: AVAudioPCMBuffer) -> [Float] {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 16000 / buffer.format.sampleRate) + 64
        guard let result = AVAudioPCMBuffer(pcmFormat: Self.target, frameCapacity: capacity) else { return [] }
        nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
        var error: NSError?
        converter.convert(to: result, error: &error) { _, status in
            defer { pending = nil }
            status.pointee = pending == nil ? .noDataNow : .haveData
            return pending
        }
        guard error == nil, let samples = result.floatChannelData?[0] else { return [] }
        // Resampling can overshoot, and the recognizer rejects anything outside [-1, 1].
        return UnsafeBufferPointer(start: samples, count: Int(result.frameLength)).map { $0.isFinite ? min(max($0, -1), 1) : 0 }
    }
}
