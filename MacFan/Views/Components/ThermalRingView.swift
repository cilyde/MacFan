import SwiftUI

/// Precision radial tick-gauge styled in the Cilyde Studios palette.
public struct ThermalRingView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme
    public let temperatureCelsius: Double
    public let displayText: String
    public let shouldAnimate: Bool
    public let stateLabelOverride: String?

    public init(
        temperatureCelsius: Double,
        displayText: String,
        shouldAnimate: Bool,
        stateLabelOverride: String? = nil
    ) {
        self.temperatureCelsius = temperatureCelsius
        self.displayText = displayText
        self.shouldAnimate = shouldAnimate
        self.stateLabelOverride = stateLabelOverride
    }

    private var normalizedTemp: Double {
        min(1.0, max(0.04, (temperatureCelsius - 30.0) / 65.0))
    }

    private var thermalColor: Color {
        if stateLabelOverride != nil { return CilydeBrand.subText(for: colorScheme) }
        return CilydeBrand.thermalColor(for: temperatureCelsius, scheme: colorScheme)
    }

    private var stateLabel: String {
        if let stateLabelOverride { return stateLabelOverride }
        return CilydeBrand.thermalState(for: temperatureCelsius)
    }

    public var body: some View {
        ZStack {
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let outerR = min(size.width, size.height) / 2 - 4
                let innerR = outerR - 6.5
                let tickCount = 36
                let activeCount = Int((normalizedTemp * Double(tickCount)).rounded())

                for i in 0..<tickCount {
                    let frac = Double(i) / Double(tickCount)
                    let deg = -90.0 + frac * 360.0
                    let rad = deg * .pi / 180.0
                    let isLit = temperatureCelsius > 0 && i <= activeCount
                    let isMajor = i % 9 == 0
                    let r0 = isMajor ? innerR - 2.0 : innerR
                    let p0 = CGPoint(x: center.x + cos(rad) * r0, y: center.y + sin(rad) * r0)
                    let p1 = CGPoint(x: center.x + cos(rad) * outerR, y: center.y + sin(rad) * outerR)

                    var tick = Path()
                    tick.move(to: p0)
                    tick.addLine(to: p1)
                    let color = isLit
                        ? CilydeBrand.spectrumColor(at: frac, scheme: colorScheme)
                        : CilydeBrand.rule(for: colorScheme).opacity(1.2)
                    context.stroke(
                        tick,
                        with: .color(color),
                        style: StrokeStyle(lineWidth: isMajor ? 2.2 : 1.5, lineCap: .butt)
                    )
                }
            }
            .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: normalizedTemp)

            VStack(spacing: 1) {
                AnimatedNumber(
                    displayText,
                    font: CilydeBrand.mono(19, weight: .bold),
                    color: CilydeBrand.inkText(for: colorScheme)
                )
                Text(stateLabel)
                    .font(CilydeBrand.mono(7.5, weight: .semibold))
                    .foregroundStyle(thermalColor)
                    .tracking(1.1)
            }
        }
        .frame(width: 86, height: 86)
    }
}
