import SwiftData
import SwiftUI

struct DiaryTimelineView: View {
    @Query(sort: \Entry.createdAt, order: .reverse) private var entries: [Entry]
    @State private var search = ""
    @State private var mood: Mood?

    var body: some View {
        NavigationStack {
            let sections = entries.matching(search: search, mood: mood).byMonth()
            List(sections) { section in
                Section(header: Text(section.id, format: .dateTime.month(.wide).year()).foregroundStyle(Color.quiet)) {
                    ForEach(section.entries) { EntryLink(entry: $0) }
                }
            }
            .overlay {
                if entries.isEmpty {
                    ContentUnavailableView("এখনও কোনো লেখা নেই", systemImage: "book.closed",
                                           description: Text("“আজ” থেকে প্রথম লেখাটি লিখুন।"))
                } else if sections.isEmpty {
                    ContentUnavailableView("কিছু পাওয়া যায়নি", systemImage: "magnifyingglass",
                                           description: Text("অন্য শব্দ বা মেজাজ দিয়ে খুঁজুন।"))
                }
            }
            .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "লেখা খুঁজুন")
            .toolbar {
                Menu {
                    Picker("মেজাজ", selection: $mood) {
                        Text("সব মেজাজ").tag(Mood?.none)
                        ForEach(Mood.allCases) { Label($0.title, systemImage: $0.symbol).tag(Mood?.some($0)) }
                    }
                } label: {
                    Label("মেজাজ দিয়ে বাছুন", systemImage: mood == nil
                        ? "line.3.horizontal.decrease.circle" : "line.3.horizontal.decrease.circle.fill")
                }
            }
            .navigationTitle("দিনলিপি")
            .navigationDestination(for: Entry.self) { EntryView(entry: $0) }
        }
    }
}

struct EntryLink: View {
    let entry: Entry

    var body: some View {
        NavigationLink(value: entry) {
            VStack(alignment: .leading, spacing: 6) {
                Text(entry.transcript).lineLimit(3)
                HStack {
                    Text(entry.createdAt, format: .dateTime.day().month().hour().minute())
                    if let mood = entry.mood { Label(mood.title, systemImage: mood.symbol) }
                }
                .font(.footnote)
                .foregroundStyle(Color.quiet)
            }
            .padding(.vertical, 4)
        }
    }
}
