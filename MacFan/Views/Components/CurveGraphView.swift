import MacFanCore
import SwiftUI

/// Precision telemetry fan-curve plotter on a recessed instrument bed.
public struct CurveGraphView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorScheme) private var colorScheme

    public let config: FanCurveConfig
    public let minRPM: Double
    public let maxRPM: Double
    public let currentTemp: Double
    public let shouldAnimate: Bool
    public let onUpdateConfig: (FanCurveConfig) -> Void

    private let minGraphTemp: Double = 30.0
    private let maxGraphTemp: Double = 100.0

    public init(
        config: FanCurveConfig,
        minRPM: Double,
        maxRPM: Double,
        currentTemp: Double,
        shouldAnimate: Bool,
        onUpdateConfig: @escaping (FanCurveConfig) -> Void
    ) {
        self.config = config
        self.minRPM = minRPM
        self.maxRPM = maxRPM
        self.currentTemp = currentTemp
        self.shouldAnimate = shouldAnimate
        self.onUpdateConfig = onUpdateConfig
    }

    public var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !shouldAnimate || reduceMotion)) { timeline in
            let phase = reduceMotion ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
            let pulse = (sin(phase * 3.2) + 1.0) * 0.5

            GeometryReader { geo in
                let size = geo.size
                let inset = EdgeInsets(top: 12, leading: 10, bottom: 18, trailing: 10)
                let plotRect = CGRect(
                    x: inset.leading,
                    y: inset.top,
                    width: max(1, size.width - inset.leading - inset.trailing),
                    height: max(1, size.height - inset.top - inset.bottom)
                )

                ZStack {
                    Canvas { context, _ in
                        // Calibrated dashed grid
                        let dashStyle = StrokeStyle(lineWidth: 0.75, dash: [2, 3])
                        for step in [0.25, 0.5, 0.75] {
                            let y = plotRect.minY + plotRect.height * step
                            var hLine = Path()
                            hLine.move(to: CGPoint(x: plotRect.minX, y: y))
                            hLine.addLine(to: CGPoint(x: plotRect.maxX, y: y))
                            context.stroke(hLine, with: .color(CilydeBrand.rule(for: colorScheme)), style: dashStyle)

                            let x = plotRect.minX + plotRect.width * step
                            var vLine = Path()
                            vLine.move(to: CGPoint(x: x, y: plotRect.minY))
                            vLine.addLine(to: CGPoint(x: x, y: plotRect.maxY))
                            context.stroke(vLine, with: .color(CilydeBrand.rule(for: colorScheme)), style: dashStyle)
                        }

                        // Curve polyline & subtle under-fill
                        let steps = 48
                        var curvePath = Path()
                        var fillPath = Path()

                        for i in 0...steps {
                            let t = Double(i) / Double(steps)
                            let temp = minGraphTemp + t * (maxGraphTemp - minGraphTemp)
                            let rpm = config.targetRPM(forTemperature: temp, hardwareMin: minRPM, hardwareMax: maxRPM)
                            let pt = point(forTemp: temp, rpm: rpm, in: plotRect)
                            if i == 0 {
                                curvePath.move(to: pt)
                                fillPath.move(to: CGPoint(x: pt.x, y: plotRect.maxY))
                                fillPath.addLine(to: pt)
                            } else {
                                curvePath.addLine(to: pt)
                                fillPath.addLine(to: pt)
                            }
                        }
                        fillPath.addLine(to: CGPoint(x: plotRect.maxX, y: plotRect.maxY))
                        fillPath.closeSubpath()

                        context.fill(
                            fillPath,
                            with: .linearGradient(
                                Gradient(colors: [
                                    CilydeBrand.accentLime.opacity(colorScheme == .dark ? 0.16 : 0.12),
                                    CilydeBrand.glitchCyan.opacity(0.03),
                                    .clear
                                ]),
                                startPoint: CGPoint(x: plotRect.minX, y: plotRect.minY),
                                endPoint: CGPoint(x: plotRect.minX, y: plotRect.maxY)
                            )
                        )

                        context.stroke(
                            curvePath,
                            with: .linearGradient(
                                CilydeBrand.thermalGradient(for: colorScheme),
                                startPoint: CGPoint(x: plotRect.minX, y: plotRect.midY),
                                endPoint: CGPoint(x: plotRect.maxX, y: plotRect.midY)
                            ),
                            style: StrokeStyle(lineWidth: 2, lineCap: .square, lineJoin: .miter)
                        )

                        // Live operating point crosshair reticle
                        let clampedTemp = min(maxGraphTemp, max(minGraphTemp, currentTemp))
                        let liveRPM = config.targetRPM(forTemperature: clampedTemp, hardwareMin: minRPM, hardwareMax: maxRPM)
                        let livePt = point(forTemp: clampedTemp, rpm: liveRPM, in: plotRect)
                        let liveColor = CilydeBrand.thermalColor(for: clampedTemp, scheme: colorScheme)

                        var crosshair = Path()
                        crosshair.move(to: CGPoint(x: livePt.x, y: plotRect.minY))
                        crosshair.addLine(to: CGPoint(x: livePt.x, y: plotRect.maxY))
                        crosshair.move(to: CGPoint(x: plotRect.minX, y: livePt.y))
                        crosshair.addLine(to: CGPoint(x: plotRect.maxX, y: livePt.y))
                        context.stroke(
                            crosshair,
                            with: .color(liveColor.opacity(0.32)),
                            style: StrokeStyle(lineWidth: 0.75, dash: [2, 2])
                        )

                        let ringR = 5.5 + pulse * 2.5
                        context.stroke(
                            Path(CGRect(x: livePt.x - ringR, y: livePt.y - ringR, width: ringR * 2, height: ringR * 2)),
                            with: .color(liveColor.opacity(0.35 + pulse * 0.25)),
                            lineWidth: 1
                        )
                        context.fill(
                            Path(CGRect(x: livePt.x - 2.5, y: livePt.y - 2.5, width: 5, height: 5)),
                            with: .color(liveColor)
                        )
                    }

                    // Precision square drag handles
                    let startPt = point(forTemp: config.startTemp, rpm: config.minRPMFloor, in: plotRect)
                    let maxPt = point(forTemp: config.maxTemp, rpm: config.maxRPMCap, in: plotRect)

                    Rectangle()
                        .fill(CilydeBrand.glitchCyan)
                        .frame(width: 9, height: 9)
                        .overlay(Rectangle().strokeBorder(CilydeBrand.chassis(for: colorScheme), lineWidth: 1.5))
                        .position(startPt)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    var updated = config
                                    let newTemp = temp(forX: value.location.x, in: plotRect)
                                    let newRPM = rpm(forY: value.location.y, in: plotRect)
                                    updated.startTemp = min(updated.maxTemp - 5, max(35, newTemp)).rounded()
                                    updated.minRPMFloor = min(updated.maxRPMCap - 200, max(minRPM, newRPM))
                                    onUpdateConfig(updated)
                                }
                        )

                    Rectangle()
                        .fill(CilydeBrand.glitchPink)
                        .frame(width: 9, height: 9)
                        .overlay(Rectangle().strokeBorder(CilydeBrand.chassis(for: colorScheme), lineWidth: 1.5))
                        .position(maxPt)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    var updated = config
                                    let newTemp = temp(forX: value.location.x, in: plotRect)
                                    let newRPM = rpm(forY: value.location.y, in: plotRect)
                                    updated.maxTemp = max(updated.startTemp + 5, min(95, newTemp)).rounded()
                                    updated.maxRPMCap = max(updated.minRPMFloor + 200, min(maxRPM, newRPM))
                                    onUpdateConfig(updated)
                                }
                        )

                    // Axis scale labels
                    HStack {
                        Text("30°")
                        Spacer()
                        Text("65°")
                        Spacer()
                        Text("100°C")
                    }
                    .font(CilydeBrand.mono(8.5, weight: .medium))
                    .foregroundStyle(CilydeBrand.dimText(for: colorScheme))
                    .padding(.horizontal, 10)
                    .padding(.bottom, 4)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
        .frame(height: 112)
        .background(CilydeBrand.bed(for: colorScheme))
        .overlay(
            Rectangle()
                .strokeBorder(CilydeBrand.rule(for: colorScheme), lineWidth: 1)
        )
    }

    private func point(forTemp temp: Double, rpm: Double, in rect: CGRect) -> CGPoint {
        let tx = (min(maxGraphTemp, max(minGraphTemp, temp)) - minGraphTemp) / (maxGraphTemp - minGraphTemp)
        let span = max(1.0, maxRPM - minRPM)
        let ry = (min(maxRPM, max(minRPM, rpm)) - minRPM) / span
        return CGPoint(
            x: rect.minX + tx * rect.width,
            y: rect.maxY - ry * rect.height
        )
    }

    private func temp(forX x: CGFloat, in rect: CGRect) -> Double {
        let t = min(1.0, max(0.0, Double((x - rect.minX) / rect.width)))
        return minGraphTemp + t * (maxGraphTemp - minGraphTemp)
    }

    private func rpm(forY y: CGFloat, in rect: CGRect) -> Double {
        let t = min(1.0, max(0.0, Double((rect.maxY - y) / rect.height)))
        return minRPM + t * (maxRPM - minRPM)
    }
}
