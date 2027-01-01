import SwiftUI

/// Compact precision dial for a single fan in the Cilyde Studios palette.
public struct FanSpeedometerView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public let load: Double
    public let label: String
    public let size: CGFloat

    public init(load: Double, label: String, size: CGFloat = 52) {
        self.load = min(1.0, max(0.0, load))
        self.label = label
        self.size = size
    }

    public var body: some View {
        FanSpeedometerDial(load: load, label: label, size: size)
            .animation(reduceMotion ? nil : .smooth(duration: 0.45), value: load)
    }
}

private struct FanSpeedometerDial: View, @MainActor Animatable {
    @Environment(\.colorScheme) private var colorScheme
    var load: Double
    let label: String
    let size: CGFloat

    var animatableData: Double {
        get { load }
        set { load = newValue }
    }

    var body: some View {
        let clamped = min(1.0, max(0.0, load))
        let scale = max(0.6, size / 52.0)
        let tipAccent = CilydeBrand.spectrumColor(at: clamped, scheme: colorScheme)

        ZStack {
            Canvas { context, canvasSize in
                let center = CGPoint(x: canvasSize.width / 2, y: canvasSize.height * 0.53)
                let radius = min(canvasSize.width, canvasSize.height) / 2 - 3 * scale
                let startDeg = 150.0
                let sweepDeg = 240.0
                let activeDeg = startDeg + sweepDeg * clamped

                let tickCount = 16
                let activeTicks = Int((clamped * Double(tickCount)).rounded())
                for i in 0...tickCount {
                    let frac = Double(i) / Double(tickCount)
                    let rad = (startDeg + sweepDeg * frac) * .pi / 180.0
                    let isMajor = i % 4 == 0
                    let outer = radius
                    let inner = radius - (isMajor ? 5.5 : 3.5) * scale
                    var tick = Path()
                    tick.move(to: CGPoint(x: center.x + cos(rad) * inner, y: center.y + sin(rad) * inner))
                    tick.addLine(to: CGPoint(x: center.x + cos(rad) * outer, y: center.y + sin(rad) * outer))
                    let color = (clamped > 0.005 && i <= activeTicks)
                        ? CilydeBrand.spectrumColor(at: frac, scheme: colorScheme)
                        : CilydeBrand.rule(for: colorScheme).opacity(1.2)
                    context.stroke(tick, with: .color(color), lineWidth: isMajor ? 1.8 : 1.2)
                }

                // Needle
                let needleRad = activeDeg * .pi / 180.0
                let tipLen = radius - 7.5 * scale
                var needle = Path()
                needle.move(to: center)
                needle.addLine(to: CGPoint(x: center.x + cos(needleRad) * tipLen, y: center.y + sin(needleRad) * tipLen))
                context.stroke(needle, with: .color(CilydeBrand.inkText(for: colorScheme)), lineWidth: 1.5 * scale)

                let hubR = 2.0 * scale
                context.fill(
                    Path(CGRect(x: center.x - hubR, y: center.y - hubR, width: hubR * 2, height: hubR * 2)),
                    with: .color(tipAccent)
                )
            }

            Text(label)
                .font(CilydeBrand.mono(max(7.5, 8.5 * scale), weight: .bold))
                .foregroundStyle(CilydeBrand.subText(for: colorScheme))
                .offset(y: size * 0.30)
        }
        .frame(width: size, height: size * 0.90)
    }
}
