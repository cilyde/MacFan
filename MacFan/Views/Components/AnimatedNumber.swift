import SwiftUI

public struct AnimatedNumber: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private let text: String
    private let font: Font
    private let color: Color

    public init(_ text: String, font: Font = .body.monospacedDigit(), color: Color = .primary) {
        self.text = text
        self.font = font
        self.color = color
    }

    public var body: some View {
        Text(text)
            .font(font)
            .foregroundStyle(color)
            .monospacedDigit()
            .contentTransition(reduceMotion ? .identity : .numericText())
            .animation(reduceMotion ? nil : .snappy(duration: 0.12), value: text)
    }
}
