import AppKit
import ImageIO
import UniformTypeIdentifiers
import Vision
import CoreImage

enum Bitmap {
    static let space = CGColorSpace(name: CGColorSpace.sRGB)!
    static let ci = CIContext(options: [.cacheIntermediates: false])

    static func draw(_ size: CGSize, body: (CGContext) -> Void) -> CGImage? {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1,
              size.width * size.height <= 125_000_000, size.longest <= 100_000,
              let context = CGContext(data: nil, width: Int(size.width.rounded()), height: Int(size.height.rounded()), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.translateBy(x: 0, y: CGFloat(context.height))
        context.scaleBy(x: 1, y: -1)
        context.interpolationQuality = .high
        body(context)
        return context.makeImage()
    }

    static func load(_ url: URL, limit: Int? = nil) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { throw UserFailure("Couldn't open this image.") }
        let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let w = (info?[kCGImagePropertyPixelWidth] as? Int) ?? 0
        let h = (info?[kCGImagePropertyPixelHeight] as? Int) ?? 0
        guard limit != nil || Double(w) * Double(h) <= 125_000_000 else { throw UserFailure("This image is larger than 125 megapixels.") }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: limit ?? max(max(w, h), 1)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw UserFailure("This image format couldn't be decoded.")
        }
        return image
    }

    static func encode(_ image: CGImage, type: UTType = .png) throws -> Data {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else { throw UserFailure("Couldn't create the image file.") }
        let rendered: CGImage
        if type == .jpeg, let flat = Bitmap.draw(image.size, body: { c in
            c.setFillColor(CGColor(gray: 1, alpha: 1))
            c.fill(image.size.rect)
            c.paint(image, in: image.size.rect)
        }) { rendered = flat } else { rendered = image }
        CGImageDestinationAddImage(dest, rendered, [kCGImageDestinationLossyCompressionQuality: 0.94] as CFDictionary)
        guard CGImageDestinationFinalize(dest) else { throw UserFailure("Couldn't encode the image.") }
        return data as Data
    }

    static func thumbnail(_ image: CGImage, maxSize: CGFloat = 640) -> CGImage {
        let size = image.size * min(1, maxSize / image.size.longest)
        return draw(size) { $0.paint(image, in: size.rect) } ?? image
    }

    static func text(in image: CGImage) throws -> String {
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        func recognize(_ level: VNRequestTextRecognitionLevel) throws -> [String] {
            let words = VNRecognizeTextRequest()
            words.recognitionLevel = level
            words.automaticallyDetectsLanguage = true
            words.usesLanguageCorrection = true
            try handler.perform([words])
            return (words.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        }

        // Some Vision configurations cannot load the accurate recognition model.
        // A failed text request must not discard a readable barcode or vice versa.
        var lines: [String]
        do {
            lines = try recognize(.accurate)
        } catch {
            lines = (try? recognize(.fast)) ?? []
        }
        let code = VNDetectBarcodesRequest()
        code.symbologies = [.qr, .aztec, .dataMatrix]
        do {
            try handler.perform([code])
            for value in (code.results ?? []).compactMap(\.payloadStringValue) where !lines.contains(value) {
                lines.append(value)
            }
        } catch {
            if lines.isEmpty { throw error }
        }
        guard !lines.isEmpty else { throw UserFailure("No readable text or QR code was found. Try selecting a larger area.") }
        return lines.joined(separator: "\n")
    }
}

extension CGImage {
    var size: CGSize { CGSize(width: width, height: height) }
    var ns: NSImage { NSImage(cgImage: self, size: size) }
}

extension CGContext {
    func paint(_ image: CGImage, in rect: CGRect) {
        saveGState()
        translateBy(x: rect.minX, y: rect.maxY)
        scaleBy(x: 1, y: -1)
        draw(image, in: rect.size.rect)
        restoreGState()
    }

    func rounded(_ rect: CGRect, _ radius: CGFloat) {
        let r = min(max(0, radius), min(rect.width, rect.height) / 2)
        addPath(CGPath(roundedRect: rect, cornerWidth: r, cornerHeight: r, transform: nil))
    }

    // Core Text draws upwards, including in a flipped view.
    func label(_ text: String, at point: CGPoint, size: CGFloat, color: CGColor, centered: Bool = false, bold: Bool = true) {
        let font = CTFontCreateWithName((bold ? "HelveticaNeue-Bold" : "HelveticaNeue-Medium") as CFString, size, nil)
        let string = NSAttributedString(string: text, attributes: [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): color
        ])
        let line = CTLineCreateWithAttributedString(string)
        let length = CTLineGetTypographicBounds(line, nil, nil, nil)
        saveGState()
        textMatrix = .identity
        translateBy(x: point.x - (centered ? length / 2 : 0), y: point.y + (centered ? CTFontGetCapHeight(font) / 2 : CTFontGetAscent(font)))
        scaleBy(x: 1, y: -1)
        textPosition = .zero
        CTLineDraw(line, self)
        restoreGState()
    }
}

@MainActor
enum Clipboard {
    static func copy(_ image: CGImage, png: Data? = nil, to pasteboard: NSPasteboard = .general) throws {
        let data = try png ?? Bitmap.encode(image)
        let item = NSPasteboardItem()
        item.setData(data, forType: .png)
        if let tiff = NSBitmapImageRep(cgImage: image).tiffRepresentation { item.setData(tiff, forType: .tiff) }
        pasteboard.clearContents()
        guard pasteboard.writeObjects([item]) else { throw UserFailure("Couldn’t write to the clipboard.") }
    }

    static func copy(_ text: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}
