import SwiftData
import SwiftUI
import VoiceCore

struct TodayView: View {
    @Environment(DiaryStore.self) private var store
    @Environment(VoiceSession.self) private var session
    @Query(sort: \Entry.createdAt, order: .reverse) private var entries: [Entry]
    @State private var mood: Mood?
    @State private var failed = false
    @FocusState private var writing: Bool

    private var text: String { store.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var listening: Bool { session.state == .listening }

    var body: some View {
        @Bindable var store = store
        NavigationStack {
            List {
                Section { DictationButton() }
                    .listRowBackground(Color.clear)
                Section {
                    TextField("আজ কেমন কাটল?", text: $store.draft, axis: .vertical)
                        .lineLimit(5...)
                        .focused($writing)
                        .disabled(listening)
                        .accessibilityIdentifier("draft")
                    MoodPicker(mood: $mood)
                    Button(action: save) {
                        Text("সংরক্ষণ করুন")
                            .foregroundStyle(text.isEmpty || listening ? Color.secondary : Color(.systemBackground))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(text.isEmpty || listening)
                    .accessibilityIdentifier("save")
                }
                let today = entries.filter { Calendar.current.isDateInToday($0.createdAt) }
                if !today.isEmpty {
                    Section("আজকের লেখা") {
                        ForEach(today) { EntryLink(entry: $0) }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("আজ")
            .navigationDestination(for: Entry.self) { EntryView(entry: $0) }
            .saveFailedAlert($failed)
        }
    }

    private func save() {
        do {
            try store.add(text, mood: mood)
            store.draft = ""
            mood = nil
            writing = false
            session.reset()
            try? store.persistDraft()
        } catch { failed = true }
    }
}

struct MoodPicker: View {
    @Binding var mood: Mood?

    var body: some View {
        Picker("মেজাজ", selection: $mood) {
            Text("বাছাই করা হয়নি").tag(Mood?.none)
            ForEach(Mood.allCases) { Label($0.title, systemImage: $0.symbol).tag(Mood?.some($0)) }
        }
    }
}

extension View {
    func saveFailedAlert(_ shown: Binding<Bool>) -> some View {
        alert("সংরক্ষণ করা যায়নি", isPresented: shown) {} message: {
            Text("আপনার লেখা মুছে যায়নি। আবার চেষ্টা করুন।")
        }
    }
}
