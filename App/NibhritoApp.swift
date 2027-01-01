import SwiftUI
import UIKit
import VoiceCore

@main
struct NibhritoApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var store = DiaryStore()
    @State private var lock = AppLock()
    private let model: LanguageModel
    @State private var reflector: Reflector
    @State private var asker: Asker
    @State private var session = VoiceSession(speech: TinyASRSpeechEngine())

    init() {
        let model = LanguageModel()
        self.model = model
        _reflector = State(initialValue: Reflector(model: model))
        _asker = State(initialValue: Asker(model: model))
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .environment(store)
                .environment(lock)
                .environment(session)
                .environment(reflector)
                .environment(asker)
                .tint(.brand)
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions _: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        _ = DownloadingModelStore.app  // reconnects to downloads that continued without us
        return true
    }

    func application(_ application: UIApplication, handleEventsForBackgroundURLSession _: String,
                     completionHandler: @escaping () -> Void) {
        nonisolated(unsafe) let done = completionHandler  // the store calls it on the main queue
        DownloadingModelStore.app.handleBackgroundEvents { done() }
    }
}

extension Color {
    /// The system's secondary text and red stay below 4.5:1 on light backgrounds; these do not.
    static let quiet = Color(uiColor: UIColor { UIColor(white: $0.userInterfaceStyle == .dark ? 0.68 : 0.36, alpha: 1) })
    static let danger = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 1, green: 0.55, blue: 0.52, alpha: 1)
            : UIColor(red: 0.70, green: 0.11, blue: 0.10, alpha: 1)
    })

    /// Dark green on light, pale green on dark; both exceed 4.5:1 against the background.
    static let brand = Color(uiColor: UIColor {
        $0.userInterfaceStyle == .dark
            ? UIColor(red: 0.61, green: 0.81, blue: 0.75, alpha: 1)
            : UIColor(red: 0.18, green: 0.36, blue: 0.31, alpha: 1)
    })
}

struct RootView: View {
    private enum Tab { case today, timeline, ask, settings }

    @Environment(DiaryStore.self) private var store
    @Environment(AppLock.self) private var lock
    @Environment(VoiceSession.self) private var session
    @Environment(Asker.self) private var asker
    let model: LanguageModel
    @State private var tab = Tab.today
    @AppStorage("setupDone") private var setupDone = false
    @State private var openFailed = false
    @Environment(\.scenePhase) private var scenePhase
    private let request = EntryRequest.shared

    /// The microphone never starts while the diary is still locked or covered.
    private var canStartEntry: Bool {
        request.isPending && scenePhase == .active && !lock.isLocked && setupDone && store.container != nil
    }

    var body: some View {
        Group {
            if !lock.hasUnlocked {
                Color(.systemBackground)
            } else if !setupDone {
                SetupView {
                    request.isPending = false  // asked for before there was a diary
                    setupDone = true
                }
            } else if let container = store.container {
                TabView(selection: $tab) {
                    TodayView(starts: canStartEntry).tabItem { Label("আজ", systemImage: "square.and.pencil") }.tag(Tab.today)
                    DiaryTimelineView().tabItem { Label("দিনলিপি", systemImage: "book") }.tag(Tab.timeline)
                    AskView().tabItem { Label("জিজ্ঞাসা", systemImage: "bubble.left.and.text.bubble.right") }.tag(Tab.ask)
                    SettingsView().tabItem { Label("সেটিংস", systemImage: "gearshape") }.tag(Tab.settings)
                }
                .modelContainer(container)
                .onChange(of: canStartEntry, initial: true) {
                    guard canStartEntry, tab != .today else { return }
                    session.cancel()
                    tab = .today
                }
                // The microphone must not stay on behind another screen.
                .onChange(of: tab) {
                    guard session.state == .listening else { return }
                    Task { await session.stop() }
                }
            } else if openFailed {
                ContentUnavailableView {
                    Label("ডায়েরি খোলা যায়নি", systemImage: "lock.iphone")
                } description: {
                    Text("ফোন আনলক করে আবার চেষ্টা করুন। আপনার লেখা মুছে যায়নি।")
                } actions: {
                    Button("আবার চেষ্টা করুন", action: open)
                }
            } else {
                Color(.systemBackground).onAppear(perform: open)
            }
        }
        // UIKit notifications arrive synchronously, before the app switcher snapshot is taken.
        .onReceive(NotificationCenter.default.publisher(for: UIScene.willDeactivateNotification)) {
            if let scene = $0.object as? UIWindowScene { lock.showCover(in: scene) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.didEnterBackgroundNotification)) { _ in
            lock.didEnterBackground()
            request.isPending = false  // or the microphone could start at some much later unlock
            session.cancel()  // what was heard so far is already in the draft
            asker.stop()
            Task { await model.release() }  // iOS forbids GPU work in the background
            try? store.persistDraft()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            if session.state == .reflecting { session.cancel() }
            asker.stop()
            Task {
                await session.releaseMemory()
                await model.release()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.willEnterForegroundNotification)) { _ in
            lock.willEnterForeground()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIScene.didActivateNotification)) {
            if let scene = $0.object as? UIWindowScene { lock.didActivate(scene) }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            if openFailed { open() }
        }
    }

    private func open() {
        do {
            try store.open()
            openFailed = false
        } catch { openFailed = true }
    }
}
