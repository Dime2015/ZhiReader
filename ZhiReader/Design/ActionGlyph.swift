import SwiftUI

/// The 赞同 / 反对 / 收藏 / 评论 icons, drawn as one family so they line up wherever they sit side by side:
/// the same 24-unit grid, the same stroke weight, rounded corners, and each shape placed by its optical
/// centre rather than its bounding box (a triangle's mass sits low, a star's sits low too).
enum ActionGlyphKind {
    case up, down, star, comment
}

struct ActionGlyph: View {
    var kind: ActionGlyphKind
    var filled = false
    /// Side of the square the glyph is drawn in.
    var size: CGFloat = 22
    /// Stroke weight in points; defaults to the grid's 1.7 units, never thinner than 1pt.
    var lineWidth: CGFloat? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pop = false

    var body: some View {
        let shape = ActionGlyphShape(kind: kind)
        let width = lineWidth ?? Swift.max(1, size * 1.7 / 24)
        let style = StrokeStyle(lineWidth: width, lineCap: .round, lineJoin: .round)
        ZStack {
            if filled { shape.fill() }
            shape.stroke(style: style)
        }
        .frame(width: size, height: size)
        .scaleEffect(pop ? 1.16 : 1)
        .onChange(of: filled) { old, new in
            guard !old, new, !reduceMotion else { return }
            withAnimation(Motion.bouncy) { pop = true }
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(150))
                withAnimation(Motion.snappy) { pop = false }
            }
        }
        .accessibilityHidden(true)
    }
}

struct ActionGlyphShape: Shape {
    var kind: ActionGlyphKind

    func path(in rect: CGRect) -> Path {
        let scale = Swift.min(rect.width, rect.height) / 24
        let origin = CGPoint(x: rect.midX - 12 * scale, y: rect.midY - 12 * scale)
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: origin.x + x * scale, y: origin.y + y * scale)
        }
        switch kind {
        case .up:
            return Self.rounded([p(12, 4.0), p(20.8, 18.8), p(3.2, 18.8)], radius: 1.7 * scale)
        case .down:
            return Self.rounded([p(12, 20.0), p(3.2, 5.2), p(20.8, 5.2)], radius: 1.7 * scale)
        case .star:
            let center = p(12, 13.0)
            let points = (0..<10).map { i -> CGPoint in
                let angle = (-90 + Double(i) * 36) * .pi / 180
                let r = (i.isMultiple(of: 2) ? 10.3 : 4.5) * scale
                return CGPoint(x: center.x + r * cos(angle), y: center.y + r * sin(angle))
            }
            return Self.rounded(points, radius: 1.1 * scale)
        case .comment:
            let body = Path(roundedRect: CGRect(origin: p(4.0, 4.6), size: CGSize(width: 16.0 * scale, height: 12.0 * scale)),
                            cornerRadius: 4.2 * scale, style: .continuous)
            let tail = Self.rounded([p(7.0, 14.8), p(11.4, 16.4), p(5.9, 20.2)], radius: 0.8 * scale)
            return body.union(tail)
        }
    }

    /// A closed polygon with every corner rounded by `radius`.
    static func rounded(_ points: [CGPoint], radius: CGFloat) -> Path {
        var path = Path()
        guard points.count > 2 else { return path }
        let last = points[points.count - 1], first = points[0]
        path.move(to: CGPoint(x: (last.x + first.x) / 2, y: (last.y + first.y) / 2))
        for i in points.indices {
            let corner = points[i]
            let next = points[(i + 1) % points.count]
            path.addArc(tangent1End: corner, tangent2End: next, radius: radius)
        }
        path.closeSubpath()
        return path
    }
}

extension NotificationCategory {
    /// The shared action glyph for categories that have one (评论 / 赞同 / 收藏); nil uses `systemImage`.
    var actionGlyph: ActionGlyphKind? {
        switch self {
        case .comment: .comment
        case .like: .up
        case .favorite: .star
        case .follow, .invite: nil
        }
    }
}
