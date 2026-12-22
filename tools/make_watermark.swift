// Turns a monochrome painting on white paper into a template watermark: a white image whose
// alpha is how dark each pixel is. The app tints it (`.renderingMode(.template)`), so the same
// asset works in light and dark mode.
//
//     swift tools/make_watermark.swift input.jpg output.png
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count == 3,
      let source = NSImage(contentsOfFile: args[1]),
      let cg = source.cgImage(forProposedRect: nil, context: nil, hints: nil)
else {
    FileHandle.standardError.write("usage: make_watermark input output.png\n".data(using: .utf8)!)
    exit(1)
}

let width = cg.width, height = cg.height
var pixels = [UInt8](repeating: 0, count: width * height * 4)
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let ctx = CGContext(data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                    space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))

// Paper (≈ white) → transparent; the darkest strokes → opaque.
let paperFloor = 0.04, strokeRange = 0.62
for i in stride(from: 0, to: pixels.count, by: 4) {
    let r = Double(pixels[i]) / 255, g = Double(pixels[i + 1]) / 255, b = Double(pixels[i + 2]) / 255
    let darkness = 1 - (0.2126 * r + 0.7152 * g + 0.0722 * b)
    let alpha = max(0, min(1, (darkness - paperFloor) / strokeRange))
    let value = UInt8(alpha * 255)  // white, premultiplied
    pixels[i] = value
    pixels[i + 1] = value
    pixels[i + 2] = value
    pixels[i + 3] = value
}

let out = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: out)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
print("wrote \(args[2]) \(width)x\(height)")
