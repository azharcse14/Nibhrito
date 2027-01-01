import SwiftData
import SwiftUI

struct SettingsView: View {
    @Environment(DiaryStore.self) private var store
    @Environment(AppLock.self) private var lock
    @Query private var entries: [Entry]
    @State private var confirmingDelete = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("অ্যাপ লক", isOn: Binding(
                        get: { lock.isEnabled },
                        set: { on in Task { await lock.setEnabled(on) } }))
                } footer: {
                    Text("Face ID বা পাসকোড দিয়ে খুলবে। ১ মিনিট বাইরে থাকলে আবার লক হবে।")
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
                    Text("এক্সপোর্ট")
                } footer: {
                    Text("লেখা শুধু এই ফোনে থাকে, iCloud ব্যাকআপেও যায় না। ফোন বদলানোর আগে এক্সপোর্ট করে রাখুন।")
                }
                .disabled(entries.isEmpty)
                Section {
                    Button("সব লেখা মুছুন", role: .destructive) { confirmingDelete = true }
                        .confirmationDialog("সব লেখা মুছবেন?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("সব মুছে ফেলুন", role: .destructive) {
                                do { try store.deleteEverything() } catch { failed = true }
                            }
                        } message: {
                            Text("এটি আর ফেরানো যাবে না।")
                        }
                } footer: {
                    Text("নিভৃত পেশাদার মানসিক স্বাস্থ্যসেবার বিকল্প নয়।")
                }
            }
            .navigationTitle("সেটিংস")
            .alert("মোছা যায়নি", isPresented: $failed) {}
        }
    }
}
