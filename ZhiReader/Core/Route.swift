import SwiftUI

/// Every push destination in the app. Each tab owns a `NavigationStack(path:)` whose
/// root view applies `.withRoutes()` once.
/// The 我关注的 lists on the 我的 page.
enum FollowingListKind: String, Hashable, Codable, CaseIterable {
    case people, questions, topics, collections
}

enum Route: Hashable, Codable {
    case answer(id: String)
    case article(id: String)
    case daily(id: String)
    case question(id: String)
    case pin(id: String)
    case person(urlToken: String)
    case topic(id: String)
    case column(id: String)
    case collection(id: String, title: String)
    case search
    case notifications
    case notificationCategory(NotificationCategory)
    case conversation(peerID: String, name: String)
    case filterSettings
    case appearanceSettings
    case settings
    case writeAnswer(questionID: String, title: String)
    case following(FollowingListKind)

    /// Where tapping a piece of content should go.
    static func open(_ ref: ContentRef) -> Route? {
        switch ref.kind {
        case .answer: .answer(id: ref.id)
        case .article: .article(id: ref.id)
        case .pin: .pin(id: ref.id)
        case .question: .question(id: ref.id)
        case .daily: .daily(id: ref.id)
        case .video, .unknown: nil
        }
    }
}

extension View {
    func withRoutes() -> some View {
        navigationDestination(for: Route.self) { route in
            // Also installed from the pushed screen: after a restored launch the root never "appears".
            routeDestination(route).fullScreenSwipeBack()
        }
    }
}

@ViewBuilder
func routeDestination(_ route: Route) -> some View {
            switch route {
            case .answer(let id): ReaderView(source: .answer(id))
            case .article(let id): ReaderView(source: .article(id))
            case .daily(let id): ReaderView(source: .daily(id))
            case .question(let id): QuestionView(questionID: id)
            case .pin(let id): PinView(pinID: id)
            case .person(let token): PersonView(urlToken: token)
            case .topic(let id): TopicView(topicID: id)
            case .column(let id): ColumnView(columnID: id)
            case .collection(let id, let title): CollectionContentView(collectionID: id, title: title)
            case .search: SearchView()
            case .notifications: NotificationsView()
            case .notificationCategory(let category): NotificationCategoryView(category: category)
            case .conversation(let peerID, let name): ConversationView(peerID: peerID, name: name)
            case .filterSettings: FilterSettingsView()
            case .appearanceSettings: SettingsView()
            case .settings: SettingsView()
            case .writeAnswer(let questionID, let title): WriteAnswerView(questionID: questionID, questionTitle: title)
            case .following(let kind): FollowingListView(kind: kind)
            }
}

/// Pushes a route onto the enclosing tab's navigation path (so it is saved and restored like any other push).
struct PushRouteAction {
    var push: (Route) -> Void
    init(_ push: @escaping (Route) -> Void) { self.push = push }
    func callAsFunction(_ route: Route) { push(route) }
}

private struct PushRouteKey: EnvironmentKey {
    static let defaultValue: PushRouteAction? = nil
}

/// Opens a route in the iPad detail column (non-nil only in the left master pane of wide landscape).
struct OpenDetailAction {
    var open: (Route) -> Void
    init(_ open: @escaping (Route) -> Void) { self.open = open }
    func callAsFunction(_ route: Route) { open(route) }
}

private struct OpenDetailKey: EnvironmentKey {
    static let defaultValue: OpenDetailAction? = nil
}

private struct SelectedDetailRouteKey: EnvironmentKey {
    static let defaultValue: Route? = nil
}

private struct OpenPadSearchKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct OpenPadSettingsKey: EnvironmentKey {
    static let defaultValue: (() -> Void)? = nil
}

private struct OpenPadWriteAnswerKey: EnvironmentKey {
    static let defaultValue: ((String, String) -> Void)? = nil
}

private struct PadDetailEmbeddedKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var pushRoute: PushRouteAction? {
        get { self[PushRouteKey.self] }
        set { self[PushRouteKey.self] = newValue }
    }

    var openDetail: OpenDetailAction? {
        get { self[OpenDetailKey.self] }
        set { self[OpenDetailKey.self] = newValue }
    }

    var selectedDetailRoute: Route? {
        get { self[SelectedDetailRouteKey.self] }
        set { self[SelectedDetailRouteKey.self] = newValue }
    }

    var openPadSearch: (() -> Void)? {
        get { self[OpenPadSearchKey.self] }
        set { self[OpenPadSearchKey.self] = newValue }
    }

    var openPadSettings: (() -> Void)? {
        get { self[OpenPadSettingsKey.self] }
        set { self[OpenPadSettingsKey.self] = newValue }
    }

    var openPadWriteAnswer: ((String, String) -> Void)? {
        get { self[OpenPadWriteAnswerKey.self] }
        set { self[OpenPadWriteAnswerKey.self] = newValue }
    }

    var padDetailEmbedded: Bool {
        get { self[PadDetailEmbeddedKey.self] }
        set { self[PadDetailEmbeddedKey.self] = newValue }
    }
}

/// Routes taps into the split detail pane when `openDetail` is active, otherwise pushes onto `NavigationStack`.
struct AdaptiveRouteLink<Label: View>: View {
    var route: Route
    var label: Label
    @Environment(\.openDetail) private var openDetail

    init(route: Route, @ViewBuilder label: () -> Label) {
        self.route = route
        self.label = label()
    }

    var body: some View {
        if let openDetail {
            Button { openDetail(route) } label: { label }
                .buttonStyle(.plain)
        } else {
            NavigationLink(value: route) { label }
                .buttonStyle(.plain)
        }
    }
}

/// What the reader is showing.
enum ReaderSource: Hashable {
    case answer(String)
    case article(String)
    case daily(String)
}
