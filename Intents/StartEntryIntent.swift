import AppIntents
import Observation

/// Opens the app and starts listening once the diary is unlocked.
struct StartEntryIntent: AppIntent {
    static let title: LocalizedStringResource = "ডায়েরিতে নতুন লেখা শুরু করুন"
    static let description = IntentDescription("অ্যাপ খোলে, আর আনলক হলে শুনতে শুরু করে।")
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        EntryRequest.shared.isPending = true
        return .result()
    }
}

struct NibhritoShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartEntryIntent(),
                    phrases: ["\(.applicationName)-এ নতুন লেখা শুরু করো", "\(.applicationName) ডায়েরি শুরু করো"],
                    shortTitle: "নতুন লেখা", systemImageName: "mic")
    }
}

/// Waits here while the app launches and the owner unlocks it.
@MainActor @Observable
final class EntryRequest {
    static let shared = EntryRequest()
    var isPending = false
}
