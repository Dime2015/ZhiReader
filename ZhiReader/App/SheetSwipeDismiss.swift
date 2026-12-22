import SwiftUI
import UIKit

/// Pure decision helpers shared by sheet and embedded-pane right-swipe gestures.
enum SwipeDismissDecision {
    /// Clearly rightward within a mild thumb arc; vertical drags stay with scroll views.
    static func shouldBegin(velocity: CGPoint, translation: CGPoint, slopeRatio: CGFloat = 1.35) -> Bool {
        velocity.x > 0 && abs(velocity.x) >= abs(velocity.y) * slopeRatio && translation.x >= 0
    }

    static func shouldBeginLeft(velocity: CGPoint, translation: CGPoint, slopeRatio: CGFloat = 1.35) -> Bool {
        velocity.x < 0 && abs(velocity.x) >= abs(velocity.y) * slopeRatio && translation.x <= 0
    }

    static func shouldCommitSheet(translationX: CGFloat, velocityX: CGFloat, isEnded: Bool) -> Bool {
        if isEnded {
            return translationX > 60 || (velocityX > 650 && translationX > 12)
        }
        return translationX > 110
    }

    static func shouldCommitPane(translationX: CGFloat, velocityX: CGFloat) -> Bool {
        translationX > 80 || (velocityX > 600 && translationX > 16)
    }

    static func shouldCommitLeft(translationX: CGFloat, velocityX: CGFloat) -> Bool {
        translationX < -72 || (velocityX < -580 && translationX < -16)
    }

    static func interactiveOffset(translationX: CGFloat) -> CGFloat {
        max(0, translationX)
    }

    @MainActor
    static func hasPushedNavigation(in controller: UIViewController) -> Bool {
        if let nav = controller as? UINavigationController, nav.viewControllers.count > 1 {
            return true
        }
        return controller.children.contains { hasPushedNavigation(in: $0) }
    }
}

extension View {
    /// Lets a sheet be closed with a right swipe from anywhere on it, like swipe-back on pushed pages.
    /// It closes exactly like swipe-down — the system's own slide-down — so the card is never moved by
    /// hand first (moving it fought the system's transition and flickered).
    /// Apply it to the sheet's root content; pass `enabled: false` while an inner stack is pushed so a
    /// right swipe goes back a level first.
    func swipeRightToDismissSheet(enabled: Bool = true) -> some View {
        modifier(SheetSwipeDismissModifier(enabled: enabled))
    }

    /// Lets an embedded pane (inside a `NavigationStack`) be closed interactively with a right swipe
    /// once its own navigation stack is at root.
    func swipeRightToClosePane(
        enabled: Bool = true,
        allowWhenPushed: Bool = false,
        onDragOffset: ((CGFloat, Bool) -> Void)? = nil,
        onClose: @escaping () -> Void
    ) -> some View {
        background(
            PaneSwipeInstaller(
                enabled: enabled,
                allowWhenPushed: allowWhenPushed,
                onDragOffset: onDragOffset,
                onClose: onClose
            )
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        )
    }

    /// Triggers an action on a clear left-swipe within the enclosing `NavigationStack` when this
    /// view owns the navigation controller's top view controller.
    func swipeLeftToAction(
        enabled: Bool = true,
        onTrigger: @escaping () -> Void
    ) -> some View {
        background(
            LeftSwipeInstaller(enabled: enabled, onTrigger: onTrigger)
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

private struct SheetSwipeDismissModifier: ViewModifier {
    var enabled: Bool
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content.background(
            SheetSwipeInstaller(enabled: enabled, onDismiss: { dismiss() })
                .frame(width: 0, height: 0)
                .accessibilityHidden(true)
        )
    }
}

private struct SheetSwipeInstaller: UIViewControllerRepresentable {
    var enabled: Bool
    var onDismiss: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.enabled = enabled
        controller.onDismiss = onDismiss
        if controller.viewIfLoaded?.window != nil {
            controller.install()
        }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.uninstall()
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var enabled = true
        var onDismiss: () -> Void = {}
        private weak var sheetController: UIViewController?
        private var pan: UIPanGestureRecognizer?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil {
                install()
            } else {
                uninstall()
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        override func viewDidDisappear(_ animated: Bool) {
            super.viewDidDisappear(animated)
            uninstall()
        }

        /// The recogniser lives on the sheet's own view; take it off when this controller goes away
        /// (it is installed again by `viewDidAppear` if the sheet comes back).
        func uninstall() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
            sheetController = nil
        }

        /// The presented sheet's container view (the card with its rounded corners).
        func install() {
            guard pan == nil else { return }
            var presented: UIViewController? = self
            while let current = presented, current.presentingViewController == nil || current.parent != nil {
                presented = current.parent
            }
            // Only inside a presented sheet; never on the app's root.
            guard let sheet = presented, sheet.presentingViewController != nil,
                  let target = sheet.presentationController?.presentedView ?? sheet.view else { return }
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.delegate = self
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = true
            target.addGestureRecognizer(recognizer)
            sheetController = sheet
            pan = recognizer
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard enabled,
                  let pan = gesture as? UIPanGestureRecognizer,
                  let view = pan.view,
                  let sheet = sheetController,
                  sheet.presentedViewController == nil,
                  !SwipeDismissDecision.hasPushedNavigation(in: sheet)
            else { return false }
            let coordView = view.window ?? view
            let velocity = pan.velocity(in: coordView)
            let translation = pan.translation(in: coordView)
            guard SwipeDismissDecision.shouldBegin(velocity: velocity, translation: translation) else { return false }
            // Same protections as swipe-back: a horizontal scroll view (code block) that can still scroll
            // back, a text selection handle, or the caret of a text field keep their own drags.
            return !SwipeGuards.shouldRefuse(pan: pan, in: view)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return scroll.contentSize.width <= scroll.bounds.width + 1
        }

        private var didDismiss = false

        /// Closes once the swipe is clearly meant: far enough while dragging, or a rightward flick on release.
        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            let coordView = view.window ?? view
            let dx = pan.translation(in: coordView).x
            let vx = pan.velocity(in: coordView).x
            switch pan.state {
            case .began:
                didDismiss = false
            case .changed:
                if SwipeDismissDecision.shouldCommitSheet(translationX: dx, velocityX: vx, isEnded: false) {
                    close()
                }
            case .ended:
                if SwipeDismissDecision.shouldCommitSheet(translationX: dx, velocityX: vx, isEnded: true) {
                    close()
                }
            default:
                break
            }
        }

        private func close() {
            guard !didDismiss else { return }
            didDismiss = true
            Haptics.toggle()
            onDismiss()
        }
    }
}

private struct PaneSwipeInstaller: UIViewControllerRepresentable {
    var enabled: Bool
    var allowWhenPushed: Bool
    var onDragOffset: ((CGFloat, Bool) -> Void)?
    var onClose: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.enabled = enabled
        controller.allowWhenPushed = allowWhenPushed
        controller.onDragOffset = onDragOffset
        controller.onClose = onClose
        if controller.viewIfLoaded?.window != nil {
            controller.install()
        }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.uninstall()
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var enabled = true
        var allowWhenPushed = false
        var onDragOffset: ((CGFloat, Bool) -> Void)?
        var onClose: () -> Void = {}
        private weak var navigation: UINavigationController?
        private var pan: UIPanGestureRecognizer?
        private var isTracking = false

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil {
                install()
            } else {
                uninstall()
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        func uninstall() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
            navigation = nil
            isTracking = false
        }

        func install() {
            guard pan == nil, let nav = navigationController, let target = nav.view else { return }
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.delegate = self
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = true
            target.addGestureRecognizer(recognizer)
            navigation = nav
            pan = recognizer
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard enabled,
                  let pan = gesture as? UIPanGestureRecognizer,
                  let nav = navigation,
                  let view = pan.view,
                  (allowWhenPushed || nav.viewControllers.count == 1),
                  nav.transitionCoordinator == nil,
                  nav.presentedViewController == nil
            else { return false }
            let coordView = view.window ?? view.superview ?? view
            let velocity = pan.velocity(in: coordView)
            let translation = pan.translation(in: coordView)
            guard SwipeDismissDecision.shouldBegin(velocity: velocity, translation: translation) else { return false }
            return !SwipeGuards.shouldRefuse(pan: pan, in: view)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return scroll.contentSize.width <= scroll.bounds.width + 1
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard let view = pan.view else { return }
            let coordView = view.window ?? view.superview ?? view
            let dx = pan.translation(in: coordView).x
            let vx = pan.velocity(in: coordView).x
            switch pan.state {
            case .began:
                isTracking = true
                onDragOffset?(SwipeDismissDecision.interactiveOffset(translationX: dx), false)
            case .changed:
                guard isTracking else { return }
                onDragOffset?(SwipeDismissDecision.interactiveOffset(translationX: dx), false)
            case .ended:
                guard isTracking else { return }
                isTracking = false
                if SwipeDismissDecision.shouldCommitPane(translationX: dx, velocityX: vx) {
                    Haptics.toggle()
                    onClose()
                } else {
                    onDragOffset?(0, true)
                }
            case .cancelled, .failed:
                guard isTracking else { return }
                isTracking = false
                onDragOffset?(0, true)
            default:
                break
            }
        }
    }
}

private struct LeftSwipeInstaller: UIViewControllerRepresentable {
    var enabled: Bool
    var onTrigger: () -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.enabled = enabled
        controller.onTrigger = onTrigger
        if controller.viewIfLoaded?.window != nil {
            controller.install()
        }
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.uninstall()
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var enabled = true
        var onTrigger: () -> Void = {}
        private weak var navigation: UINavigationController?
        private var pan: UIPanGestureRecognizer?

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            if parent != nil {
                install()
            } else {
                uninstall()
            }
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        func uninstall() {
            if let pan { pan.view?.removeGestureRecognizer(pan) }
            pan = nil
            navigation = nil
        }

        func install() {
            guard pan == nil, let nav = navigationController, let target = nav.view else { return }
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(handle(_:)))
            recognizer.delegate = self
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = true
            target.addGestureRecognizer(recognizer)
            navigation = nav
            pan = recognizer
        }

        func gestureRecognizerShouldBegin(_ gesture: UIGestureRecognizer) -> Bool {
            guard enabled,
                  let pan = gesture as? UIPanGestureRecognizer,
                  let nav = navigation,
                  let view = pan.view,
                  nav.transitionCoordinator == nil,
                  nav.presentedViewController == nil
            else { return false }
            // Only the top screen in this stack responds; buried screens stay silent.
            var owner: UIViewController? = self
            while let p = owner?.parent, p !== nav {
                owner = p
            }
            guard nav.topViewController === owner else { return false }
            let coordView = view.window ?? view.superview ?? view
            let velocity = pan.velocity(in: coordView)
            let translation = pan.translation(in: coordView)
            guard SwipeDismissDecision.shouldBeginLeft(velocity: velocity, translation: translation) else { return false }
            return !SwipeGuards.shouldRefuse(pan: pan, in: view, direction: .left)
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            false
        }

        func gestureRecognizer(_ gesture: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
            return scroll.contentSize.width <= scroll.bounds.width + 1
        }

        @objc private func handle(_ pan: UIPanGestureRecognizer) {
            guard pan.state == .ended, let view = pan.view else { return }
            let coordView = view.window ?? view.superview ?? view
            let dx = pan.translation(in: coordView).x
            let vx = pan.velocity(in: coordView).x
            if SwipeDismissDecision.shouldCommitLeft(translationX: dx, velocityX: vx) {
                Haptics.toggle()
                onTrigger()
            }
        }
    }
}
