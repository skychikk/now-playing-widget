import CoreImage
import SwiftUI
import UIKit

/// Colors pulled from the album cover so every track gets its own mood.
struct Palette {
    let top: Color
    let bottom: Color
    let accent: Color
    /// Second bright color: the other end of the Pulse gradient.
    let accent2: Color

    init(top: UIColor, bottom: UIColor, accent: UIColor, accent2: UIColor? = nil) {
        self.top = Color(uiColor: top)
        self.bottom = Color(uiColor: bottom)
        self.accent = Color(uiColor: accent)
        self.accent2 = Color(uiColor: accent2 ?? top.vivid())
    }

    init(colors top: Color, bottom: Color, accent: Color, accent2: Color) {
        self.top = top
        self.bottom = bottom
        self.accent = accent
        self.accent2 = accent2
    }

    init?(image: UIImage) {
        guard
            let upper = image.averageColor(inUnitRect: CGRect(x: 0, y: 0, width: 1, height: 0.5)),
            let lower = image.averageColor(inUnitRect: CGRect(x: 0, y: 0.5, width: 1, height: 0.5))
        else { return nil }
        self.init(
            top: upper.tuned(saturation: 1.15, brightness: 0.42),
            bottom: lower.tuned(saturation: 1.25, brightness: 0.14),
            accent: upper.vivid(),
            accent2: lower.vivid()
        )
    }

    static func preset(seed: UInt64) -> Palette {
        let presets: [(UInt32, UInt32, UInt32)] = [
            (0x5B2A86, 0x140A2E, 0xFF5FA2), // violet night
            (0x0F4C75, 0x06141F, 0x3DE3FF), // deep ocean
            (0x8A2D1F, 0x1C0806, 0xFFB443), // sunset
            (0x1E5B3A, 0x061710, 0x5CFFB0), // aurora
            (0x3A2B8C, 0x0B0820, 0xA78BFF), // lavender
            (0x7A1846, 0x18040E, 0xFF7A59), // ember
        ]
        let p = presets[Int(seed % UInt64(presets.count))]
        return Palette(top: UIColor(hex: p.0), bottom: UIColor(hex: p.1), accent: UIColor(hex: p.2))
    }

    static let idle = Palette(top: UIColor(hex: 0x23264A), bottom: UIColor(hex: 0x07081A), accent: UIColor(hex: 0x8FA8FF))
}

private let sharedCIContext = CIContext(options: [.workingColorSpace: NSNull()])

extension UIImage {
    /// Average color of a region; `unitRect` uses top-left origin, 0...1 coordinates.
    func averageColor(inUnitRect unitRect: CGRect) -> UIColor? {
        guard let ci = CIImage(image: self) else { return nil }
        let e = ci.extent
        // Core Image has a bottom-left origin.
        let rect = CGRect(
            x: e.minX + e.width * unitRect.minX,
            y: e.minY + e.height * (1 - unitRect.maxY),
            width: e.width * unitRect.width,
            height: e.height * unitRect.height
        )
        guard
            let filter = CIFilter(name: "CIAreaAverage", parameters: [
                kCIInputImageKey: ci,
                kCIInputExtentKey: CIVector(cgRect: rect),
            ]),
            let output = filter.outputImage
        else { return nil }

        var pixel = [UInt8](repeating: 0, count: 4)
        sharedCIContext.render(
            output, toBitmap: &pixel, rowBytes: 4,
            bounds: CGRect(origin: output.extent.origin, size: CGSize(width: 1, height: 1)),
            format: .RGBA8, colorSpace: nil
        )
        return UIColor(
            red: CGFloat(pixel[0]) / 255,
            green: CGFloat(pixel[1]) / 255,
            blue: CGFloat(pixel[2]) / 255,
            alpha: 1
        )
    }
}

extension UIColor {
    convenience init(hex: UInt32) {
        self.init(
            red: CGFloat((hex >> 16) & 0xFF) / 255,
            green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255,
            alpha: 1
        )
    }

    private var hsb: (h: CGFloat, s: CGFloat, b: CGFloat) {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return (h, s, b)
    }

    func tuned(saturation multiplier: CGFloat, brightness: CGFloat) -> UIColor {
        let c = hsb
        return UIColor(hue: c.h, saturation: min(1, c.s * multiplier), brightness: brightness, alpha: 1)
    }

    /// A bright, saturated version for highlights; near-grey covers get soft white.
    func vivid() -> UIColor {
        let c = hsb
        if c.s < 0.12 { return UIColor(white: 0.95, alpha: 1) }
        return UIColor(hue: c.h, saturation: max(0.55, min(1, c.s * 1.3)), brightness: 1, alpha: 1)
    }
}
