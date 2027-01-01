import SwiftData
import SwiftUI
import VoiceCore

struct AskView: View {
    @Environment(Asker.self) private var asker
    @Environment(VoiceSession.self) private var session
    @Query private var entries: [Entry]
    @State private var question = ""
    @FocusState private var writing: Bool

    private var text: String { question.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var canAsk: Bool { !text.isEmpty && session.state != .listening }

    var body: some View {
        NavigationStack {
            List {
                Section { DictationButton(text: $question, ready: "পড়ে দেখুন, তারপর জিজ্ঞেস করুন।") }
                    .listRowBackground(Color.clear)
                Section {
                    TextField("গত মাসে চাকরি নিয়ে কী বলেছিলাম?", text: $question, axis: .vertical)
                        .focused($writing)
                        .disabled(session.state == .listening)
                        .accessibilityIdentifier("ask-field")
                    Button(action: ask) {
                        Text("জিজ্ঞেস করুন")
                            .foregroundStyle(canAsk ? Color(.systemBackground) : Color.secondary)
                            .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .disabled(!canAsk)
                    .accessibilityIdentifier("ask")
                }
                result
            }
            .scrollDismissesKeyboard(.interactively)
            .navigationTitle("জিজ্ঞাসা")
            .navigationDestination(for: Entry.self) { EntryView(entry: $0) }
        }
    }

    @ViewBuilder private var result: some View {
        switch asker.phase {
        case .idle: EmptyView()
        case .support: SupportSection()
        case .notFound: Section { Text("এ বিষয়ে কোনো লেখা পাইনি।").accessibilityIdentifier("not-found") }
        case .answering:
            Section("উত্তর") {
                if !asker.answer.isEmpty { Text(asker.answer) }
                HStack(spacing: 12) {
                    ProgressView()
                    Text("আপনার লেখাগুলো পড়ছি…")
                    Spacer()
                    Button("থামান", action: asker.stop).buttonStyle(.bordered)
                }
            }
        case .answered:
            Section {
                Text(asker.answer).textSelection(.enabled)
            } header: {
                Text("উত্তর")
            } footer: {
                Text("উত্তরে ভুল থাকতে পারে। নিচের লেখাগুলো মিলিয়ে দেখুন।")
            }
        case .sourcesOnly: EmptyView()
        }
        let sources = asker.sources.filter { $0.modelContext != nil }
        if !sources.isEmpty {
            Section("যেসব লেখা পাওয়া গেছে") { ForEach(sources) { EntryLink(entry: $0) } }
        }
    }

    private func ask() {
        writing = false
        session.reset()
        asker.ask(text, in: entries)
    }
}
