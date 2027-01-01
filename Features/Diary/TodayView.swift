import SwiftData
import SwiftUI
import VoiceCore

struct TodayView: View {
    /// True when the owner asked for a new entry from outside the app.
    let starts: Bool
    @Environment(DiaryStore.self) private var store
    @Environment(VoiceSession.self) private var session
    @Environment(Reflector.self) private var reflector
    @Query(sort: \Entry.createdAt, order: .reverse) private var entries: [Entry]
    @State private var mood: Mood?
    /// The entry saved last, whose summary and question are on screen.
    @State private var latest: Entry?
    /// Set while the draft is an answer to that entry's question.
    @State private var answering: Entry?
    @State private var failed = false
    @State private var path: [Entry] = []
    @FocusState private var writing: Bool

    private var text: String { store.draft.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var listening: Bool { session.state == .listening }

    var body: some View {
        @Bindable var store = store
        NavigationStack(path: $path) {
            List {
                Section { DictationButton(text: $store.draft, ready: "পড়ে দেখুন, দরকার হলে ঠিক করে সংরক্ষণ করুন।", starts: starts) }
                    .listRowBackground(Color.clear)
                if let latest, latest.modelContext != nil, answering == nil {
                    ReflectionSection(entry: latest) { answering = latest }
                }
                Section {
                    if let question = answering?.question {
                        Text(question).font(.headline)
                    }
                    TextField("আজ কেমন কাটল?", text: $store.draft, prompt: Text("আজ কেমন কাটল?").foregroundStyle(Color.quiet), axis: .vertical)
                        .lineLimit(5...)
                        .focused($writing)
                        .disabled(listening)
                        .accessibilityIdentifier("draft")
                    if answering == nil {
                        MoodPicker(mood: $mood)
                    } else {
                        Button("উত্তর না দিয়ে ফিরুন") { answering = nil }.disabled(listening)
                    }
                    Button(action: save) {
                        Text("সংরক্ষণ করুন")
                            .foregroundStyle(text.isEmpty || listening ? Color.quiet : Color(.systemBackground))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(text.isEmpty || listening)
                    .accessibilityIdentifier("save")
                }
                let today = entries.filter { Calendar.current.isDateInToday($0.createdAt) }
                if !today.isEmpty {
                    Section(header: Text("আজকের লেখা").foregroundStyle(Color.quiet)) {
                        ForEach(today) { EntryLink(entry: $0) }
                    }
                }
            }
            .scrollDismissesKeyboard(.interactively)
            .onChange(of: starts, initial: true) {
                guard starts else { return }
                path = []
                answering = nil
            }
            .navigationTitle("আজ")
            .navigationDestination(for: Entry.self) { EntryView(entry: $0) }
            .saveFailedAlert($failed)
        }
    }

    private func save() {
        do {
            var added: Entry?
            if let answering, answering.modelContext != nil {
                try store.append(text, to: answering)
            } else {
                added = try store.add(text, mood: mood)
                latest = added
            }
            answering = nil
            store.draft = ""
            mood = nil
            writing = false
            session.reset()
            // The entry is on disk by now, so nothing below can lose it.
            if let added { reflector.reflect(on: added, in: store, session: session) }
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
