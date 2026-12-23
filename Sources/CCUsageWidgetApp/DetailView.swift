import Charts
import SwiftUI
import CCUsageCore

/// The window a widget tap deep-links into (`ccusage-widget://detail`):
/// 30-day trend, per-agent share and a day-by-day table on top of the
/// status window's summary. Same Apple design vocabulary as the card:
/// semantic styles, rounded tabular hero numbers, hairlines, accent bars.
struct DetailView: View {
    @State private var summary: UsageSummary?
    @State private var failure: String?
    @State private var refreshing = false
    @State private var refreshLog = ""

    private var days: [DailyUsage] {
        summary?.daily30 ?? summary?.daily7 ?? []
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if let failure {
                    Text(failure)
                        .font(.callout)
                        .foregroundStyle(.orange)
                }
                if let summary {
                    tiles(summary)
                    trendSection
                    agentSection(summary)
                    dailySection
                }
                if !refreshLog.isEmpty {
                    Text(refreshLog)
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(3)
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onAppear(perform: reload)
        .onOpenURL { _ in reload() }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(localized("detail.title"))
                .font(.title2.bold())
            if let summary {
                Text(String(format: localized("app.generated"), summary.generatedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                refreshing = true
                refreshLog = ""
                UsageRefresher.runAndReloadWidget { output in
                    refreshLog = output
                    refreshing = false
                    reload()
                }
            } label: {
                Label(
                    refreshing ? localized("app.refreshing") : localized("app.refresh.now"),
                    systemImage: "arrow.clockwise"
                )
            }
            .disabled(refreshing)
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
                        UsageFormat.money(s.month.cost / Double(max(1, dayOfMonth)))))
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
            Text(UsageFormat.money(period.cost))
                .font(hero
                    ? .system(size: 26, weight: .bold, design: .rounded)
                    : .system(size: 19, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(UsageFormat.tokens(period.tokens) + " " + localized("unit.tok"))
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
            Text(localized("detail.trend"))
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
                        Text(UsageFormat.money(agent.cost))
                            .font(.callout.weight(.medium))
                            .monospacedDigit()
                        Text(percent(agent.cost, total))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule()
                                .fill(Color.primary.opacity(0.08))
                            Capsule()
                                .fill(Color.accentColor)
                                .frame(width: max(3, geo.size.width * share(agent.cost, total)))
                        }
                    }
                    .frame(height: 4)
                    Text(UsageFormat.tokens(agent.tokens) + " " + localized("unit.tok"))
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

    private func share(_ value: Double, _ total: Double) -> Double {
        guard total > 0 else { return 0 }
        return min(1, value / total)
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
                            Text(UsageFormat.money(day.cost))
                                .font(.callout.weight(.medium))
                                .monospacedDigit()
                            Text(UsageFormat.tokens(day.tokens) + " " + localized("unit.tok"))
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

    private func reload() {
        summary = UsageStore.load()
        failure = UsageStore.loadFailureReason()
    }
}
