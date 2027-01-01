import SwiftUI
import VoiceCore

/// Shown with the fixed message when an entry sounds like self-harm or suicide.
struct SupportContact {
    var name: String
    var phone: String

    /// RELEASE BLOCKER: the owner fills this in with a verified local number. Never guess one.
    static let verified: SupportContact? = nil
}

struct SupportSection: View {
    var body: some View {
        Section {
            Text("আপনি যা লিখেছেন, তা খুব কষ্টের। এখন একা থাকবেন না। বিশ্বাস করেন এমন কাউকে ফোন করুন, বা কাছের জরুরি সেবায় যোগাযোগ করুন।")
                .accessibilityIdentifier("support")
            if let contact = SupportContact.verified, let url = URL(string: "tel:\(contact.phone)") {
                Link(destination: url) { Label(contact.name + " · " + contact.phone, systemImage: "phone") }
            }
        }
    }
}

/// What follows a saved entry: support, or a summary and a question.
struct ReflectionSection: View {
    @Environment(DiaryStore.self) private var store
    @Environment(VoiceSession.self) private var session
    @Environment(Reflector.self) private var reflector
    let entry: Entry
    var answer: (() -> Void)?

    var body: some View {
        if DistressCheck.matches(entry.transcript) {
            SupportSection()
        } else if reflector.entryID == entry.id, session.state == .reflecting {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text("আপনার লেখাটি পড়ছি…")
                    Spacer()
                    Button("থামান") { session.cancel() }.buttonStyle(.bordered)
                }
            }
        } else if let question = entry.question {
            Section {
                if let summary = entry.summary { Text(summary).accessibilityIdentifier("summary") }
                Text(question).font(.headline).accessibilityIdentifier("question")
                if !entry.tags.isEmpty {
                    Text(verbatim: entry.tags.map { "#\($0)" }.joined(separator: " ")).font(.footnote).foregroundStyle(Color.quiet)
                }
                if let answer { Button("উত্তর দিন", action: answer).accessibilityIdentifier("answer") }
            }
        } else {
            Section {
                Button("একটি প্রশ্ন নিন") { reflector.reflect(on: entry, in: store, session: session) }
                    .disabled(session.state == .listening)
            }
        }
    }
}
