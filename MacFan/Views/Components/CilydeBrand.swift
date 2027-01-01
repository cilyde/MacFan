import AppKit
import SwiftUI

/// Cilyde Studios brand identity tokens (from Cilyde/BRAND.md).
/// High-contrast anodized hardware aesthetic: obsidian ink, acid lime, precision cyan, critical pink.
public enum CilydeBrand {
    /// Accent Lime: `#c6ff4a`
    public static let accentLime = Color(red: 0xC6 / 255.0, green: 0xFF / 255.0, blue: 0x4A / 255.0)
    /// Ink / Background: `#0a0b0d`
    public static let ink = Color(red: 0x0A / 255.0, green: 0x0B / 255.0, blue: 0x0D / 255.0)
    /// Elevated chassis panel: `#101216`
    public static let panel = Color(red: 0x10 / 255.0, green: 0x12 / 255.0, blue: 0x16 / 255.0)
    /// Recessed instrument bed: `#07080A`
    public static let recessed = Color(red: 0x07 / 255.0, green: 0x08 / 255.0, blue: 0x0A / 255.0)
    /// Primary Text: `#e8eaed`
    public static let primaryText = Color(red: 0xE8 / 255.0, green: 0xEA / 255.0, blue: 0xED / 255.0)
    /// Secondary muted text
    public static let secondaryText = Color(red: 0x8A / 255.0, green: 0x90 / 255.0, blue: 0x9A / 255.0)
    /// Tertiary technical label text
    public static let tertiaryText = Color(red: 0x56 / 255.0, green: 0x5C / 255.0, blue: 0x66 / 255.0)
    /// Muted Border / Scrollbar: `#2a2d33`
    public static let mutedBorder = Color(red: 0x2A / 255.0, green: 0x2D / 255.0, blue: 0x33 / 255.0)
    /// Subtle structural hairline
    public static let hairline = Color.white.opacity(0.085)
    /// Glitch Accent Pink: `#ff3b6b`
    public static let glitchPink = Color(red: 0xFF / 255.0, green: 0x3B / 255.0, blue: 0x6B / 255.0)
    /// Glitch Accent Cyan: `#4ad7ff`
    public static let glitchCyan = Color(red: 0x4A / 255.0, green: 0xD7 / 255.0, blue: 0xFF / 255.0)
    /// Warm intermediate accent (between lime and pink)
    public static let thermalAmber = Color(red: 0xFF / 255.0, green: 0xB0 / 255.0, blue: 0x2E / 255.0)

    /// AppKit color equivalents for the menu bar status icon.
    public static let nsAccentLime = NSColor(srgbRed: 0xC6 / 255.0, green: 0xFF / 255.0, blue: 0x4A / 255.0, alpha: 1.0)
    public static let nsGlitchPink = NSColor(srgbRed: 0xFF / 255.0, green: 0x3B / 255.0, blue: 0x6B / 255.0, alpha: 1.0)
    public static let nsGlitchCyan = NSColor(srgbRed: 0x4A / 255.0, green: 0xD7 / 255.0, blue: 0xFF / 255.0, alpha: 1.0)

    /// Adaptive chassis background
    public static func chassis(for scheme: ColorScheme) -> Color {
        scheme == .dark ? ink : Color(red: 0.945, green: 0.948, blue: 0.955)
    }

    public static func surface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? panel : Color(red: 0.985, green: 0.987, blue: 0.990)
    }

    public static func bed(for scheme: ColorScheme) -> Color {
        scheme == .dark ? recessed : Color(red: 0.905, green: 0.910, blue: 0.920)
    }

    public static func rule(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.085) : Color.black.opacity(0.10)
    }

    public static func ruleStrong(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color.white.opacity(0.16) : Color.black.opacity(0.18)
    }

    public static func inkText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? primaryText : Color(red: 0.06, green: 0.07, blue: 0.09)
    }

    public static func subText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? secondaryText : Color(red: 0.34, green: 0.36, blue: 0.40)
    }

    public static func dimText(for scheme: ColorScheme) -> Color {
        scheme == .dark ? tertiaryText : Color(red: 0.50, green: 0.53, blue: 0.58)
    }

    /// High-contrast accent safe for text/strokes in both appearances.
    public static func activeAccent(for scheme: ColorScheme) -> Color {
        scheme == .dark ? accentLime : Color(red: 0.10, green: 0.12, blue: 0.15)
    }

    /// Semantic thermal color mapped onto the Cilyde palette.
    public static func thermalColor(for celsius: Double, scheme: ColorScheme = .dark) -> Color {
        if celsius <= 0 { return subText(for: scheme) }
        if scheme == .dark {
            if celsius < 48 { return glitchCyan }
            if celsius < 60 { return accentLime }
            if celsius < 75 { return thermalAmber }
            return glitchPink
        } else {
            // High-contrast equivalents for light surfaces
            if celsius < 48 { return Color(red: 0x00 / 255.0, green: 0x7A / 255.0, blue: 0xA8 / 255.0) }
            if celsius < 60 { return Color(red: 0x4D / 255.0, green: 0x7C / 255.0, blue: 0x0F / 255.0) }
            if celsius < 75 { return Color(red: 0xB4 / 255.0, green: 0x62 / 255.0, blue: 0x00 / 255.0) }
            return Color(red: 0xD1 / 255.0, green: 0x1D / 255.0, blue: 0x4A / 255.0)
        }
    }

    /// Plain, instantly understandable temperature state label.
    public static func thermalState(for celsius: Double) -> String {
        if celsius <= 0 { return "WAIT" }
        if celsius < 48 { return "COOL" }
        if celsius < 60 { return "NORMAL" }
        if celsius < 75 { return "WARM" }
        return "HOT"
    }

    /// Interpolated color along normalized load/temperature 0...1 (Cyan -> Lime -> Amber -> Pink).
    public static func spectrumColor(at progress: Double, scheme: ColorScheme = .dark) -> Color {
        let p = min(1.0, max(0.0, progress))
        let stops: [(Double, Double, Double, Double)] = scheme == .dark
            ? [
                (0.00, 0x4A / 255.0, 0xD7 / 255.0, 0xFF / 255.0), // Cyan
                (0.42, 0xC6 / 255.0, 0xFF / 255.0, 0x4A / 255.0), // Lime
                (0.74, 0xFF / 255.0, 0xB0 / 255.0, 0x2E / 255.0), // Amber
                (1.00, 0xFF / 255.0, 0x3B / 255.0, 0x6B / 255.0)  // Pink
            ]
            : [
                (0.00, 0x00 / 255.0, 0x86 / 255.0, 0xB8 / 255.0), // Deep Cyan
                (0.42, 0x55 / 255.0, 0x8B / 255.0, 0x12 / 255.0), // Deep Lime
                (0.74, 0xC2 / 255.0, 0x6A / 255.0, 0x00 / 255.0), // Deep Amber
                (1.00, 0xD1 / 255.0, 0x1D / 255.0, 0x4A / 255.0)  // Deep Pink
            ]
        for idx in 0..<(stops.count - 1) {
            let a = stops[idx]
            let b = stops[idx + 1]
            if p >= a.0 && p <= b.0 {
                let t = (p - a.0) / max(0.0001, b.0 - a.0)
                return Color(
                    red: a.1 + (b.1 - a.1) * t,
                    green: a.2 + (b.2 - a.2) * t,
                    blue: a.3 + (b.3 - a.3) * t
                )
            }
        }
        return scheme == .dark ? glitchCyan : Color(red: 0x00 / 255.0, green: 0x86 / 255.0, blue: 0xB8 / 255.0)
    }

    public static let thermalGradient = Gradient(colors: [glitchCyan, accentLime, thermalAmber, glitchPink])

    public static func thermalGradient(for scheme: ColorScheme) -> Gradient {
        if scheme == .dark {
            return thermalGradient
        }
        return Gradient(colors: [
            spectrumColor(at: 0.0, scheme: .light),
            spectrumColor(at: 0.42, scheme: .light),
            spectrumColor(at: 0.74, scheme: .light),
            spectrumColor(at: 1.0, scheme: .light)
        ])
    }

    /// Crisp industrial typography helpers (zero rounded bubbles).
    public static func display(_ size: CGFloat, weight: Font.Weight = .bold) -> Font {
        .system(size: size, weight: weight, design: .default)
    }

    public static func mono(_ size: CGFloat, weight: Font.Weight = .medium) -> Font {
        .system(size: size, weight: weight, design: .monospaced)
    }

    /// Unmodified `cilyde-wordmark-transparent.png` bundled in the app.
    public static let wordmarkImage: NSImage? = {
        guard let url = Bundle.main.url(forResource: "cilyde-wordmark-transparent", withExtension: "png") else {
            return nil
        }
        return NSImage(contentsOf: url)
    }()

    /// Light-mode variant of the wordmark with white letters recolored to dark ink while preserving the lime dot.
    public static let lightWordmarkImage: NSImage? = {
        guard let source = wordmarkImage,
              let tiff = source.tiffRepresentation,
              let rep = NSBitmapImageRep(data: tiff) else {
            return nil
        }
        let width = rep.pixelsWide
        let height = rep.pixelsHigh
        guard let out = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: width,
            pixelsHigh: height,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return nil
        }
        for y in 0..<height {
            for x in 0..<width {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                let a = c.alphaComponent
                if a < 0.01 {
                    out.setColor(NSColor.clear, atX: x, y: y)
                    continue
                }
                let r = c.redComponent
                let g = c.greenComponent
                let b = c.blueComponent
                let chroma = max(r, max(g, b)) - min(r, min(g, b))
                if chroma < 0.22 {
                    // White/neutral wordmark letters -> crisp obsidian ink
                    out.setColor(
                        NSColor(deviceRed: 0x10 / 255.0, green: 0x12 / 255.0, blue: 0x16 / 255.0, alpha: a),
                        atX: x,
                        y: y
                    )
                } else {
                    // Accent lime dot -> slightly deepened for crisp contrast on white
                    out.setColor(
                        NSColor(deviceRed: r * 0.62, green: g * 0.72, blue: b * 0.30, alpha: a),
                        atX: x,
                        y: y
                    )
                }
            }
        }
        let img = NSImage(size: source.size)
        img.addRepresentation(out)
        return img
    }()
}

/// Renders the bundled `cilyde-wordmark-transparent.png` asset, adapting ink for light appearance.
public struct CilydeWordmarkView: View {
    @Environment(\.colorScheme) private var colorScheme
    public let height: CGFloat

    public init(height: CGFloat = 14) {
        self.height = height
    }

    public var body: some View {
        let img = colorScheme == .dark ? CilydeBrand.wordmarkImage : (CilydeBrand.lightWordmarkImage ?? CilydeBrand.wordmarkImage)
        if let nsImage = img {
            Image(nsImage: nsImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(height: height)
                .accessibilityLabel("Cilyde Studios")
        } else {
            Text("CILYDE.")
                .font(CilydeBrand.display(height, weight: .black))
                .tracking(1.4)
                .foregroundStyle(CilydeBrand.inkText(for: colorScheme))
        }
    }
}

/// Renders the MacFan wordmark with `M` and `F` slightly taller than `AC` and `AN`.
public struct MacFanWordmarkView: View {
    @Environment(\.colorScheme) private var colorScheme
    public let size: CGFloat
    public let smallSize: CGFloat
    public let weight: Font.Weight
    public let tracking: CGFloat

    public init(
        size: CGFloat = 15.5,
        smallSize: CGFloat = 11.5,
        weight: Font.Weight = .heavy,
        tracking: CGFloat = 2.0
    ) {
        self.size = size
        self.smallSize = smallSize
        self.weight = weight
        self.tracking = tracking
    }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 0) {
            Text("M").font(CilydeBrand.display(size, weight: weight))
            Text("AC").font(CilydeBrand.display(smallSize, weight: weight))
            Text("F").font(CilydeBrand.display(size, weight: weight))
            Text("AN").font(CilydeBrand.display(smallSize, weight: weight))
        }
        .tracking(tracking)
        .foregroundStyle(CilydeBrand.inkText(for: colorScheme))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("MacFan")
    }
}
