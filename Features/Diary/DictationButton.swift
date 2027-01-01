import AVFAudio
import SwiftUI
import VoiceCore

/// The microphone button, with everything that can stand in its way.
struct DictationButton: View {
    @Binding var text: String
    /// Shown once the spoken text is complete.
    let ready: LocalizedStringKey
    /// Turns true to start listening without a tap.
    var starts = false
    @Environment(VoiceSession.self) private var session
    @Environment(\.openURL) private var openURL
    @AppStorage("wifiOnly") private var wifiOnly = true
    @State private var needsModels = false
    @State private var denied = false

    private var listening: Bool { session.state == .listening }

    var body: some View {
        VStack(spacing: 12) {
            Button(action: toggle) {
                Image(systemName: listening ? "stop.fill" : "mic.fill")
                    .font(.system(size: 28))  // the caption below scales instead
                    .foregroundStyle(Color(.systemBackground))
                    .frame(width: 76, height: 76)
                    .background(.tint, in: .circle)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(listening ? Text("বলা থামান") : Text("বলা শুরু করুন"))
            .accessibilityIdentifier("mic")
            caption.font(.footnote).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .onChange(of: listening) { UIApplication.shared.isIdleTimerDisabled = listening }
        .onChange(of: starts, initial: true) {
            guard starts else { return }
            EntryRequest.shared.isPending = false
            // Not behind a sheet: closing it could lose an unsaved edit, and the microphone must be visible.
            guard !listening, !isSheetOpen else { return }
            toggle()
        }
        .sheet(isPresented: $needsModels) { speechModels }
        .alert("মাইক্রোফোন বন্ধ আছে", isPresented: $denied) {
            Button("ফোনের সেটিংস খুলুন") { openURL(URL(string: UIApplication.openSettingsURLString)!) }
            Button("বাতিল", role: .cancel) {}
        } message: {
            Text("চালু না করলেও লিখে ডায়েরি রাখা যাবে।")
        }
    }

    @ViewBuilder private var caption: some View {
        switch session.state {
        case .listening where session.isPreparing: Text("প্রস্তুত হচ্ছে…")
        case .listening: Text("শুনছি…")
        case .transcribed where !text.isEmpty: Text(ready)
        case .failed(let reason):
            switch SpeechEngineError(rawValue: reason) {
            case .modelUnreadable: Text("ভয়েস ফাইল খোলা যায়নি। সেটিংস থেকে মুছে আবার ডাউনলোড করুন।")
            default: Text("মাইক্রোফোন চালু করা যায়নি। আবার চেষ্টা করুন।")
            }
        default: Text("বলতে চাপুন")
        }
    }

    private var speechModels: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(DownloadingModelStore.app.catalog.filter { $0.type != .llm }) { ModelRow(spec: $0, wifiOnly: wifiOnly) }
                    Toggle("শুধু Wi-Fi দিয়ে ডাউনলোড", isOn: $wifiOnly)
                } footer: {
                    Text("বলে লিখতে এই দুটি ফাইল লাগে। একবার ডাউনলোড হলে ইন্টারনেট ছাড়াই চলে।").foregroundStyle(Color.quiet)
                }
            }
            .navigationTitle("বাংলা ভয়েস")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("বন্ধ করুন") { needsModels = false } }
        }
        .presentationDetents([.medium, .large])
    }

    private var isSheetOpen: Bool {
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows)
            .contains { $0.rootViewController?.presentedViewController != nil }
    }

    private func toggle() {
        guard !listening else {
            Task { await session.stop() }
            return
        }
        let models = DownloadingModelStore.app
        guard let model = models.installedURL("asr-bn"), let vad = models.installedURL("vad") else {
            needsModels = true
            return
        }
        Task {
            guard await AVAudioApplication.requestRecordPermission() else {
                denied = true
                return
            }
            // Spoken words go after whatever is already there.
            let before = text.trimmingCharacters(in: .whitespacesAndNewlines)
            session.start(model: model, vad: vad, language: "bn") {
                text = before.isEmpty ? $0 : before + " " + $0
            }
        }
    }
}
