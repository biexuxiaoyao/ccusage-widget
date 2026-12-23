import SwiftUI
import WidgetKit
import CCUsageCore
import os.log

private let wlog = OSLog(subsystem: "com.xuyao.ccusage-widget.widget", category: "timeline")

struct UsageEntry: TimelineEntry {
    let date: Date
    let summary: UsageSummary?
    let failure: String?
}

struct UsageTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> UsageEntry {
        UsageEntry(date: Date(), summary: nil, failure: nil)
    }

    func getSnapshot(in context: Context, completion: @escaping (UsageEntry) -> Void) {
        completion(entry())
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<UsageEntry>) -> Void) {
        let entry = entry()
        os_log("getTimeline entries=%d summary=%{public}@ failure=%{public}@ period=%{public}@",
               log: wlog, type: .default, 1,
               entry.summary != nil ? "yes" : "no",
               entry.failure ?? "-", entry.monthPeriod)
        // The launchd job rewrites usage.json every 10 minutes; ask WidgetKit
        // for a refresh a bit faster so the widget tracks it closely. The
        // system may defer; the next system reload still picks up the file.
        let next = Date().addingTimeInterval(300)
        completion(Timeline(entries: [entry], policy: .after(next)))
    }

    private func entry() -> UsageEntry {
        let summary = UsageStore.load()
        os_log("entry() load=%{public}@ failure=%{public}@",
               log: wlog, type: .default,
               summary != nil ? "ok" : "nil",
               UsageStore.loadFailureReason() ?? "-")
        return UsageEntry(date: Date(), summary: summary, failure: summary == nil ? UsageStore.loadFailureReason() : nil)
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
            HStack(alignment: .top) {
                sectionHeader
                Spacer(minLength: 4)
                refreshButton
            }
            Text(UsageFormat.money(s.month.cost))
                .font(.system(size: 30, weight: .bold, design: .rounded))
                .monospacedDigit()
                .widgetAccentable()
            VStack(alignment: .leading, spacing: 1) {
                Text(String(format: localized("today.cost"), UsageFormat.money(s.today.cost)))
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
        HStack(alignment: .top, spacing: 14) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .top) {
                    sectionHeader
                    Spacer(minLength: 4)
                    refreshButton
                }
                VStack(alignment: .leading, spacing: 0) {
                    metricRow(label: localized("period.month"), cost: s.month.cost, tokens: s.month.tokens, hero: true)
                    WidgetHairline().padding(.vertical, 6)
                    metricRow(label: localized("period.week"), cost: s.week.cost, tokens: s.week.tokens, hero: false)
                    WidgetHairline().padding(.vertical, 6)
                    metricRow(label: localized("period.today"), cost: s.today.cost, tokens: s.today.tokens, hero: false)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    @ViewBuilder
    private func agentPanel(_ s: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            ForEach(Array(s.agents.prefix(4).enumerated()), id: \.offset) { _, agent in
                agentRow(agent, total: s.agents.first?.cost ?? agent.cost)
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
    private var sectionHeader: some View {
        Text(verbatim: "ccusage · \(entry.monthPeriod)")
            .font(.caption2)
            .foregroundStyle(.secondary)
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
                Text(UsageFormat.money(cost))
                    .font(hero
                        ? .system(size: 20, weight: .bold, design: .rounded)
                        : .system(size: 15, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .fixedSize()
                    .widgetAccentable()
            }
            Text(UsageFormat.tokens(tokens) + " " + localized("unit.tok"))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
                .fixedSize()
        }
    }

    /// Screen-Time-style proportional share bar: name + tabular cost over a
    /// hairline track filled in the system accent, width ∝ share of the top agent.
    @ViewBuilder
    private func agentRow(_ agent: AgentUsage, total: Double) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                Text(agent.name)
                    .font(.caption)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
                Spacer(minLength: 8)
                Text(UsageFormat.money(agent.cost))
                    .font(.caption.weight(.medium))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(Color.primary.opacity(0.08))
                        .frame(height: WidgetMetrics.barHeight)
                    Capsule()
                        .fill(Color.accentColor)
                        .frame(width: max(WidgetMetrics.barHeight, geo.size.width * share(agent.cost, total)), height: WidgetMetrics.barHeight)
                }
            }
            .frame(height: WidgetMetrics.barHeight)
        }
    }

    private func share(_ value: Double, _ total: Double) -> Double {
        guard total > 0 else { return 0 }
        return min(1, value / total)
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
        StaticConfiguration(kind: "CCUsageSmall", provider: UsageTimelineProvider()) { entry in
            UsageWidgetView(entry: entry, family: .systemSmall)
        }
        .configurationDisplayName(Text("widget.name"))
        .description(Text("widget.description"))
        .supportedFamilies([.systemSmall])
    }
}

struct CCUsageMediumWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "CCUsageMedium", provider: UsageTimelineProvider()) { entry in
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
