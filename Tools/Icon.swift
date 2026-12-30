import AppKit
import ImageIO
import UniformTypeIdentifiers

let space = CGColorSpace(name: CGColorSpace.sRGB)!
func ink(_ hex: Int, _ opacity: CGFloat = 1) -> CGColor {
    .init(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: opacity)
}
func icon(_ pixels: Int) -> CGImage {
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = CGFloat(pixels) / 1024
    c.scaleBy(x: scale, y: scale)
    c.translateBy(x: 0, y: 1024)
    c.scaleBy(x: 1, y: -1)
    let plate = CGRect(x: 98, y: 98, width: 828, height: 828)
    let outline = CGPath(roundedRect: plate, cornerWidth: 188, cornerHeight: 188, transform: nil)
    // Porcelain ground and a single cobalt impression. Use fewer outlines
    // at small Finder sizes so each frame remains distinct.
    c.saveGState()
    c.setShadow(offset: .init(width: 0, height: -17), blur: 28, color: ink(0x121118, 0.28))
    c.setFillColor(ink(0xF7F6F1))
    c.addPath(outline)
    c.fillPath()
    c.restoreGState()
    c.addPath(outline)
    c.clip()
    let light = CGGradient(colorsSpace: space, colors: [ink(0xFFFEF9), ink(0xF7F6F1), ink(0xEBEAE4)] as CFArray, locations: nil)!
    c.drawLinearGradient(light, start: .init(x: 512, y: 98), end: .init(x: 512, y: 926), options: [])
    c.setStrokeColor(ink(0xFFFFFF, 0.85))
    c.setLineWidth(17)
    c.addPath(outline)
    c.strokePath()
    c.setLineWidth(5)
    c.setStrokeColor(ink(0x343130, 0.11))
    c.addPath(outline)
    c.strokePath()

    let count = pixels < 32 ? 3 : pixels < 64 ? 4 : pixels < 128 ? 5 : 8
    let stroke: CGFloat = pixels < 32 ? 68 : pixels < 64 ? 44 : pixels < 128 ? 33 : 23
    c.setLineWidth(stroke)
    c.setStrokeColor(ink(0x173FEA))
    for i in 0..<count {
        let t = CGFloat(i) / CGFloat(count - 1)
        c.saveGState()
        c.translateBy(x: 512 + (t - 0.5) * 339, y: 521 - (t - 0.5) * 113 - 21 * sin(t * .pi))
        c.rotate(by: (-24 + t * 48) * .pi / 180)
        let frame = CGRect(x: -122, y: -182, width: 244, height: 364)
        c.addPath(CGPath(roundedRect: frame, cornerWidth: 34, cornerHeight: 34, transform: nil))
        c.strokePath()
        c.restoreGState()
    }
    return c.makeImage()!
}

let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
for dimension in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(dimension)x\(dimension)" + (scale == 1 ? "" : "@2x") + ".png"
        let target = destination.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, icon(dimension * scale), nil)
        if !CGImageDestinationFinalize(dest) { exit(1) }
    }
}
