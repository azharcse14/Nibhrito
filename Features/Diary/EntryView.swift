import SwiftUI

struct EntryView: View {
    @Environment(DiaryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let entry: Entry
    @State private var editing = false
    @State private var confirmingDelete = false
    @State private var failed = false

    var body: some View {
        List {
            // A deleted model must not be read while the screen animates away.
            if !entry.isDeleted, entry.modelContext != nil {
                Section {
                    Text(entry.transcript).textSelection(.enabled)
                } footer: {
                    if let editedAt = entry.editedAt {
                        Text("সম্পাদিত: \(editedAt.formatted(date: .abbreviated, time: .shortened))").foregroundStyle(Color.quiet)
                    }
                }
                ReflectionSection(entry: entry)
                if let mood = entry.mood { Label(mood.title, systemImage: mood.symbol) }
                Section {
                    Button("লেখাটি মুছুন", role: .destructive) { confirmingDelete = true }
                        .foregroundStyle(Color.danger)
                        .confirmationDialog("লেখাটি মুছবেন?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("মুছে ফেলুন", role: .destructive, action: delete)
                        } message: {
                            Text("এটি আর ফেরানো যাবে না।")
                        }
                }
            }
        }
        .navigationTitle(entry.modelContext == nil ? "" : entry.createdAt.formatted(date: .abbreviated, time: .shortened))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("সম্পাদনা") { editing = true } }
        .sheet(isPresented: $editing) { EntryEditor(entry: entry) }
        .alert("মোছা যায়নি", isPresented: $failed) {}
    }

    private func delete() {
        do {
            try store.delete(entry)
            dismiss()
        } catch { failed = true }
    }
}

private struct EntryEditor: View {
    @Environment(DiaryStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    let entry: Entry
    @State private var text: String
    @State private var mood: Mood?
    @State private var failed = false

    init(entry: Entry) {
        self.entry = entry
        _text = State(initialValue: entry.transcript)
        _mood = State(initialValue: entry.mood)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var changed: Bool { trimmed != entry.transcript || mood != entry.mood }

    var body: some View {
        NavigationStack {
            Form {
                TextField("লেখা", text: $text, axis: .vertical)
                    .lineLimit(8...)
                    .accessibilityIdentifier("editor")
                MoodPicker(mood: $mood)
            }
            .navigationTitle("সম্পাদনা")
            .navigationBarTitleDisplayMode(.inline)
            .interactiveDismissDisabled(changed)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("বাতিল") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("সংরক্ষণ") {
                        do {
                            try store.update(entry, text: trimmed, mood: mood)
                            dismiss()
                        } catch { failed = true }
                    }
                    .disabled(trimmed.isEmpty)
                }
            }
            .saveFailedAlert($failed)
        }
    }
}
