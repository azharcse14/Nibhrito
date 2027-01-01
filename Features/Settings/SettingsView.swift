import SwiftData
import SwiftUI
import VoiceCore

struct SettingsView: View {
    @Environment(DiaryStore.self) private var store
    @Query private var entries: [Entry]
    @Environment(Asker.self) private var asker
    @AppStorage("wifiOnly") private var wifiOnly = true
    @State private var confirmingDelete = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LockToggle()
                } footer: {
                    Text("Face ID বা পাসকোড দিয়ে খুলবে। ১ মিনিট বাইরে থাকলে আবার লক হবে।").foregroundStyle(Color.quiet)
                }
                Section {
                    ForEach(DownloadingModelStore.app.catalog) { ModelRow(spec: $0, wifiOnly: wifiOnly) }
                    Toggle("শুধু Wi-Fi দিয়ে ডাউনলোড", isOn: $wifiOnly)
                } header: {
                    Text("মডেল").foregroundStyle(Color.quiet)
                } footer: {
                    FreeSpaceText().foregroundStyle(Color.quiet)
                }
                Section {
                    let diary = DiaryExport(entries)
                    ShareLink(item: MarkdownExport(diary: diary), preview: SharePreview("Markdown")) {
                        Label("Markdown হিসেবে নিন", systemImage: "doc.text")
                    }
                    ShareLink(item: JSONExport(diary: diary), preview: SharePreview("JSON")) {
                        Label("JSON হিসেবে নিন", systemImage: "curlybraces")
                    }
                } header: {
                    Text("এক্সপোর্ট").foregroundStyle(Color.quiet)
                } footer: {
                    Text("লেখা শুধু এই ফোনে থাকে, iCloud ব্যাকআপেও যায় না। ফোন বদলানোর আগে এক্সপোর্ট করে রাখুন।").foregroundStyle(Color.quiet)
                }
                .disabled(entries.isEmpty)
                Section {
                    Button("সব লেখা মুছুন", role: .destructive) { confirmingDelete = true }
                        .foregroundStyle(Color.danger)
                        .confirmationDialog("সব লেখা মুছবেন?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("সব মুছে ফেলুন", role: .destructive) {
                                asker.clear()
                                do { try store.deleteEverything() } catch { failed = true }
                            }
                        } message: {
                            Text("এটি আর ফেরানো যাবে না।")
                        }
                } footer: {
                    Text("নিভৃত পেশাদার মানসিক স্বাস্থ্যসেবার বিকল্প নয়।").foregroundStyle(Color.quiet)
                }
            }
            .navigationTitle("সেটিংস")
            .alert("মোছা যায়নি", isPresented: $failed) {}
        }
    }
}
