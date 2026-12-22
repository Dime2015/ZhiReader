import SwiftUI

/// A 60pt SwiftUI redraw of the app icon (AppIcon-Light): cream tile, a blue circle
/// cut off at the right edge, a thin ink rule on the left and 知 in near-black,
/// with the part of the glyph over the circle knocked out to the tile colour.
struct LoginMiniIcon: View {
    // Light: cream tile + near-black glyph; dark: matches AppIcon-Dark.png.
    private static let cream = Color(light: 0xF7F4EC, dark: 0x0F1216)
    private static let ink = Color(light: 0x151515, dark: 0xEDEAE2)

    var body: some View {
        // Layout is expressed in the 1024pt icon coordinate space, then scaled.
        GeometryReader { geo in
            let s = geo.size.width / 1024
            let circleCentre = CGPoint(x: 845 * s, y: 546 * s)
            let radius = 410 * s
            let glyphSize = 700 * s
            let glyphCentre = CGPoint(x: 492 * s, y: 548 * s)

            ZStack {
                Self.cream

                Circle()
                    .fill(Palette.blue)
                    .frame(width: radius * 2, height: radius * 2)
                    .position(circleCentre)

                Rectangle()
                    .fill(Self.ink)
                    .frame(width: 12 * s, height: 802 * s)
                    .position(x: 73 * s, y: 511 * s)

                glyph(size: glyphSize, centre: glyphCentre, colour: Self.ink)

                glyph(size: glyphSize, centre: glyphCentre, colour: Self.cream)
                    .mask {
                        Circle()
                            .frame(width: radius * 2, height: radius * 2)
                            .position(circleCentre)
                    }
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.08), radius: 4, y: 2)
    }

    private func glyph(size: CGFloat, centre: CGPoint, colour: Color) -> some View {
        Text("知")
            // Icon artwork: always the Songti glyph, independent of the UI font settings.
            .font(Typo.serif(size, weight: .black))
            .foregroundStyle(colour)
            .fixedSize()
            .position(centre)
    }
}

#Preview {
    LoginMiniIcon().frame(width: 60, height: 60).padding()
}
