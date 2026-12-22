import SwiftUI

/// Taps on the 首页 tab while it is already selected and showing the feed (not a pushed page —
/// the system pops those back to the feed first).
@Observable
final class HomeTabSignal {
    static let shared = HomeTabSignal()

    /// Bumped on every tap; `isDouble` when it follows the previous one within `doubleTapWindow`.
    private(set) var tap = HomeListCommand()
    /// Set by the home screen while its feed is on screen.
    @ObservationIgnored var feedVisible = false
    @ObservationIgnored private var lastTap: Date?
    static let doubleTapWindow: TimeInterval = 0.45

    func reselect(now: Date = Date()) {
        guard feedVisible else { return }
        let isDouble = lastTap.map { now.timeIntervalSince($0) < Self.doubleTapWindow } ?? false
        // A double tap is consumed, so a third quick tap starts over.
        lastTap = isDouble ? nil : now
        tap = HomeListCommand(id: tap.id + 1, action: .tabTap(double: isDouble))
    }
}

/// What a home channel's list should do; a new `id` triggers it.
struct HomeListCommand: Equatable {
    enum Action: Equatable {
        /// Tapping the selected channel title: back to the top.
        case top
        /// Tapping the 首页 tab: top if scrolled, refresh if already at the top, both on a double tap.
        case tabTap(double: Bool)
    }

    var id = 0
    var action: Action = .top

    /// What to do for this command given where the list is.
    func resolve(atTop: Bool) -> (scrollToTop: Bool, refresh: Bool) {
        switch action {
        case .top: (true, false)
        case .tabTap(let double): double ? (true, true) : (!atTop, atTop)
        }
    }
}

extension View {
    /// Runs `HomeListCommand`s on a home channel's scroll view (inside its `ScrollViewReader`).
    func homeListControl(_ command: HomeListCommand, proxy: ScrollViewProxy, refresh: @escaping () async -> Void) -> some View {
        modifier(HomeListControl(command: command, proxy: proxy, refresh: refresh))
    }
}

private struct HomeListControl: ViewModifier {
    let command: HomeListCommand
    let proxy: ScrollViewProxy
    let refresh: () async -> Void
    @State private var atTop = true
    @State private var refreshing = false
    /// True only when the list's refresh control couldn't be found (then our own spinner shows).
    @State private var fallbackSpinner = false
    @State private var list = ListScrollViewRef()

    func body(content: Content) -> some View {
        content
            .background(ListScrollViewFinder(ref: list).frame(width: 0, height: 0).accessibilityHidden(true))
            .onScrollGeometryChange(for: Bool.self) { geometry in
                geometry.contentOffset.y + geometry.contentInsets.top <= 4
            } action: { _, top in
                atTop = top
            }
            .onChange(of: command) { _, new in
                let plan = new.resolve(atTop: atTop)
                if plan.refresh {
                    runRefresh()
                } else if plan.scrollToTop {
                    withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(homeTopAnchor, anchor: .top) }
                }
            }
            // Only if the list's own refresh control couldn't be found.
            .overlay(alignment: .top) {
                if fallbackSpinner {
                    ProgressView()
                        .padding(8)
                        .background(.regularMaterial, in: Circle())
                        .padding(.top, 10)
                        .transition(.opacity.combined(with: .scale(scale: 0.8)))
                }
            }
            .animation(.easeOut(duration: 0.2), value: fallbackSpinner)
    }

    /// Looks like a finger's pull-to-refresh: the list scrolls up to reveal its refresh control, which
    /// spins while the refresh runs and then tucks away. The refresh itself is run here (triggering the
    /// control's action from code was unreliable while the list was still scrolling).
    private func runRefresh() {
        // Already refreshing (ours, or the user's own pull): a tab tap must not start a second one.
        guard !refreshing else { return }
        // The finder may have given up before the list's refresh control existed: look once more now.
        let scrollView = list.scrollView ?? list.anchor.flatMap(RefreshableScrollFinder.scrollView(from:))
        if let scrollView { list.scrollView = scrollView }
        if scrollView?.refreshControl?.isRefreshing == true { return }
        Haptics.toggle()
        if let scrollView, let control = scrollView.refreshControl {
            // Our own refresh runs; the list's refresh control only provides the familiar spinner.
            refreshing = true
            control.beginRefreshing()
            let top = -scrollView.adjustedContentInset.top - control.frame.height
            scrollView.setContentOffset(CGPoint(x: scrollView.contentOffset.x, y: top), animated: true)
            Task {
                await refresh()
                control.endRefreshing()
                refreshing = false
            }
            return
        }
        withAnimation(.easeInOut(duration: 0.3)) { proxy.scrollTo(homeTopAnchor, anchor: .top) }
        refreshing = true
        fallbackSpinner = true
        Task {
            await refresh()
            refreshing = false
            fallbackSpinner = false
        }
    }
}

/// The UIKit scroll view behind a SwiftUI `ScrollView` that has `.refreshable`.
private final class ListScrollViewRef {
    weak var scrollView: UIScrollView?
    /// The zero-size probe view the search starts from (so `runRefresh` can look again on demand).
    weak var anchor: UIView?
    var searching = false
}

/// Finds it from a zero-size view placed next to the list (see `RefreshableScrollFinder`), retrying for a
/// moment because the refresh control isn't attached on the first pass. SwiftUI calls `updateUIView` only
/// when this view's inputs change (they never do), so the search must not rely on being called repeatedly.
private struct ListScrollViewFinder: UIViewRepresentable {
    let ref: ListScrollViewRef

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        ref.anchor = view
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard ref.scrollView == nil, !ref.searching else { return }
        ref.searching = true
        RefreshableScrollFinder.find(from: view, attempts: 15) { [ref] found in
            ref.searching = false
            if let found { ref.scrollView = found }
        }
    }
}
