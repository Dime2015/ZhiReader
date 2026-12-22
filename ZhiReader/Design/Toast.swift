import SwiftUI
import UIKit

/// App-wide transient message ("已复制链接", "关注失败…"), optionally with an undo button.
/// One toast at a time: a new one replaces the current one and restarts the timer.
/// Shown by every `.toastHost()` (the app root, plus sheets that present their own hierarchy).
@MainActor
@Observable
final class ToastCenter {
    enum Style: Equatable { case info, success, error }

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        let message: String
        let style: Style
        /// Title of the undo button; nil when the toast has no undo.
        let undoTitle: String?
    }

    static let shared = ToastCenter()

    private(set) var current: Toast?
    @ObservationIgnored private var undoAction: (() -> Void)?
    @ObservationIgnored private var dismissTask: Task<Void, Never>?
    @ObservationIgnored private let plainDuration: Duration
    @ObservationIgnored private let undoDuration: Duration
    /// VoiceOver announcement + haptic on show; off in tests.
    @ObservationIgnored private let feedback: Bool

    init(plainDuration: Duration = .seconds(2.4), undoDuration: Duration = .seconds(5), feedback: Bool = true) {
        self.plainDuration = plainDuration
        self.undoDuration = undoDuration
        self.feedback = feedback
    }

    /// Shows `message`, replacing any current toast. An empty message (e.g. a cancelled request's
    /// `userMessage`) shows nothing.
    func show(_ message: String, style: Style = .info, undoTitle: String? = nil, undo: (() -> Void)? = nil) {
        let text = message.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        dismissTask?.cancel()
        let toast = Toast(message: text, style: style, undoTitle: undo == nil ? nil : (undoTitle ?? "撤销"))
        current = toast
        undoAction = undo
        if feedback { announce(toast) }
        let duration = undo == nil ? plainDuration : undoDuration
        dismissTask = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled, let self, self.current?.id == toast.id else { return }
            self.dismiss()
        }
    }

    /// Runs the current toast's undo (once) and hides it.
    func performUndo() {
        let action = undoAction
        dismiss()
        action?()
    }

    func dismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        current = nil
        undoAction = nil
    }

    private func announce(_ toast: Toast) {
        AccessibilityNotification.Announcement(toast.message).post()
        switch toast.style {
        case .success: Haptics.success()
        case .error: Haptics.error()
        case .info: break
        }
    }
}

/// Dark capsule: message + optional undo button (its own accessibility element).
struct ToastCapsule: View {
    var toast: ToastCenter.Toast
    var onUndo: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            Text(toast.message)
                .font(Typo.sans(13))
                .foregroundStyle(Palette.background)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .accessibilityAddTraits(.isStaticText)
            if let undoTitle = toast.undoTitle {
                Button(action: onUndo) {
                    Text(undoTitle)
                        .font(Typo.sans(13, weight: .semibold))
                        .foregroundStyle(Palette.inverseAccent)
                        .padding(.horizontal, 6)
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.leading, 16)
        .padding(.trailing, toast.undoTitle == nil ? 16 : 8)
        .padding(.vertical, toast.undoTitle == nil ? 10 : 0)
        .background(Palette.ink.opacity(0.94), in: Capsule())
        .padding(.horizontal, Metrics.gutter)
        .accessibilityElement(children: .contain)
    }
}

private struct ToastHostModifier: ViewModifier {
    var bottomInset: CGFloat

    func body(content: Content) -> some View {
        content.overlay(alignment: .bottom) {
            ToastOverlayView(bottomInset: bottomInset)
        }
    }
}

private struct ToastOverlayView: View {
    var bottomInset: CGFloat
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var dragOffset: CGFloat = 0

    var body: some View {
        let center = ToastCenter.shared
        ZStack {
            if let toast = center.current {
                ToastCapsule(toast: toast) { center.performUndo() }
                    .id(toast.id)
                    .offset(y: dragOffset)
                    .opacity(Double(max(0.25, 1 - dragOffset / 90)))
                    .gesture(
                        DragGesture(minimumDistance: 8)
                            .onChanged { value in
                                guard value.translation.height > 0 else { return }
                                dragOffset = value.translation.height
                            }
                            .onEnded { value in
                                if value.translation.height > 36 || value.predictedEndTranslation.height > 70 {
                                    dragOffset = 0
                                    center.dismiss()
                                } else {
                                    withAnimation(Motion.anim(Motion.interactive, reduceMotion: reduceMotion)) {
                                        dragOffset = 0
                                    }
                                }
                            }
                    )
                    .transition(
                        reduceMotion
                            ? .opacity
                            : .move(edge: .bottom).combined(with: .scale(scale: 0.94)).combined(with: .opacity)
                    )
            }
        }
        .padding(.bottom, bottomInset)
        .animation(Motion.springOrFade(Motion.snappy, reduceMotion: reduceMotion), value: center.current?.id)
        .onChange(of: center.current?.id) { _, _ in dragOffset = 0 }
    }
}

extension View {
    /// Overlays the app-wide toast at the bottom, `bottomInset` above the safe area
    /// (the root passes the tab bar height).
    func toastHost(bottomInset: CGFloat = 16) -> some View {
        modifier(ToastHostModifier(bottomInset: bottomInset))
    }
}

/// Copies a link and confirms it with the app-wide toast.
@MainActor
enum LinkCopy {
    static func copy(_ url: URL) {
        UIPasteboard.general.string = url.absoluteString
        ToastCenter.shared.show("已复制链接", style: .success)
    }
}

/// Prepared haptic generators for responsive micro-interactions across navigation, toggles, and feedback.
@MainActor
enum Haptics {
    private static let impactLight: UIImpactFeedbackGenerator = {
        let g = UIImpactFeedbackGenerator(style: .light)
        g.prepare()
        return g
    }()
    private static let selectionGenerator: UISelectionFeedbackGenerator = {
        let g = UISelectionFeedbackGenerator()
        g.prepare()
        return g
    }()
    private static let notificationGenerator: UINotificationFeedbackGenerator = {
        let g = UINotificationFeedbackGenerator()
        g.prepare()
        return g
    }()

    static func toggle() {
        impactLight.impactOccurred()
        impactLight.prepare()
    }

    static func selection() {
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
    }

    static func success() {
        notificationGenerator.notificationOccurred(.success)
        notificationGenerator.prepare()
    }

    static func error() {
        notificationGenerator.notificationOccurred(.error)
        notificationGenerator.prepare()
    }
}
