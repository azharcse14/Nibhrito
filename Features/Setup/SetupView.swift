import SwiftUI
import VoiceCore

struct SetupView: View {
    let finish: () -> Void
    @AppStorage("wifiOnly") private var wifiOnly = true
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var wantsVoice = true
    @State private var llm: String? = DownloadingModelStore.app.recommended()?.id
    @State private var problem: String?

    private var store: DownloadingModelStore { .app }
    private var speech: [ModelSpec] { store.catalog.filter { $0.type != .llm } }
    private var languageModels: [ModelSpec] { store.catalog.filter { $0.type == .llm } }
    /// Speech first, so talking works while the large file is still arriving.
    private var chosen: [ModelSpec] { (wantsVoice ? speech : []) + languageModels.filter { $0.id == llm } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("আপনার কথা আর লেখা এই ফোনেই থাকে। কোনো অ্যাকাউন্ট নেই, কোনো সার্ভারে কিছু যায় না। ইন্টারনেট লাগে শুধু মডেল ডাউনলোডে।")
                    LockToggle()
                }
                Section {
                    Toggle(isOn: $wantsVoice) {
                        choice("বাংলা ভয়েস", details: speech.map(\.details).joined(separator: "\n"))
                    }
                } header: {
                    Text("বলে লেখা").foregroundStyle(Color.quiet)
                } footer: {
                    Text("আপনার কথা ফোনেই লেখায় বদলায়।").foregroundStyle(Color.quiet)
                }
                Section {
                    Picker("সহায়ক মডেল", selection: $llm) {
                        Text("কোনোটি নয়").tag(String?.none)
                        ForEach(languageModels) { spec in
                            choice(spec.localizedTitle, details: spec.details, warning: !store.isSuitable(spec))
                                .tag(String?.some(spec.id))
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } header: {
                    Text("সারাংশ ও প্রশ্ন").foregroundStyle(Color.quiet)
                } footer: {
                    Text("এটি ছাড়াও ডায়েরি পুরোপুরি চলে।").foregroundStyle(Color.quiet)
                }
                Section {
                    Toggle("শুধু Wi-Fi দিয়ে ডাউনলোড", isOn: $wifiOnly)
                } footer: {
                    VStack(alignment: .leading) {
                        FreeSpaceText().foregroundStyle(Color.quiet)
                        Text("পরে সেটিংস থেকেও ডাউনলোড করা যাবে।").foregroundStyle(Color.quiet)
                    }
                }
                // Pinned to the bottom, buttons this large would cover half the text.
                if largeText { buttons.buttonStyle(.borderless).listRowBackground(Color.clear) }
            }
            .navigationTitle(Text(verbatim: "নিভৃত"))
            .safeAreaInset(edge: .bottom) {
                if !largeText { buttons.padding().background(.bar) }
            }
            .alert("ডাউনলোড শুরু হয়নি", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {} message: {
                Text(message(for: problem ?? ""))
            }
        }
    }

    private var largeText: Bool { typeSize.isAccessibilitySize }

    private var buttons: some View {
        VStack(spacing: 8) {
            Button(action: start) {
                Text("ডাউনলোড করুন (\(chosen.reduce(0) { $0 + $1.sizeBytes }.formatted(.byteCount(style: .file))))")
                    .foregroundStyle(chosen.isEmpty ? Color.quiet : Color(.systemBackground))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .disabled(chosen.isEmpty)
            .accessibilityIdentifier("start")
            Button("এখন নয়", action: finish)
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("later")
        }
        .controlSize(.large)
    }

    private func choice(_ title: LocalizedStringKey, details: String, warning: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(verbatim: details).font(.footnote).foregroundStyle(Color.quiet)
            if warning { Text("এই ফোনের মেমোরির জন্য বড় হতে পারে।").font(.footnote) }
        }
    }

    private func start() {
        // Check the total first: each download alone could fit while all of them together do not.
        guard store.availableBytes >= chosen.reduce(0, { $0 + $1.requiredBytes }) else {
            problem = ModelStoreError.noSpace.rawValue
            return
        }
        let chosen = chosen, wifiOnly = wifiOnly
        Task {
            do {
                for spec in chosen { try await store.download(spec.id, wifiOnly: wifiOnly) }
                finish()
            } catch { problem = (error as? ModelStoreError ?? .storage).rawValue }
        }
    }
}

struct LockToggle: View {
    @Environment(AppLock.self) private var lock

    var body: some View {
        Toggle("অ্যাপ লক", isOn: Binding(get: { lock.isEnabled }, set: { on in Task { await lock.setEnabled(on) } }))
    }
}
