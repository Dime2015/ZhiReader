import UIKit

enum HorizontalSwipeDirection {
    case right
    case left
}

/// Checks shared by the full-screen horizontal swipe gestures (swipe-back on pushed screens,
/// swipe-to-dismiss on sheets, left-swipe to comments): a drag that belongs to something else —
/// a horizontal scroll view, a text selection, the caret — must not steal the drag.
@MainActor
enum SwipeGuards {
    /// Where the pan's finger first touched, in `root`'s coordinates.
    static func startPoint(of pan: UIPanGestureRecognizer, in root: UIView) -> CGPoint {
        let location = pan.location(in: root)
        let translation = pan.translation(in: root)
        return CGPoint(x: location.x - translation.x, y: location.y - translation.y)
    }

    /// True when the touch should stay with its own content instead of starting the swipe.
    static func shouldRefuse(pan: UIPanGestureRecognizer, in root: UIView, direction: HorizontalSwipeDirection = .right) -> Bool {
        let start = startPoint(of: pan, in: root)
        let hit = root.hitTest(start, with: nil)
        return blockedByTextSelectionHandles(startingAt: start, in: root)
            || blockedByTextEditing(hit)
            || blockedByHorizontalScroll(hit, direction: direction)
    }

    /// The hit chain contains a horizontally scrollable scroll view that is not at its leading (for `.right`)
    /// or trailing (for `.left`) edge: dragging there continues scrolling it (code blocks, galleries, pagers).
    static func blockedByHorizontalScroll(_ view: UIView?, direction: HorizontalSwipeDirection = .right) -> Bool {
        var current = view
        while let v = current {
            if let scroll = v as? UIScrollView, scroll.isScrollEnabled {
                let canScrollHorizontally = scroll.contentSize.width > scroll.bounds.width + 1
                if canScrollHorizontally {
                    switch direction {
                    case .right:
                        let leftEdge = -scroll.adjustedContentInset.left
                        if scroll.contentOffset.x > leftEdge + 1 { return true }
                    case .left:
                        let rightEdge = scroll.contentSize.width - scroll.bounds.width + scroll.adjustedContentInset.right
                        if scroll.contentOffset.x < rightEdge - 1 { return true }
                    }
                }
            }
            current = v.superview
        }
        return false
    }

    /// The hit chain contains a text view / text field that is being edited (first responder) or holds a
    /// selection, so the drag moves the caret or a selection handle. A read-only text view counts only
    /// while it has a selection: merely tapping its text doesn't make a swipe-back impossible.
    static func blockedByTextEditing(_ view: UIView?) -> Bool {
        var current = view
        while let v = current {
            if let textView = v as? UITextView {
                if textView.selectedRange.length > 0 { return true }
                if textView.isEditable && textView.isFirstResponder { return true }
            } else if let field = v as? UITextField {
                if field.isFirstResponder { return true }
                if let range = field.selectedTextRange, !range.isEmpty { return true }
            }
            current = v.superview
        }
        return false
    }

    /// Dragging a handle of the reader's text selection must extend the selection. A run view can be
    /// thousands of points tall, so only the handles' neighbourhood (first and last selected line) is guarded.
    static func blockedByTextSelectionHandles(startingAt start: CGPoint, in root: UIView) -> Bool {
        guard let textView = SwipeBackController.selectedTextView, textView.window != nil,
              let range = textView.selectedTextRange, !range.isEmpty else { return false }
        let point = root.convert(start, to: textView)
        let rects = textView.selectionRects(for: range).map(\.rect).filter { !$0.isEmpty }
        guard let first = rects.first, let last = rects.last else { return false }
        return first.insetBy(dx: -44, dy: -44).contains(point) || last.insetBy(dx: -44, dy: -44).contains(point)
    }
}
