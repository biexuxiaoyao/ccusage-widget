import SwiftUI

/// Screen-Time-style proportional share bar: hairline track with an accent
/// fill whose width is proportional to `value / top`. Shared by the widget
/// card and the detail window so both stay visually identical.
public struct ShareBar: View {
    public let value: Double
    public let top: Double
    public let height: CGFloat
    public var minWidth: CGFloat

    public init(value: Double, top: Double, height: CGFloat, minWidth: CGFloat = 3) {
        self.value = value
        self.top = top
        self.height = height
        self.minWidth = minWidth
    }

    public var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule()
                    .fill(Color.primary.opacity(0.08))
                    .frame(height: height)
                Capsule()
                    .fill(Color.accentColor)
                    .frame(width: max(minWidth, geo.size.width * UsageFormat.share(value, top)),
                           height: height)
            }
        }
        .frame(height: height)
    }
}
