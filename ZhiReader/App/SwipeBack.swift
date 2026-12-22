import SwiftUI
import UIKit

/// Full-screen, finger-following swipe-back for every pushed screen of a `NavigationStack`.
///
/// A pan gesture on the navigation controller's view drives the built-in
/// `interactivePopGestureRecognizer`'s targets, so the transition is the system's own
/// interactive, cancellable one. Used on every OS version: on iOS 26+ UIKit's own
/// `interactiveContentPopGestureRecognizer` is switched off because it does not start on
/// screens with a hidden navigation bar / back button (verified on the iOS 27 simulator).
extension View {
    /// Apply to the root view inside a `NavigationStack`.
    func fullScreenSwipeBack() -> some View {
        background(SwipeBackInstaller(controlsEnabled: false, enabled: true).frame(width: 0, height: 0).accessibilityHidden(true))
    }

    /// Apply on the root view when the stack owner needs to pause/resume swipe-back dynamically
    /// (for example, while closing an embedded comments pane before popping the navigation stack).
    func fullScreenSwipeBack(enabled: Bool) -> some View {
        background(SwipeBackInstaller(controlsEnabled: true, enabled: enabled).frame(width: 0, height: 0).accessibilityHidden(true))
    }
}

private struct SwipeBackInstaller: UIViewControllerRepresentable {
    var controlsEnabled: Bool
    var enabled: Bool

    func makeUIViewController(context: Context) -> InstallerController {
        let controller = InstallerController()
        controller.controlsEnabled = controlsEnabled
        controller.enabled = enabled
        return controller
    }

    func updateUIViewController(_ controller: InstallerController, context: Context) {
        controller.controlsEnabled = controlsEnabled
        controller.enabled = enabled
        controller.applyEnabledIfNeeded()
    }

    final class InstallerController: UIViewController {
        var controlsEnabled = false
        var enabled = true

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            install()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        private func install() {
            guard let navigation = navigationController else { return }
            SwipeBackController.install(on: navigation)
            applyEnabledIfNeeded()
        }

        func applyEnabledIfNeeded() {
            guard controlsEnabled, let navigation = navigationController else { return }
            SwipeBackController.setEnabled(enabled, on: navigation)
        }
    }
}

enum SwipeBackController {
    private static var installed = NSHashTable<UINavigationController>.weakObjects()
    private static var delegates = NSMapTable<UINavigationController, FullScreenPopDelegate>.weakToWeakObjects()

    /// The selectable text view that currently holds a text selection (reader). While it does, a
    /// right-drag that starts near the selection's handles (its first and last line) belongs to
    /// the handles, not to swipe-back.
    @MainActor private(set) static weak var selectedTextView: UITextView?

    @MainActor
    static func noteSelection(in textView: UITextView) {
        if textView.selectedRange.length > 0 {
            selectedTextView = textView
        } else if selectedTextView === textView {
            selectedTextView = nil
        }
    }

    @MainActor
    static func install(on navigation: UINavigationController) {
        if installed.contains(navigation) { return }
        installed.add(navigation)

        installFallback(on: navigation)
    }

    @MainActor
    static func setEnabled(_ enabled: Bool, on navigation: UINavigationController) {
        delegates.object(forKey: navigation)?.isEnabled = enabled
    }

    /// Installs the full-screen pan only if every private piece it relies on is present; otherwise the
    /// system's own edge swipe (`interactivePopGestureRecognizer`) stays enabled. Nothing here can raise
    /// an Objective-C exception: instance variables and selectors are looked up before they are used.
    @MainActor
    private static func installFallback(on navigation: UINavigationController) {
        guard let edge = navigation.interactivePopGestureRecognizer,
              let target = popTransitionTarget(of: edge),
              target.responds(to: popSelector)
        else { return }

        let pan = UIPanGestureRecognizer(target: target, action: popSelector)
        pan.maximumNumberOfTouches = 1
        let delegate = FullScreenPopDelegate(navigation: navigation)
        pan.delegate = delegate
        delegates.setObject(delegate, forKey: navigation)
        objc_setAssociatedObject(pan, &FullScreenPopDelegate.key, delegate, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        navigation.view.addGestureRecognizer(pan)
        // Installed: only now is the system edge gesture switched off. Ours covers the edge as well;
        // keeping both would double-drive the transition.
        edge.isEnabled = false
        if #available(iOS 26, *) {
            // iOS 26 ships its own full-content pop recogniser, but it refuses to start on screens that hide the
            // navigation bar / back button (the reader, tab roots), so on a real run it did nothing there.
            // Ours drives the same interactive transition everywhere, so keep the two from fighting.
            navigation.interactiveContentPopGestureRecognizer?.isEnabled = false
        }
    }

    private static let popSelector = Selector(("handleNavigationTransition:"))

    /// The object the system edge gesture sends the pop transition to (its first target's `target`), found
    /// through the recogniser's private `_targets` / `_target` instance variables. Nil if UIKit changed them.
    private static func popTransitionTarget(of edge: UIGestureRecognizer) -> NSObject? {
        guard let list = privateObject(of: edge, ivar: "_targets", getter: "targets") as? NSArray,
              let entry = list.firstObject as? NSObject,
              let target = privateObject(of: entry, ivar: "_target", getter: "target") as? NSObject
        else { return nil }
        return target
    }

    /// Reads an object-typed instance variable if it exists (including on superclasses); falls back to a
    /// zero-argument getter only when `responds(to:)` says it exists. Never uses KVC, which raises
    /// `NSUnknownKeyException` (uncatchable from Swift) for a missing key.
    private static func privateObject(of object: NSObject, ivar name: String, getter: String) -> AnyObject? {
        if let ivar = class_getInstanceVariable(type(of: object), name),
           let encoding = ivar_getTypeEncoding(ivar), encoding.pointee == 0x40 /* "@" */ {
            return object_getIvar(object, ivar) as? AnyObject
        }
        let selector = NSSelectorFromString(getter)
        guard object.responds(to: selector) else { return nil }
        return object.perform(selector)?.takeUnretainedValue()
    }
}

private final class FullScreenPopDelegate: NSObject, UIGestureRecognizerDelegate {
    nonisolated(unsafe) static var key: UInt8 = 0
    var isEnabled = true
    private weak var navigation: UINavigationController?

    init(navigation: UINavigationController) { self.navigation = navigation }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard isEnabled,
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let navigation,
              navigation.viewControllers.count > 1,
              navigation.transitionCoordinator == nil,
              navigation.presentedViewController == nil
        else { return false }
        let velocity = pan.velocity(in: navigation.view)
        let translation = pan.translation(in: navigation.view)
        // To the right, within about 45° of horizontal: a thumb swipe usually arcs a little.
        guard velocity.x > 0, velocity.x >= abs(velocity.y), translation.x >= 0 else { return false }
        // Text-selection handles, the caret of an editor or text field, and horizontal scroll views
        // (code blocks, galleries, pagers) that can still scroll back keep their own drags.
        return !SwipeGuards.shouldRefuse(pan: pan, in: navigation.view)
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        false
    }

    /// A vertical-only list's own pan waits for ours to decide, so a slightly diagonal right swipe goes back
    /// instead of scrolling. Ours decides on its first movement and fails at once for vertical drags, so
    /// scrolling doesn't feel delayed. Horizontal scroll views keep their own rules (see `blockedByHorizontalScroll`).
    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        guard let scroll = other.view as? UIScrollView, other === scroll.panGestureRecognizer else { return false }
        return scroll.contentSize.width <= scroll.bounds.width + 1
    }
}
