import SwiftUI

/// Crisp instrument sparkline with optional subtle under-fill and live endpoint pixel.
public struct SparklineView: View {
    public let samples: [Double]
    public let color: Color
    public let width: CGFloat
    public let height: CGFloat
    public let showFill: Bool

    public init(
        samples: [Double],
        color: Color,
        width: CGFloat = 56,
        height: CGFloat = 16,
        showFill: Bool = true
    ) {
        self.samples = samples
        self.color = color
        self.width = width
        self.height = height
        self.showFill = showFill
    }

    public var body: some View {
        Canvas { context, size in
            guard samples.count >= 2 else { return }
            let minV = (samples.min() ?? 30) - 2
            let maxV = max(minV + 6, (samples.max() ?? 80) + 2)
            let span = maxV - minV

            var linePath = Path()
            var fillPath = Path()
            var lastPoint = CGPoint.zero

            for (idx, val) in samples.enumerated() {
                let x = size.width * CGFloat(idx) / CGFloat(samples.count - 1)
                let y = size.height * (1.0 - CGFloat((val - minV) / span))
                let pt = CGPoint(x: x, y: y)
                lastPoint = pt
                if idx == 0 {
                    linePath.move(to: pt)
                    fillPath.move(to: CGPoint(x: x, y: size.height))
                    fillPath.addLine(to: pt)
                } else {
                    linePath.addLine(to: pt)
                    fillPath.addLine(to: pt)
                }
            }

            if showFill {
                fillPath.addLine(to: CGPoint(x: lastPoint.x, y: size.height))
                fillPath.closeSubpath()
                context.fill(
                    fillPath,
                    with: .linearGradient(
                        Gradient(colors: [color.opacity(0.22), color.opacity(0.0)]),
                        startPoint: CGPoint(x: 0, y: 0),
                        endPoint: CGPoint(x: 0, y: size.height)
                    )
                )
            }

            context.stroke(
                linePath,
                with: .color(color.opacity(0.92)),
                style: StrokeStyle(lineWidth: 1.25, lineCap: .square, lineJoin: .miter)
            )

            // Crisp live endpoint pixel
            context.fill(
                Path(CGRect(x: lastPoint.x - 1.5, y: lastPoint.y - 1.5, width: 3, height: 3)),
                with: .color(color)
            )
        }
        .frame(width: width, height: height)
    }
}
