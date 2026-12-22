import SwiftUI

@main
struct ZhiReaderApp: App {
    @State private var session = ZhihuSession.shared
    @State private var settings = AppSettings.shared
    @State private var fonts = FontManager.shared
    @Environment(\.scenePhase) private var scenePhase
    private let service: any ZhihuService = LiveZhihuService(session: .shared, settings: .shared)

    init() {
        ImageCacheStore.configure()
        ReaderImageLoader.installMemoryObservers()
        StateRestoration.shared.preloadAnchors()
    }

    /// The unit-test host launches the whole app; it shows nothing and starts no downloads or requests.
    static let isRunningTests = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        || NSClassFromString("XCTestCase") != nil

    var body: some Scene {
        WindowGroup {
            if Self.isRunningTests {
                Color.clear
            } else {
                RootView()
                    .environment(session)
                    .environment(settings)
                    .environment(fonts)
                    .environment(\.zhihu, service)
                    .tint(Palette.blue)
                    // 浅色 / 深色 / 跟随系统. Every screen, the reader included, follows it.
                    .preferredColorScheme(settings.appearance.colorScheme)
                    .task {
                        fonts.downloadIfNeeded()
                        Self.purgeShareTemporaries()
                    }
                    .onChange(of: settings.keepScreenAwakeWhileReading, initial: true) { _, enabled in
                        ScreenIdleTimerCoordinator.shared.setKeepAwakeEnabled(enabled)
                    }
                    .onChange(of: scenePhase, initial: true) { _, phase in
                        let isActive = phase == .active
                        ScreenIdleTimerCoordinator.shared.setForegroundActive(isActive)
                        ReaderVideoCoordinator.shared.setForegroundActive(isActive)
                        if !isActive {
                            ReaderVideoCoordinator.shared.pauseForBackground()
                        }
                        // Persist asynchronously under a background task only on true backgrounding.
                        if phase == .background {
                            StateRestoration.shared.flushInBackground()
                            LaunchRestoreGuard.finish()
                        }
                    }
            }
        }
    }

    /// Leftovers of image/PDF sharing from earlier runs, removed off the main thread.
    private static func purgeShareTemporaries() {
        Task.detached(priority: .utility) {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("ReaderShare")
            try? FileManager.default.removeItem(at: directory)
            ReaderLongImage.purgeExportTemp()
        }
    }
}

/// Guards against a crash loop caused by restoring a saved navigation path: the flag is set while the
/// paths are restored and cleared a few seconds after the first screen appeared. If it is still set at
/// the next launch, that launch skips restoring paths (once) and clears the saved ones.
enum LaunchRestoreGuard {
    static let key = "launchInProgress"
    nonisolated(unsafe) private static var decision: Bool?

    /// Pure decision for tests: restore unless the previous launch never got to clear its flag. Sets the
    /// flag when restoring (cleared by `finish`); when skipping, clears it so the launch after restores again.
    static func resolve(defaults: UserDefaults) -> Bool {
        if defaults.bool(forKey: key) {
            defaults.removeObject(forKey: key)
            return false
        }
        defaults.set(true, forKey: key)
        return true
    }

    /// Whether navigation paths may be restored in this launch (decided once, on first use).
    @MainActor
    static func allowsRestore() -> Bool {
        if let decision { return decision }
        let allowed = resolve(defaults: .standard)
        decision = allowed
        if !allowed {
            for tab in AppTab.allCases { StateRestoration.shared.setPathData(nil, for: tab.rawValue) }
        }
        return allowed
    }

    /// The launch got far enough: a later crash is not a restore problem.
    static func finish(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: key)
    }
}

/// Window-level appearance that screens can influence.
@Observable
final class AppChrome {
    static let shared = AppChrome()
    /// Whether the app is currently in dark appearance (drives the reader theme).
    var isDarkAppearance = false
}

struct RootView: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.colorScheme) private var colorScheme
    private var isPad: Bool { UIDevice.current.userInterfaceIdiom == .pad }

    var body: some View {
        Group {
            if session.state == .loggedOut {
                LoginView()
            } else if isPad {
                PadAdaptiveRootView()
            } else {
                MainTabView()
            }
        }
        .onChange(of: colorScheme, initial: true) { _, scheme in
            AppChrome.shared.isDarkAppearance = scheme == .dark
        }
        .zhiLinkHandling()
        // The app-wide toast, over every tab and pushed page (above the tab bar when it is shown).
        .toastHost(bottomInset: session.state == .loggedOut ? 16 : 58)
    }
}

enum AppTab: String, Hashable, CaseIterable { case home, collections, history, account }

struct MainTabView: View {
    @Environment(ZhihuSession.self) private var session
    @Environment(\.zhihu) private var zhihu
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme
    @State private var tab: AppTab = StateRestoration.shared.selectedTab.flatMap(AppTab.init(rawValue:)) ?? .home
    @State private var needsBackgroundRefresh = true
    private let unread = UnreadCenter.shared

    var body: some View {
        TabView(selection: Binding(get: { tab }, set: { new in
            // Tapping the already selected 首页 tab: scroll to top / refresh (see HomeTabSignal).
            if new == tab, new == .home { HomeTabSignal.shared.reselect() }
            tab = new
        })) {
            Tab("首页", systemImage: "house", value: .home) {
                TabStack(tab: .home) { HomeView() }
            }
            Tab("收藏", systemImage: "star", value: .collections) {
                TabStack(tab: .collections) { CollectionsView() }
            }
            Tab("历史", systemImage: "clock", value: .history) {
                TabStack(tab: .history) { HistoryView() }
            }
            Tab(value: .account) {
                TabStack(tab: .account) { AccountView() }
            } label: {
                if unread.total > 0 {
                    Label {
                        Text("我的")
                    } icon: {
                        Image(uiImage: TabDotIcon.make("person.fill", selected: tab == .account, dark: colorScheme == .dark))
                    }
                    .accessibilityLabel("我的，有新消息")
                } else {
                    Label("我的", systemImage: "person")
                }
            }
        }
        .onChange(of: tab) { _, new in StateRestoration.shared.selectedTab = new.rawValue }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background { needsBackgroundRefresh = true }
        }
        .task(id: scenePhase) {
            if scenePhase == .active, needsBackgroundRefresh {
                needsBackgroundRefresh = false
                await unread.refresh(using: zhihu, loggedIn: session.isLoggedIn)
            }
        }
        // A few seconds on screen without crashing: the restored navigation paths are safe.
        .task {
            try? await Task.sleep(for: .seconds(4))
            LaunchRestoreGuard.finish()
        }
    }
}

/// One navigation stack per tab, with every `Route` registered. The stack is saved
/// (`NavigationPath.CodableRepresentation`) whenever it changes and rebuilt on launch.
struct TabStack<Root: View>: View {
    let tab: AppTab
    @ViewBuilder var root: () -> Root
    @State private var path: NavigationPath

    init(tab: AppTab, @ViewBuilder root: @escaping () -> Root) {
        self.tab = tab
        self.root = root
        _path = State(initialValue: RestoredPaths.initial(for: tab))
    }

    var body: some View {
        NavigationStack(path: $path) {
            root().withRoutes()
                .fullScreenSwipeBack()
        }
        .environment(\.pushRoute, PushRouteAction { path.append($0) })
        .onChange(of: path.count) { save() }
        // The decoded launch-time path is only needed until the stack exists.
        .onAppear { RestoredPaths.consume(tab) }
    }

    private func save() {
        let data = path.codable.flatMap { try? JSONEncoder().encode($0) }
        StateRestoration.shared.setPathData(data, for: tab.rawValue)
    }
}

/// Decodes each tab's saved navigation path once per launch. `TabStack.init` runs on every `MainTabView`
/// body pass (tab switches, unread changes) but only the first value is ever used: the decoded path is
/// kept until that stack has appeared, and every later init gets an empty path without touching UserDefaults.
enum RestoredPaths {
    nonisolated(unsafe) private static var pending: [AppTab: NavigationPath] = [:]
    nonisolated(unsafe) private static var consumed: Set<AppTab> = []

    @MainActor
    static func initial(for tab: AppTab) -> NavigationPath {
        if let cached = pending[tab] { return cached }
        if consumed.contains(tab) { return NavigationPath() }
        let path = decode(for: tab)
        pending[tab] = path
        return path
    }

    /// The tab's stack exists now; its `@State` holds the path from here on.
    static func consume(_ tab: AppTab) {
        pending[tab] = nil
        consumed.insert(tab)
    }

    @MainActor
    private static func decode(for tab: AppTab) -> NavigationPath {
        guard LaunchRestoreGuard.allowsRestore(),
              let data = StateRestoration.shared.pathData(for: tab.rawValue),
              let representation = try? JSONDecoder().decode(NavigationPath.CodableRepresentation.self, from: data)
        else { return NavigationPath() }
        return NavigationPath(representation)
    }
}

/// The system tab badge is a large fixed-size dot; this draws the tab symbol with a small blue
/// dot baked in. Drawn as an original-colour image, so the selected / unselected colours are
/// applied here instead of by the tab bar.
enum TabDotIcon {
    /// Rendered icons by (symbol, selected, dark): the tab bar label is rebuilt on every body pass.
    nonisolated(unsafe) private static var cache: [String: UIImage] = [:]

    static func make(_ systemName: String, selected: Bool, dark: Bool) -> UIImage {
        let key = "\(systemName)|\(selected)|\(dark)"
        if let cached = cache[key] { return cached }
        let image = render(systemName, selected: selected, dark: dark)
        cache[key] = image
        return image
    }

    private static func render(_ systemName: String, selected: Bool, dark: Bool) -> UIImage {
        let config = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium, scale: .large)
        let traits = UITraitCollection(userInterfaceStyle: dark ? .dark : .light)
        let ink = selected ? UIColor(Palette.blue) : UIColor.label
        guard let symbol = UIImage(systemName: systemName, withConfiguration: config)?
            .withTintColor(ink.resolvedColor(with: traits), renderingMode: .alwaysOriginal) else { return UIImage() }
        let pad: CGFloat = 4, dot: CGFloat = 7
        let size = CGSize(width: symbol.size.width + pad * 2, height: symbol.size.height + pad * 2)
        return UIGraphicsImageRenderer(size: size).image { _ in
            symbol.draw(at: CGPoint(x: pad, y: pad))
            let rect = CGRect(x: size.width - pad - dot + 2.5, y: pad - 2.5, width: dot, height: dot)
            UIColor(Palette.blue).resolvedColor(with: traits).setFill()
            UIBezierPath(ovalIn: rect).fill()
        }.withRenderingMode(.alwaysOriginal)
    }
}
