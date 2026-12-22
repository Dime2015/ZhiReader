import SwiftUI

/// Unified motion tokens, Reduce Motion adapters, tactile button styles, and skeleton shimmer.
enum Motion {
    /// Toggles, segmented controls, tab indicators, pill selections.
    static let snappy = Animation.spring(response: 0.28, dampingFraction: 0.86)
    /// Drawers, split-pane resizing, disclosure expand/collapse.
    static let smooth = Animation.spring(response: 0.36, dampingFraction: 0.90)
    /// Primary interactive reactions (vote, favorite, like glyphs).
    static let bouncy = Animation.spring(response: 0.32, dampingFraction: 0.68)
    /// Live finger tracking for interactive drag gestures.
    static let interactive = Animation.interactiveSpring(response: 0.25, dampingFraction: 0.86)
    /// Asynchronous image / metadata reveal.
    static let quickFade = Animation.easeOut(duration: 0.16)

    /// Returns `nil` when Reduce Motion is enabled, eliminating spring movement.
    static func anim(_ animation: Animation, reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : animation
    }

    /// Collapses a spring into a brief fade under Reduce Motion instead of removing transitions outright.
    static func springOrFade(_ spring: Animation, reduceMotion: Bool) -> Animation {
        reduceMotion ? .easeInOut(duration: 0.12) : spring
    }
}

/// Subtle ink-wash press highlight for full-width list rows (zero scale jitter during fast scrolling).
struct TactileRowButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(configuration.isPressed ? Palette.ink.opacity(0.055) : Color.clear)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: configuration.isPressed)
    }
}

/// Tactile press compression for editorial cards, continuation surfaces, and preview tiles.
struct TactileCardButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.9 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: configuration.isPressed)
    }
}

/// Tactile micro-scale for toolbar icons, action bar buttons, and floating pills.
struct TactileIconButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(!reduceMotion && configuration.isPressed ? 0.90 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(reduceMotion ? nil : Motion.snappy, value: configuration.isPressed)
    }
}

/// Lightweight opacity pulse for loading skeletons (static when Reduce Motion is active or scene is inactive).
struct ShimmerPulse: ViewModifier {
    @State private var pulse = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var scenePhase

    private var isActive: Bool {
        !reduceMotion && scenePhase == .active
    }

    func body(content: Content) -> some View {
        content
            .opacity(pulse && isActive ? 0.55 : 1)
            .animation(isActive ? .easeInOut(duration: 0.9).repeatForever(autoreverses: true) : nil, value: pulse)
            .onAppear { pulse = isActive }
            .onDisappear { pulse = false }
            .onChange(of: scenePhase) { _, _ in pulse = isActive }
            .onChange(of: reduceMotion) { _, _ in pulse = isActive }
    }
}

extension View {
    func shimmerPulse() -> some View {
        modifier(ShimmerPulse())
    }
}
