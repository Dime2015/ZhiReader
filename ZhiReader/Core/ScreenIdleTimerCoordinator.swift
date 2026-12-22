import UIKit

/// Single coordinator owning `UIApplication.shared.isIdleTimerDisabled` for foreground reading.
/// Defaults to off (`isKeepAwakeEnabled == false`) and synchronously releases on any deactivation
/// or background transition so the system auto-lock timer always governs outside active reading.
@MainActor
final class ScreenIdleTimerCoordinator {
    static let shared = ScreenIdleTimerCoordinator()

    private(set) var isForegroundActive: Bool
    private(set) var isKeepAwakeEnabled: Bool
    private var activeReaderTokens: Set<UUID> = []
    private var lastAppliedDisabled: Bool?
    private let setIdleTimerDisabled: @MainActor (Bool) -> Void
    private let notificationCenter: NotificationCenter
    private var observers: [NSObjectProtocol] = []

    var shouldDisableIdleTimer: Bool {
        isForegroundActive && isKeepAwakeEnabled && !activeReaderTokens.isEmpty
    }

    init(
        notificationCenter: NotificationCenter = .default,
        initiallyActive: Bool = UIApplication.shared.applicationState == .active,
        isKeepAwakeEnabled: Bool = AppSettings.shared.keepScreenAwakeWhileReading,
        setIdleTimerDisabled: @escaping @MainActor (Bool) -> Void = { UIApplication.shared.isIdleTimerDisabled = $0 }
    ) {
        self.notificationCenter = notificationCenter
        self.isForegroundActive = initiallyActive
        self.isKeepAwakeEnabled = isKeepAwakeEnabled
        self.setIdleTimerDisabled = setIdleTimerDisabled
        installLifecycleObservers()
    }

    deinit {
        for observer in observers {
            notificationCenter.removeObserver(observer)
        }
    }

    func setKeepAwakeEnabled(_ enabled: Bool) {
        guard isKeepAwakeEnabled != enabled else { return }
        isKeepAwakeEnabled = enabled
        apply()
    }

    func setForegroundActive(_ active: Bool) {
        isForegroundActive = active
        apply(forceRelease: !active)
    }

    func beginReadingSession(_ token: UUID) {
        activeReaderTokens.insert(token)
        apply()
    }

    func endReadingSession(_ token: UUID) {
        activeReaderTokens.remove(token)
        apply()
    }

    private func installLifecycleObservers() {
        let deactivateNames: [Notification.Name] = [
            UIApplication.willResignActiveNotification,
            UIApplication.didEnterBackgroundNotification,
            UIScene.willDeactivateNotification,
            UIScene.didEnterBackgroundNotification,
        ]
        let activateNames: [Notification.Name] = [
            UIApplication.didBecomeActiveNotification,
            UIScene.didActivateNotification,
        ]

        // Register with `queue: nil` so UIKit main-thread transitions release synchronously before suspension.
        for name in deactivateNames {
            let observer = notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] note in
                let deactivatingScene = note.object as? UIWindowScene
                let run: @MainActor () -> Void = {
                    guard let self else { return }
                    if let deactivatingScene, Self.hasOtherForegroundActiveScene(excluding: deactivatingScene) {
                        return
                    }
                    self.setForegroundActive(false)
                }
                if Thread.isMainThread {
                    MainActor.assumeIsolated(run)
                } else {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated(run)
                    }
                }
            }
            observers.append(observer)
        }

        for name in activateNames {
            let observer = notificationCenter.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
                let run: @MainActor () -> Void = {
                    self?.setForegroundActive(true)
                }
                if Thread.isMainThread {
                    MainActor.assumeIsolated(run)
                } else {
                    DispatchQueue.main.async {
                        MainActor.assumeIsolated(run)
                    }
                }
            }
            observers.append(observer)
        }
    }

    private func apply(forceRelease: Bool = false) {
        let desired = shouldDisableIdleTimer
        if forceRelease && !desired {
            lastAppliedDisabled = false
            setIdleTimerDisabled(false)
            return
        }
        if desired == lastAppliedDisabled { return }
        if !desired && lastAppliedDisabled == nil {
            lastAppliedDisabled = false
            return
        }
        lastAppliedDisabled = desired
        setIdleTimerDisabled(desired)
    }

    static func hasOtherForegroundActiveScene(excluding deactivatingScene: UIWindowScene) -> Bool {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .contains { $0 !== deactivatingScene && $0.activationState == .foregroundActive }
    }
}
