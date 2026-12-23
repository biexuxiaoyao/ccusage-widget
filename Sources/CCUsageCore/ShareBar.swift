import SwiftUI

/// Screen-Time-style proportional share bar: hairline track with an accent
/// fill whose width is proportional to `value / top`, clamped to 0..1
/// (see `UsageFormat.share`, which returns 0 for non-positive denominators).
/// 口径约定：`top` 必须是全体 agents 成本的**总和**（总量占比）——widget 卡片与
/// 明细窗都传总和，条形长度统一读作"占总量份额"，与 README"份额条"语义一致。
/// （历史坑：卡片曾传首名成本当分母，导致卡片与明细窗条形口径不一致。）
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
