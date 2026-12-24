import Charts
import SwiftUI
import CCUsageCore

/// The window a widget tap deep-links into (`ccusage-widget://detail`):
/// 30-day trend, per-agent share and a day-by-day table on top of the
/// status window's summary. Same Apple design vocabulary as the card:
/// semantic styles, rounded tabular hero numbers, hairlines, accent bars.
struct DetailView: View {
    @StateObject private var session = UsageSession()

    /// Detail-window view preference (chart + table range), persisted in
    /// UserDefaults only — deliberately NOT in settings.json, which stays a
    /// data-layer contract shared with the sandboxed extension.
    @AppStorage("detail.range.days") private var rangeDays: Int = 30

    private var allDays: [DailyUsage] {
        session.summary?.daily30 ?? session.summary?.daily7 ?? []
    }

    /// Only the day counts the selector offers; a corrupted stored value
    /// falls back to the default 30.
    private var effectiveRangeDays: Int {
        [7, 30, 90].contains(rangeDays) ? rangeDays : 30
    }

    /// Days inside the selected range window: [today-(N-1), today] on the
    /// local calendar (ISO date strings compare correctly lexicographically).
    private var days: [DailyUsage] {
        let n = effectiveRangeDays
        guard n > 0, let cutoff = Calendar.current.date(byAdding: .day, value: -(n - 1), to: Date()) else {
            return allDays
        }
        let comps = Calendar.current.dateComponents([.year, .month, .day], from: cutoff)
        guard let y = comps.year, let m = comps.month, let d = comps.day else { return allDays }
        let cutoffISO = String(format: "%04d-%02d-%02d", y, m, d)
        return allDays.filter { $0.date >= cutoffISO }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let summary = session.summary {
                    FreshnessNotice(summary: summary, refreshState: session.refreshState)
                }
                if let failure = session.failure {
                    Text(failure)
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                if let summary = session.summary {
                    tiles(summary)
                    trendSection
                    agentSection(summary)
                    dailySection
                }
                if !session.refreshLog.isEmpty {
                    Text(session.refreshLog)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear { session.reload() }
        .onOpenURL { _ in session.reload() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(localized("detail.title"))
                .font(.title2.bold())
            if let summary = session.summary {
                Text(String(format: localized("app.generated"), summary.generatedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Picker(localized("detail.range"), selection: $rangeDays) {
                ForEach([7, 30, 90], id: \.self) { value in
                    Text(String(format: localized("detail.range.days"), value))
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .fixedSize()
            Button {
                session.refresh()
            } label: {
                Label(
                    session.refreshing ? localized("app.refreshing") : localized("app.refresh.now"),
                    systemImage: "arrow.clockwise"
                )
            }
            .disabled(session.refreshing)
        }
    }

    // MARK: - Period tiles

    private func tiles(_ s: UsageSummary) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                tile(localized("period.month"), s.month, hero: true)
                tile(localized("period.week"), s.week, hero: false)
                tile(localized("period.today"), s.today, hero: false)
            }
            Text(String(format: localized("detail.avg.day"),
                        session.money(s.month.cost / Double(max(1, dayOfMonth)))))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
        }
    }

    private func tile(_ title: String, _ period: UsagePeriod, hero: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(session.money(period.cost))
                .font(hero
                    ? .system(size: 26, weight: .bold, design: .rounded)
                    : .system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(UsageFormat.tokensWithUnit(period.tokens))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .monospacedDigit()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(
            Color.primary.opacity(0.045),
            in: RoundedRectangle(cornerRadius: 10, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.07), lineWidth: 0.5)
        )
    }

    private var dayOfMonth: Int {
        Calendar.current.component(.day, from: Date())
    }

    // MARK: - Trend chart

    private var trendSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(String(format: localized("detail.trend"), effectiveRangeDays))
                .font(.headline)
            if chartPoints.isEmpty {
                Text(localized("detail.no.daily"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Chart(chartPoints) { point in
                    BarMark(
                        x: .value("day", point.date, unit: .day),
                        y: .value("cost", point.cost)
                    )
                    .foregroundStyle(Color.accentColor.opacity(0.85))
                }
                .chartYAxis { AxisMarks(position: .leading) }
                .frame(height: 140)
            }
        }
    }

    private struct ChartPoint: Identifiable {
        let id: String
        let date: Date
        let cost: Double
    }

    private var chartPoints: [ChartPoint] {
        days.compactMap { day in
            UsageFormat.date(day.date).map {
                ChartPoint(id: day.date, date: $0, cost: day.cost)
            }
        }
    }

    // MARK: - Per-agent breakdown

    private func agentSection(_ s: UsageSummary) -> some View {
        let total = s.agents.reduce(0.0) { $0 + $1.cost }
        return VStack(alignment: .leading, spacing: 10) {
            Text(localized("detail.agent"))
                .font(.headline)
            ForEach(Array(s.agents.enumerated()), id: \.offset) { _, agent in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(agent.name)
                            .font(.callout)
                            .lineLimit(1)
                        Spacer(minLength: 8)
                        Text(session.money(agent.cost))
                            .font(.callout.weight(.medium))
                            .monospacedDigit()
                        Text(percent(agent.cost, total))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    ShareBar(value: agent.cost, top: total, height: 4)
                    Text(UsageFormat.tokensWithUnit(agent.tokens))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .monospacedDigit()
                }
            }
            if s.agents.isEmpty {
                Text(localized("detail.no.daily"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func percent(_ value: Double, _ total: Double) -> String {
        guard total > 0 else { return "—" }
        return (value / total).formatted(.percent.precision(.fractionLength(1)))
    }

    // MARK: - Daily table

    private var dailySection: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(localized("detail.daily"))
                .font(.headline)
                .padding(.bottom, 6)
            if days.isEmpty {
                Text(localized("detail.no.daily"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(days.reversed().enumerated()), id: \.offset) { _, day in
                    VStack(spacing: 0) {
                        HStack(spacing: 8) {
                            Text(UsageFormat.shortDate(day.date))
                                .font(.callout)
                            Spacer()
                            Text(session.money(day.cost))
                            .font(.callout.weight(.medium))
                            .monospacedDigit()
                            Text(UsageFormat.tokensWithUnit(day.tokens))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        .padding(.vertical, 5)
                        Divider()
                    }
                }
            }
        }
    }

}
