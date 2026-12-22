// Renders the ZhiReader app icon (composition "B · 色块构成") in three appearances.
// Usage: swift tools/render_icons.swift
// Output: ZhiReader/Resources/Assets.xcassets/AppIcon.appiconset/AppIcon-{Light,Dark,Tinted}.png

import AppKit
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

let canvasSize = 1024
let designSize: CGFloat = 240
let scale = CGFloat(canvasSize) / designSize   // design grid -> pixels

struct Palette {
    let background: CGColor
    let circle: CGColor
    let glyph: CGColor
    let knockout: CGColor
}

func hex(_ value: UInt32) -> CGColor {
    CGColor(
        srgbRed: CGFloat((value >> 16) & 0xFF) / 255,
        green: CGFloat((value >> 8) & 0xFF) / 255,
        blue: CGFloat(value & 0xFF) / 255,
        alpha: 1
    )
}

let glyphFontSize: CGFloat = 172 * scale
let fontCandidates = ["STSongti-SC-Black", "STSongti-SC-Bold", "Songti SC"]

// CTFontCreateWithName silently falls back to a system font when the name is missing,
// so accept a candidate only if its PostScript or family name really matches.
func resolveFont() -> CTFont {
    for name in fontCandidates {
        let font = CTFontCreateWithName(name as CFString, glyphFontSize, nil)
        let postScript = CTFontCopyPostScriptName(font) as String
        let family = CTFontCopyFamilyName(font) as String
        if postScript == name || family == name {
            print("Using font \(postScript) for \(name)")
            return font
        }
    }
    fatalError("No Songti font found (tried \(fontCandidates.joined(separator: ", ")))")
}

func render(_ palette: Palette, font: CTFont, to url: URL) {
    let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    // noneSkipLast: opaque RGB bitmap, no alpha channel in the PNG.
    guard let ctx = CGContext(
        data: nil,
        width: canvasSize,
        height: canvasSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
    ) else {
        fatalError("Could not create bitmap context")
    }

    // CoreGraphics has its origin at the bottom-left; design coordinates are top-left.
    let height = CGFloat(canvasSize)
    func yFromTop(_ designY: CGFloat) -> CGFloat { height - designY * scale }

    // 1. Background
    ctx.setFillColor(palette.background)
    ctx.fill(CGRect(x: 0, y: 0, width: height, height: height))

    // 2. Solid circle, centred (198, 128), radius 96, cut off by the right edge
    let circleCenter = CGPoint(x: 198 * scale, y: yFromTop(128))
    let circleRadius = 96 * scale
    let circleRect = CGRect(
        x: circleCenter.x - circleRadius,
        y: circleCenter.y - circleRadius,
        width: circleRadius * 2,
        height: circleRadius * 2
    )
    ctx.setFillColor(palette.circle)
    ctx.fillEllipse(in: circleRect)

    // 3. Thin vertical rule: x=16, y=26, w=2.5, h=188 (top-left design coords)
    let ruleRect = CGRect(
        x: 16 * scale,
        y: yFromTop(26 + 188),
        width: 2.5 * scale,
        height: 188 * scale
    )
    ctx.setFillColor(palette.glyph)
    ctx.fill(ruleRect)

    // 4. Glyph 知: left edge x=30, baseline y=190 (top-left design coords)
    let origin = CGPoint(x: 30 * scale, y: yFromTop(190))
    func glyphLine(_ color: CGColor) -> CTLine {
        let attributed = NSAttributedString(
            string: "知",
            attributes: [
                NSAttributedString.Key(kCTFontAttributeName as String): font,
                NSAttributedString.Key(kCTForegroundColorAttributeName as String): color,
            ]
        )
        return CTLineCreateWithAttributedString(attributed)
    }

    ctx.textMatrix = .identity

    // Glyph in the glyph colour across the whole icon
    ctx.textPosition = origin
    CTLineDraw(glyphLine(palette.glyph), ctx)

    // Knockout: same glyph in the knockout colour, clipped to the circle
    ctx.saveGState()
    ctx.addEllipse(in: circleRect)
    ctx.clip()
    ctx.textPosition = origin
    CTLineDraw(glyphLine(palette.knockout), ctx)
    ctx.restoreGState()

    guard let image = ctx.makeImage() else { fatalError("makeImage failed") }
    guard let destination = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        fatalError("Could not create PNG destination at \(url.path)")
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        fatalError("Could not write \(url.path)")
    }
    print("Wrote \(url.path)")
}

let palettes: [(name: String, palette: Palette)] = [
    ("Light", Palette(
        background: hex(0xF7F4EC),
        circle: hex(0x056DE8),
        glyph: hex(0x141414),
        knockout: hex(0xF7F4EC)
    )),
    ("Dark", Palette(
        background: hex(0x0F1216),
        circle: hex(0x4C93FF),
        glyph: hex(0xEDEAE2),
        knockout: hex(0x0F1216)
    )),
    ("Tinted", Palette(
        background: hex(0x000000),
        circle: hex(0x7A7A7A),
        glyph: hex(0xEDEDED),
        knockout: hex(0x000000)
    )),
]

// tools/render_icons.swift -> project root is two levels up
let projectRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent()   // tools/
    .deletingLastPathComponent()   // project root
let outputDir = projectRoot.appendingPathComponent(
    "ZhiReader/Resources/Assets.xcassets/AppIcon.appiconset", isDirectory: true
)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let font = resolveFont()
for entry in palettes {
    let url = outputDir.appendingPathComponent("AppIcon-\(entry.name).png")
    render(entry.palette, font: font, to: url)
}
