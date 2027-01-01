import SwiftUI

public enum GlassCardProminence {
    case hero
    case standard
    case subtle
}

/// Precision anodized instrument container — sharp edges, 1px hairline border, zero card-soup blur.
public struct GlassCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let padding: CGFloat
    private let cornerRadius: CGFloat
    private let prominence: GlassCardProminence
    private let content: Content

    public init(
        padding: CGFloat = 14,
        cornerRadius: CGFloat = 4,
        prominence: GlassCardProminence = .standard,
        @ViewBuilder content: () -> Content
    ) {
        self.padding = padding
        self.cornerRadius = cornerRadius
        self.prominence = prominence
        self.content = content()
    }

    public var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        let fill: Color = switch prominence {
        case .hero: CilydeBrand.surface(for: colorScheme)
        case .standard: CilydeBrand.surface(for: colorScheme)
        case .subtle: CilydeBrand.bed(for: colorScheme)
        }

        content
            .padding(padding)
            .background(fill, in: shape)
            .overlay(
                shape.strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1)
            )
    }
}

/// Razor-sharp 1px structural hairline rule.
public struct InstrumentRule: View {
    @Environment(\.colorScheme) private var colorScheme
    public let strong: Bool

    public init(strong: Bool = false) {
        self.strong = strong
    }

    public var body: some View {
        Rectangle()
            .fill(strong ? CilydeBrand.ruleStrong(for: colorScheme) : CilydeBrand.rule(for: colorScheme))
            .frame(height: 1)
    }
}

/// Custom precision vertical hairline divider.
public struct InstrumentVerticalRule: View {
    @Environment(\.colorScheme) private var colorScheme

    public init() {}

    public var body: some View {
        Rectangle()
            .fill(CilydeBrand.rule(for: colorScheme))
            .frame(width: 1)
    }
}

/// Tactile, flat-machined hardware slider with calibrated tick track and crisp rectangular thumb.
public struct TactileSlider: View {
    @Environment(\.colorScheme) private var colorScheme
    @Binding public var value: Double
    public let range: ClosedRange<Double>
    public let step: Double
    public let accent: Color

    @State private var isDragging = false

    public init(
        value: Binding<Double>,
        in range: ClosedRange<Double>,
        step: Double = 1,
        accent: Color = CilydeBrand.accentLime
    ) {
        self._value = value
        self.range = range
        self.step = step
        self.accent = accent
    }

    private var progress: Double {
        let span = max(0.0001, range.upperBound - range.lowerBound)
        return min(1.0, max(0.0, (value - range.lowerBound) / span))
    }

    public var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width)
            let h = geo.size.height
            let thumbW: CGFloat = 8
            let usableW = max(1, w - thumbW)
            let thumbX = usableW * progress + thumbW * 0.5

            ZStack(alignment: .leading) {
                // Recessed track bed
                Rectangle()
                    .fill(CilydeBrand.bed(for: colorScheme))
                    .frame(height: 6)
                    .overlay(
                        Rectangle()
                            .strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1)
                    )

                // Active filled rail
                Rectangle()
                    .fill(accent)
                    .frame(width: max(2, thumbX), height: 4)
                    .padding(.leading, 1)

                // Calibration ticks
                Canvas { context, size in
                    let count = 12
                    for i in 0...count {
                        let x = (size.width - thumbW) * CGFloat(i) / CGFloat(count) + thumbW * 0.5
                        let isMajor = i % 4 == 0
                        let tickH: CGFloat = isMajor ? 5 : 3
                        var p = Path()
                        p.move(to: CGPoint(x: x, y: size.height - tickH))
                        p.addLine(to: CGPoint(x: x, y: size.height))
                        context.stroke(
                            p,
                            with: .color(CilydeBrand.ruleStrong(for: colorScheme).opacity(isMajor ? 0.9 : 0.45)),
                            lineWidth: 1
                        )
                    }
                }
                .allowsHitTesting(false)

                // Precision rectangular hardware thumb
                Rectangle()
                    .fill(isDragging ? accent : CilydeBrand.inkText(for: colorScheme))
                    .frame(width: thumbW, height: 14)
                    .overlay(
                        Rectangle()
                            .fill(CilydeBrand.chassis(for: colorScheme))
                            .frame(width: 2, height: 6)
                    )
                    .overlay(
                        Rectangle()
                            .strokeBorder(CilydeBrand.chassis(for: colorScheme), lineWidth: 1)
                    )
                    .position(x: thumbX, y: h * 0.5 - 1)
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { gesture in
                        isDragging = true
                        let raw = Double((gesture.location.x - thumbW * 0.5) / usableW)
                        let clamped = min(1.0, max(0.0, raw))
                        let unstepped = range.lowerBound + clamped * (range.upperBound - range.lowerBound)
                        let stepped = step > 0 ? (unstepped / step).rounded() * step : unstepped
                        value = min(range.upperBound, max(range.lowerBound, stepped))
                    }
                    .onEnded { _ in
                        isDragging = false
                    }
            )
        }
        .frame(height: 22)
    }
}

/// 40-tick linear thermal horizon gauge with sharp playhead marker.
public struct ThermalHorizonBar: View {
    @Environment(\.colorScheme) private var colorScheme
    public let temperatureCelsius: Double
    public let minTemp: Double
    public let maxTemp: Double
    public let tickCount: Int

    public init(
        temperatureCelsius: Double,
        minTemp: Double = 30,
        maxTemp: Double = 95,
        tickCount: Int = 38
    ) {
        self.temperatureCelsius = temperatureCelsius
        self.minTemp = minTemp
        self.maxTemp = maxTemp
        self.tickCount = tickCount
    }

    private var normalized: Double {
        let span = max(1, maxTemp - minTemp)
        return min(1.0, max(0.0, (temperatureCelsius - minTemp) / span))
    }

    public var body: some View {
        let activeColor = CilydeBrand.thermalColor(for: temperatureCelsius, scheme: colorScheme)
        Canvas { context, size in
            let count = max(8, tickCount)
            let gap: CGFloat = 2.0
            let barW = max(1.5, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
            let activeIndex = Int((normalized * Double(count - 1)).rounded())

            for i in 0..<count {
                let frac = Double(i) / Double(count - 1)
                let x = CGFloat(i) * (barW + gap)
                let isMajor = i == 0 || i == count - 1 || i % 9 == 0
                let isPlayhead = i == activeIndex && temperatureCelsius > 0
                let isLit = i <= activeIndex && temperatureCelsius > 0

                let rectHeight: CGFloat = isPlayhead ? size.height : (isMajor ? size.height * 0.72 : size.height * 0.50)
                let y = size.height - rectHeight
                let rect = CGRect(x: x, y: y, width: barW, height: rectHeight)

                let color: Color
                if isPlayhead {
                    color = CilydeBrand.inkText(for: colorScheme)
                } else if isLit {
                    color = CilydeBrand.spectrumColor(at: frac, scheme: colorScheme)
                } else {
                    color = CilydeBrand.rule(for: colorScheme).opacity(colorScheme == .dark ? 1.15 : 0.9)
                }

                context.fill(Path(rect), with: .color(color))
            }

            // Tiny luminous capstone directly on playhead
            if temperatureCelsius > 0 {
                let px = CGFloat(activeIndex) * (barW + gap)
                context.fill(
                    Path(CGRect(x: px - 0.5, y: 0, width: barW + 1, height: 2)),
                    with: .color(activeColor)
                )
            }
        }
        .frame(height: 14)
    }
}

/// Crisp segmented LED/bar tachometer strip for fan RPM load.
public struct SegmentedTachometerBar: View {
    @Environment(\.colorScheme) private var colorScheme
    public let load: Double
    public let segmentCount: Int

    public init(load: Double, segmentCount: Int = 28) {
        self.load = min(1.0, max(0.0, load))
        self.segmentCount = segmentCount
    }

    public var body: some View {
        Canvas { context, size in
            let count = max(8, segmentCount)
            let gap: CGFloat = 2.0
            let segW = max(2.0, (size.width - CGFloat(count - 1) * gap) / CGFloat(count))
            let litCount = Int((load * Double(count)).rounded(.up))

            for i in 0..<count {
                let frac = Double(i) / Double(max(1, count - 1))
                let x = CGFloat(i) * (segW + gap)
                let rect = CGRect(x: x, y: 0, width: segW, height: size.height)
                let isLit = load > 0.005 && i < litCount
                let color = isLit
                    ? CilydeBrand.spectrumColor(at: frac, scheme: colorScheme)
                    : CilydeBrand.rule(for: colorScheme).opacity(colorScheme == .dark ? 0.95 : 0.85)
                context.fill(Path(rect), with: .color(color))
            }
        }
        .frame(height: 5)
    }
}
