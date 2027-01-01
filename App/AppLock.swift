import LocalAuthentication
import Observation
import SwiftUI
import UIKit

/// Locks the diary, and hides it whenever the app is not active.
///
/// The cover is a separate window because a SwiftUI overlay does not cover sheets,
/// and because it leaves half-finished edits alive underneath.
@MainActor @Observable
final class AppLock {
    static let gracePeriod: Duration = .seconds(60)

    private(set) var isEnabled: Bool
    private(set) var isLocked: Bool
    /// The diary is not even built until the first unlock after launch.
    private(set) var hasUnlocked: Bool

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let authenticate: @Sendable () async -> Bool
    @ObservationIgnored private var backgroundedAt: ContinuousClock.Instant?
    @ObservationIgnored private var isAuthenticating = false
    @ObservationIgnored private var shouldPrompt = true
    @ObservationIgnored private var window: UIWindow?

    init(defaults: UserDefaults = .standard, authenticate: @escaping @Sendable () async -> Bool = deviceOwnerCheck) {
        self.defaults = defaults
        self.authenticate = authenticate
        defaults.register(defaults: ["lockEnabled": true])
        let enabled = defaults.bool(forKey: "lockEnabled")
        isEnabled = enabled
        // Before setup there is no diary to protect, and the user has not chosen a lock yet.
        let locks = enabled && defaults.bool(forKey: "setupDone")
        isLocked = locks
        hasUnlocked = !locks
    }

    func unlock() async {
        guard isLocked, !isAuthenticating else { return }
        isAuthenticating = true
        defer { isAuthenticating = false }
        guard await authenticate() else { return }
        isLocked = false
        hasUnlocked = true
        if UIApplication.shared.applicationState == .active { hideCover() }
    }

    /// Turning the lock off needs the owner; turning it on does not.
    func setEnabled(_ on: Bool) async {
        if !on {
            guard await authenticate() else { return }
        }
        isEnabled = on
        defaults.set(on, forKey: "lockEnabled")
    }

    func didEnterBackground(now: ContinuousClock.Instant = .now) {
        backgroundedAt = now
    }

    func willEnterForeground(now: ContinuousClock.Instant = .now) {
        guard let since = backgroundedAt else { return }
        backgroundedAt = nil
        if isEnabled, now - since >= Self.gracePeriod { isLocked = true }
        if isLocked { shouldPrompt = true }
    }

    // MARK: Cover window

    func showCover(in scene: UIWindowScene) {
        if window == nil {
            let cover = UIWindow(windowScene: scene)
            cover.windowLevel = .alert + 1
            let host = UIHostingController(rootView: LockScreen(lock: self).tint(.brand))
            host.view.backgroundColor = .systemBackground
            host.view.accessibilityViewIsModal = true
            cover.rootViewController = host
            window = cover
        }
        scene.windows.forEach { $0.endEditing(true) }
        window?.isHidden = false
    }

    func didActivate(_ scene: UIWindowScene) {
        guard isLocked else { return hideCover() }
        showCover(in: scene)
        if shouldPrompt {
            // Once per lock: the system prompt itself deactivates the scene.
            shouldPrompt = false
            Task { await unlock() }
        }
    }

    private func hideCover() { window?.isHidden = true }
}

private let deviceOwnerCheck: @Sendable () async -> Bool = {
    let context = LAContext()
    do {
        return try await context.evaluatePolicy(
            .deviceOwnerAuthentication, localizedReason: String(localized: "আপনার ডায়েরি খুলুন"))
    } catch {
        // Without a device passcode there is nothing to check against, and refusing would
        // lock the owner out for good. Removing a passcode requires knowing it.
        return (error as? LAError)?.code == .passcodeNotSet
    }
}

private struct LockScreen: View {
    let lock: AppLock

    var body: some View {
        VStack(spacing: 24) {
            Text(verbatim: "নিভৃত").font(.largeTitle)
            if lock.isLocked {
                Button("ডায়েরি খুলুন") { Task { await lock.unlock() } }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
