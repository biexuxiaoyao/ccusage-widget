import SwiftUI
import WidgetKit
import CCUsageCore
import os.log

private let wlog = OSLog(subsystem: "com.xuyao.ccusage-widget.widget", category: "timeline")

struct UsageEntry: TimelineEntry {
    let date: Date
    let summary: UsageSummary?
    let failure: String?
    /// refresh-state.json sidecar (attempt/success/error timestamps); nil
    /// when the file is missing or undecodable — freshness then grades on
    /// generatedAt alone.
    let refreshState: RefreshState?
    /// Privacy mode snapshotted from settings.json at timeline build time
    /// (same dual-written file the status app toggles). Money renders as
    /// "••••" while true; token counts stay visible.
    let privacyMode: Bool
}

struct UsageTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: Date(), summary: nil, failure: nil, refreshState: nil,
                   privacyMode: false)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let entry = entry()
        os_log("getTimeline entries=%d summary=%{public}@ failure=%{public}@ period=%{public}@ privacy=%{public}@",
               log: wlog, type: .default, 1,
               entry.summary != nil ? "yes" : "no",
               entry.failure ?? "-", entry.monthPeriod,
               entry.privacyMode ? "on" : "off")
        // The launchd job rewrites usage.json every 10 minutes; ask WidgetKit
        // for a refresh a bit faster so the widget tracks it closely. The
        // system may defer; the next system reload still picks up the file.
        let next = Date().addingTimeInterval(300)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func entry() -> UsageEntry {
        let (summary, reason) = UsageStore.loadWithReason()
        let refreshState = UsageStore.loadRefreshState()
        let privacyMode = SettingsStore.load().privacyMode
        os_log("entry() load=%{public}@ failure=%{public}@",
               log: wlog, type: .default,
               summary != nil ? "ok" : "nil",
               reason ?? "-")
        return UsageEntry(date: Date(), summary: summary, failure: reason,
                          refreshState: refreshState, privacyMode: privacyMode)
    }
}

// MARK: - Apple macOS design language primitives
//
// Mac widgets on macOS 26 are rendered on the system clear-glass material:
// the card background is the OS's, tinted by the wallpaper and adapting to
// light/dark on its own. We therefore do NOT paint an opaque background;
// depth and day/night come from Apple's own vocabulary instead:
//   - semantic foreground styles (.primary/.secondary/.tertiary)
//   - vibrancy materials for inner panels (ultraThinMaterial)
//   - hairline separators (NSColor.separator, adaptive)
//   - SF Pro hierarchy: rounded bold hero, tabular figures for numbers
//   - one accent (system accent color) for the proportional share bars
//   - continuous-corner rounded rectangles, 0.5pt hairline strokes

enum WidgetMetrics {
    static let panelPadding: CGFloat = 10
    static let panelCorner: CGFloat = 12
    static let hairline: CGFloat = 0.5
    static let barHeight: CGFloat = 3
    static let refreshSide: CGFloat = 22
}

private extension View {
    /// Recessed panel: adaptive translucent fill + hairline stroke.
    /// (Widget surfaces on macOS 26 composite Material over the content,
    /// so inner panels use explicit semantic opacity instead of materials.)
    func widgetPanel() -> some View {
        self
            .padding(WidgetMetrics.panelPadding)
            .background(
                Color.primary.opacity(0.055),
                in: RoundedRectangle(cornerRadius: WidgetMetrics.panelCorner, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: WidgetMetrics.panelCorner, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.07), lineWidth: WidgetMetrics.hairline)
            )
    }
}

private struct WidgetHairline: View {
    var body: some View {
        Rectangle()
            .fill(Color(nsColor: .separatorColor))
            .frame(height: WidgetMetrics.hairline)
            .accessibilityHidden(true)
    }
}

struct UsageWidgetView: View {
    var entry: UsageEntry
    var family: WidgetFamily

    /// Money rendering honouring the entry's privacy-mode snapshot: fixed
    /// "••••" mask when on, real currency otherwise. Tokens are never
    /// masked (not sensitive).
    private func money(_ value: Double) -> String {
        entry.privacyMode ? UsageFormat.maskedMoney(value) : UsageFormat.money(value)
    }

    /// Deep link registered by the host app (CFBundleURLTypes in package.sh):
    /// tapping anywhere on the card opens the app's detail window. The
    /// in-card refresh button keeps its own App Intent tap target.
    static let detailURL = URL(string: "ccusage-widget://detail")!

    var body: some View {
        if let summary = entry.summary {
            Group {
                if family == .systemSmall {
                    smallBody(summary)
                } else {
                    mediumBody(summary)
                }
            }
            .widgetURL(Self.detailURL)
        } else {
            VStack(alignment: .leading, spacing: 6) {
                Text(verbatim: "ccusage")
                    .font(.headline)
                Text(localized("no.data"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .widgetURL(Self.detailURL)
        }
    }

    /// Borderless symbol control on a small material disc — the macOS
    /// toolbar/vibrancy idiom for in-widget actions.
    private var refreshButton: some View {
        Button(intent: RefreshUsageIntent()) {
            Image(systemName: "arrow.clockwise")
                .font(.system(size: 11, weight: .semibold))
                .frame(width: WidgetMetrics.refreshSide, height: WidgetMetrics.refreshSide)
                .background(Circle().fill(Color.primary.opacity(0.10)))
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.08), lineWidth: WidgetMetrics.hairline))
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .accessibilityLabel(localized("intent.refresh.title"))
        .help(localized("intent.refresh.subtitle"))
    }

    @ViewBuilder
    private func smallBody(_ s: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            headerRow
            Text(money(s.month.cost))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: localized("today.cost"), money(s.today.cost)))
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .monospacedDigit()
                Text(String(format: localized("today.tokens"), UsageFormat.tokens(s.today.tokens)))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .monospacedDigit()
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func mediumBody(_ s: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 14) {
                VStack(alignment: .leading, spacing: 0) {
                    headerRow
                    VStack(alignment: .leading, spacing: 0) {
                        ForEach(Array(periodRows(s).enumerated()), id: \.offset) { index, row in
                            if index > 0 { WidgetHairline().padding(.vertical, 6) }
                            metricRow(label: row.0, cost: row.1.cost, tokens: row.1.tokens, hero: row.2)
                        }
                    }
                    .padding(.top, 8)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                VStack(alignment: .leading, spacing: 6) {
                    Text(localized("by.agent.month"))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize()
                    agentPanel(s)
                        .frame(width: 132)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// Inline freshness indicator for the title row: fresh → nothing;
    /// stale → short "N min ago" caption; expired (age or lastError) →
    /// single-line orange warning. It used to be a bottom banner row that
    /// added ~16pt on stale/expired and got clipped by the fixed medium
    /// surface height; keeping it inside the title row (one line, tail
    /// truncation) means the card can never overflow. Semantic styles only —
    /// no Material on widget surfaces (AGENTS.md convention).
    @ViewBuilder
    private var inlineFreshness: some View {
        let grade = UsageFormat.freshness(generatedAt: entry.summary?.generatedAt,
                                          lastError: entry.refreshState?.lastError,
                                          now: entry.date)
        switch grade {
        case .fresh:
            EmptyView()
        case .stale:
            Text(String(format: localized("freshness.stale.short"),
                        staleAgeMinutes(entry.summary?.generatedAt)))
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        case .expired:
            let hasError = !(entry.refreshState?.lastError ?? "").isEmpty
            HStack(spacing: 3) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 9, weight: .semibold))
                Text(localized(hasError ? "freshness.expired.error" : "freshness.expired"))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            .font(.caption2)
            .foregroundStyle(.orange)
        }
    }

    /// Whole minutes since `generatedAt` (ISO-8601, with or without
    /// fractional seconds — same tolerance as UsageFormat's parser) for the
    /// short "%d min ago" inline label. Clamped to ≥ 1; only reachable in
    /// the stale band (15–60 min), so 0 is a defensive fallback.
    private func staleAgeMinutes(_ iso: String?) -> Int {
        guard let iso, !iso.isEmpty else { return 0 }
        for withFractional in [true, false] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = withFractional
                ? [.withInternetDateTime, .withFractionalSeconds]
                : [.withInternetDateTime]
            if let generated = formatter.date(from: iso) {
                return max(1, Int(entry.date.timeIntervalSince(generated) / 60))
            }
        }
        return 0
    }

    /// "ccusage · 2026-12" label, inline freshness (stale/expired only),
    /// plus the refresh action — shared by both sizes.
    private var headerRow: some View {
        HStack(alignment: .top) {
            sectionHeader
            inlineFreshness
            Spacer(minLength: 4)
            refreshButton
        }
    }

    /// The three period rows of the medium card, in display order.
    private func periodRows(_ s: UsageSummary) -> [(String, UsagePeriod, Bool)] {
        [(localized("period.month"), s.month, true),
         (localized("period.week"), s.week, false),
         (localized("period.today"), s.today, false)]
    }

    @ViewBuilder
    private func agentPanel(_ s: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            // 口径统一：条形宽度 = 该 agent 成本占全体 agents 成本总和的份额，
            // 与明细窗（DetailView 的 `let total = s.agents.reduce(0.0) { $0 + $1.cost }`）
            // 及 README"份额条"语义一致。旧实现分母用首名成本，卡片条形会被误读成
            // "相对第一名的比例"；改用总量后条形变短是预期结果，不做视觉补偿。
            // 分母为 0 或空列表时 UsageFormat.share 已钳制为 0，无需额外守卫。
            let total = s.agents.reduce(0.0) { $0 + $1.cost }
            ForEach(Array(s.agents.prefix(4).enumerated()), id: \.offset) { _, agent in
                agentRow(agent, total: total)
            }
            if s.agents.isEmpty {
                Text("—")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .widgetPanel()
    }

    /// "ccusage · 2026-12" — brand + period stays verbatim, secondary style.
    /// Single line: with the inline stale label competing for title-row
    /// width, an unbounded header would wrap to two lines on the small
    /// card and eat the row height the inline fix is meant to save.
    private var sectionHeader: some View {
        Text(verbatim: "ccusage · \(entry.monthPeriod)")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
    }

    @ViewBuilder
    private func metricRow(label: String, cost: Double, tokens: Int64, hero: Bool) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 6) {
                Text(verbatim: label)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize()
                Spacer(minLength: 6)
                Text(money(cost))
                    .font(hero
                        ? .system(size: 20, weight: .bold, design: .rounded)
                        : .system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .fixedSize()
                    .widgetAccentable()
            }
            Text(UsageFormat.tokensWithUnit(tokens))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .fixedSize()
        }
    }

    /// Screen-Time-style proportional share bar: name + tabular cost over a
    /// hairline track filled in the system accent, width ∝ share of the TOTAL
    /// cost across all agents (same denominator as the detail window).
    @ViewBuilder
    private func agentRow(_ agent: AgentUsage, total: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(agent.name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(money(agent.cost))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            ShareBar(value: agent.cost, top: total,
                     height: WidgetMetrics.barHeight, minWidth: WidgetMetrics.barHeight)
        }
    }
}

private extension UsageEntry {
    /// Period label for the header; falls back to an empty suffix.
    var monthPeriod: String {
        summary?.month.period ?? ""
    }
}

struct CCUsageSmallWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.small, provider: UsageTimelineProvider()) { entry in
            UsageWidgetView(entry: entry, family: .systemSmall)
        }
        .configurationDisplayName(Text("widget.name"))
        .description(Text("widget.description"))
        .supportedFamilies([.systemSmall])
    }
}

struct CCUsageMediumWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: WidgetKind.medium, provider: UsageTimelineProvider()) { entry in
            UsageWidgetView(entry: entry, family: .systemMedium)
        }
        .configurationDisplayName(Text("widget.name.detail"))
        .description(Text("widget.description.detail"))
        .supportedFamilies([.systemMedium])
    }
}

@main
struct CCUsageWidgetBundle: WidgetBundle {
    var body: some Widget {
        CCUsageSmallWidget()
        CCUsageMediumWidget()
    }
}
