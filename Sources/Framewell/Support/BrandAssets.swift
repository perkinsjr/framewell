import SwiftUI

/// Bundled pictures: two canvas photographs and the welcome window's sample.
enum BrandAssets {
    private static func art(_ name: String, _ type: String = "webp") -> CGImage? {
        guard let url = Bundle.main.url(forResource: name, withExtension: type, subdirectory: "Design") else { return nil }
        return try? Bitmap.load(url)
    }
    static let poppy = art("poppy")
    static let iris = art("iris")
    static let sample = art("sample", "png")
}

extension Color {
    init(rgb: Int) { self.init(cgColor: Ink(rgb).cg) }
    static let midnight = Color(rgb: 0x1C1C1E)
    static let action = Color.adaptive(0x173FE8, 0xF2F2F3)
    static let actionInk = Color.adaptive(0xFFFFFF, 0x161617)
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
    func controlSurface(radius: CGFloat = 8, color: Color = .group) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return self.background(shape.fill(color))
            .overlay(shape.strokeBorder(Color.rule, lineWidth: 0.7).allowsHitTesting(false))
    }
}
