import SwiftUI
import UIKit

extension View {
    /// Pull-to-refresh for a list that runs up under the status bar (a cover image at the top).
    /// There the system spinner sits behind the status bar / Dynamic Island and can't be seen, so it
    /// is hidden and a spinner is shown just below the status bar instead, growing as the list is pulled.
    /// With `active` false this is a plain `.refreshable`.
    func coverRefreshable(active: Bool = true, top: CGFloat = 5, action: @escaping @Sendable () async -> Void) -> some View {
        modifier(CoverRefreshModifier(active: active, top: top, action: action))
    }
}

private struct CoverRefreshModifier: ViewModifier {
    var active: Bool
    var top: CGFloat
    var action: @Sendable () async -> Void
    @State private var pull: CGFloat = 0
    @State private var refreshing = false

    /// Pull distance at which the spinner is full size (about where the system control triggers).
    private let fullPull: CGFloat = 80

    func body(content: Content) -> some View {
        if active {
            content
                .refreshable {
                    await MainActor.run { refreshing = true }
                    await action()
                    await MainActor.run { refreshing = false }
                }
                .onScrollGeometryChange(for: CGFloat.self) { geometry in
                    // Clamped here so the action only fires while pulling down, not on every frame of normal scrolling.
                    max(0, -(geometry.contentOffset.y + geometry.contentInsets.top))
                } action: { _, new in
                    pull = max(0, new)
                }
                .background(RefreshControlHider().frame(width: 0, height: 0).accessibilityHidden(true))
                .overlay(alignment: .top) { spinner }
        } else {
            content.refreshable(action: action)
        }
    }

    @ViewBuilder
    private var spinner: some View {
        let progress = refreshing ? 1 : min(1, pull / fullPull)
        if progress > 0.05 {
            ProgressView()
                .tint(Palette.ink)
                .frame(width: 34, height: 34)
                .background(Palette.background.opacity(0.85), in: Circle())
                .scaleEffect(0.5 + 0.5 * progress)
                .opacity(Double(progress))
                .padding(.top, top) // the overlay already sits below the status bar
                .allowsHitTesting(false)
                .accessibilityLabel("正在刷新")
                .transition(.opacity)
        }
    }
}

/// Makes the system refresh control of the list next to it invisible (it still drives the refresh).
private struct RefreshControlHider: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        RefreshableScrollFinder.find(from: view, attempts: 5) { scroll in
            scroll?.refreshControl?.tintColor = .clear
        }
    }
}

/// Finds the `UIScrollView` (with a refresh control) behind a SwiftUI `ScrollView` that has `.refreshable`,
/// starting from a zero-size view placed in its `.background`. Shared by `coverRefreshable` and the home tab taps.
enum RefreshableScrollFinder {
    /// One synchronous pass: the nearest ancestor whose subtree holds a refreshable scroll view that
    /// contains the probe view's centre (so each list finds itself, not a neighbour).
    static func scrollView(from view: UIView) -> UIScrollView? {
        guard view.window != nil else { return nil }
        let anchor = view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
        var node = view.superview
        for _ in 0..<6 {
            guard let current = node else { break }
            if let found = refreshableScrollView(in: current, depth: 6, containing: anchor) { return found }
            node = current.superview
        }
        return nil
    }

    /// The list and its refresh control may not exist yet on the first pass, so this retries every
    /// `delay` seconds up to `attempts` more times. `completion` runs once on the main queue with the
    /// scroll view, or nil when it was never found (or the probe view went away).
    static func find(from view: UIView, attempts: Int = 8, delay: TimeInterval = 0.12,
                     completion: @escaping (UIScrollView?) -> Void) {
        DispatchQueue.main.async { [weak view] in
            guard let view else { return completion(nil) }
            if let found = scrollView(from: view) { return completion(found) }
            guard attempts > 0 else { return completion(nil) }
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak view] in
                guard let view else { return completion(nil) }
                find(from: view, attempts: attempts - 1, delay: delay, completion: completion)
            }
        }
    }

    private static func refreshableScrollView(in view: UIView, depth: Int, containing point: CGPoint) -> UIScrollView? {
        if let scroll = view as? UIScrollView, scroll.refreshControl != nil,
           scroll.convert(scroll.bounds, to: nil).contains(point) {
            return scroll
        }
        guard depth > 0 else { return nil }
        for sub in view.subviews {
            if let found = refreshableScrollView(in: sub, depth: depth - 1, containing: point) { return found }
        }
        return nil
    }
}
