import SwiftUI
import CoreText

/// These are bundled copies of the artwork and type used on the site.
/// Registration lasts only for this process. It doesn't install a user font.
enum BrandAssets {
    static func registerFonts() {
        for name in ["Inter", "InstrumentSerif-Italic"] {
            guard let url = Bundle.main.url(forResource: name, withExtension: "ttf", subdirectory: "Design") else { continue }
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }

    private static func art(_ name: String) -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: "webp", subdirectory: "Design") else { return nil }
        return try? Bitmap.load(url)
    }
    static let poppy = art("poppy")
    static let iris = art("iris")
}

enum Botanical: String, CaseIterable {
    case poppy, iris

    var image: CGImage? { self == .poppy ? BrandAssets.poppy : BrandAssets.iris }
    var wash: Color { self == .poppy ? Color(rgb: 0xBED4F8) : Color(rgb: 0xF5DFB9) }
}

extension Color {
    init(rgb: Int) { self.init(cgColor: Ink(rgb).cg) }
    static let midnight = Color(rgb: 0x11151D)
    static let paleBlue = Color.adaptive(0xE5EDFE, 0x283854)
    static let action = Color.adaptive(0x11151D, 0xE9EFFF)
    static let actionInk = Color.adaptive(0xFFFFFF, 0x11151D)
}

/// A single decorative plate. Its crop is independent of the window size.
struct BotanicalImage: View {
    var flower: Botanical = .poppy
    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            if let image = flower.image {
                Image(decorative: image, scale: 1)
                    .resizable().interpolation(.high).scaledToFill()
                    .frame(width: size.width, height: size.height)
                    .clipped()
            } else {
                flower.wash
            }
        }.allowsHitTesting(false).accessibilityHidden(true)
    }
}

struct DisplayHeading: View {
    let lead: String
    let accent: String
    var size: CGFloat = 34
    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: size * 0.22) {
            Text(lead).font(.indexHeading(size)).tracking(-size * 0.055)
                .foregroundStyle(Color.ink)
            Text(accent).font(.editorial(size * 1.23)).tracking(-size * 0.027)
                .foregroundStyle(Color.brand)
        }
        .lineLimit(1).fixedSize()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lead + " " + accent)
        .accessibilityAddTraits(.isHeader)
    }
}

struct BrandLockup: View {
    var size: CGFloat = 21
    var body: some View {
        HStack(spacing: size * 0.34) {
            FrameFan(count: 6).frame(width: 1.93 * size, height: size * 1.27)
            Wordmark(size: size)
        }.fixedSize()
    }
}

extension View {
    /// Use on an inset group of native controls. Keep the stroke inside
    /// the hit area so adjacent rows don't acquire a dead edge.
    func controlSurface(radius: CGFloat = 14, color: Color = .surface, shadow: Bool = true) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self.background(shape.fill(color)
            .shadow(color: .black.opacity(shadow ? 0.045 : 0), radius: 4, y: 2))
            .overlay(shape.strokeBorder(Color.rule, lineWidth: 0.7).allowsHitTesting(false))
    }
}
