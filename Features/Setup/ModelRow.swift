import SwiftUI
import UniformTypeIdentifiers
import VoiceCore

extension DownloadingModelStore {
    /// One instance per process: a background session identifier must not be used twice.
    static let app: DownloadingModelStore = {
        do {
            let manifest = try ModelManifest.load(Bundle.main.url(forResource: "models", withExtension: "json")!)
            let configuration = URLSessionConfiguration.background(withIdentifier: "com.nibhrito.app.models")
            configuration.sessionSendsLaunchEvents = true
            return try DownloadingModelStore(catalog: manifest.models, configuration: configuration)
        } catch {
            // Only a broken build or an unwritable container gets here.
            fatalError("Model store unavailable: \(error)")
        }
    }()
}

extension ModelSpec {
    /// Titles come from the manifest and are translated through the String Catalog.
    var localizedTitle: LocalizedStringKey { LocalizedStringKey(title) }
    var details: String { "\(sizeBytes.formatted(.byteCount(style: .file))) · \(license)" }
}

func message(for reason: String) -> LocalizedStringKey {
    switch ModelStoreError(rawValue: reason) {
    case .noSpace: "ফোনে যথেষ্ট জায়গা নেই।"
    case .network: "ডাউনলোড হয়নি। ইন্টারনেট দেখে আবার চেষ্টা করুন।"
    case .interrupted: "ডাউনলোড মাঝপথে থেমে গেছে।"
    case .corrupted: "ফাইলটি সঠিক নয়, তাই রাখা হয়নি।"
    default: "ফাইলটি রাখা যায়নি।"
    }
}

struct ModelRow: View {
    let spec: ModelSpec
    let wifiOnly: Bool
    @State private var state = ModelState.notInstalled
    @State private var importing = false
    @State private var confirmingDelete = false
    @State private var problem: String?

    private var store: DownloadingModelStore { .app }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(spec.localizedTitle)
                Text(verbatim: spec.details).font(.footnote).foregroundStyle(Color.quiet)
                if !store.isSuitable(spec) {
                    Text("এই ফোনের মেমোরির জন্য বড় হতে পারে।").font(.footnote)
                }
            }
            .accessibilityElement(children: .combine)
            status
        }
        .padding(.vertical, 4)
        .task { for await next in store.state(spec.id) { state = next } }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard let url = try? result.get() else { return }
            run { try await store.importFile(spec.id, from: url) }
        }
    }

    @ViewBuilder private var status: some View {
        switch state {
        case .notInstalled:
            if let problem { Text(message(for: problem)).font(.footnote) }
            actions(download: "ডাউনলোড")
        case .failed(let reason):
            Text(message(for: problem ?? reason)).font(.footnote)
            actions(download: "আবার চেষ্টা করুন")
        case .downloading(let received, let total):
            HStack {
                ProgressView(value: min(Double(received), Double(total)), total: Double(total)) {
                    Text("ডাউনলোড হচ্ছে")
                } currentValueLabel: {
                    Text(verbatim: "\(received.formatted(.byteCount(style: .file))) / \(total.formatted(.byteCount(style: .file)))")
                }
                Button("থামান") { Task { await store.cancel(spec.id) } }.buttonStyle(.bordered)
            }
        case .verifying:
            HStack { ProgressView(); Text("যাচাই হচ্ছে") }
        case .installed:
            HStack {
                Label("প্রস্তুত", systemImage: "checkmark.circle").accessibilityIdentifier("installed-\(spec.id)")
                Spacer()
                Button("মুছুন", role: .destructive) { confirmingDelete = true }
                    .foregroundStyle(Color.danger)
                    .buttonStyle(.bordered)
                    .confirmationDialog("মডেলটি মুছবেন?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                        Button("মুছে ফেলুন", role: .destructive) { run { try await store.delete(spec.id) } }
                    } message: {
                        Text("আপনার লেখা থাকবে। মডেলটি পরে আবার ডাউনলোড করা যাবে।")
                    }
            }
        }
    }

    private func actions(download title: LocalizedStringKey) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack { actionButtons(download: title) }
            VStack(alignment: .leading) { actionButtons(download: title) }
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder private func actionButtons(download title: LocalizedStringKey) -> some View {
        Button(title) { run { try await store.download(spec.id, wifiOnly: wifiOnly) } }
            .accessibilityIdentifier("download-\(spec.id)")
        Button("ফাইল থেকে নিন") { importing = true }
    }

    private func run(_ work: @escaping () async throws -> Void) {
        problem = nil
        Task {
            do { try await work() } catch {
                problem = (error as? ModelStoreError ?? .storage).rawValue
            }
        }
    }
}

struct FreeSpaceText: View {
    var body: some View {
        Text("ফোনে খালি জায়গা: \(DownloadingModelStore.app.availableBytes.formatted(.byteCount(style: .file)))")
    }
}
