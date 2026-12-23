import Foundation

/// One aggregated period (today / this week / this month) as produced by
/// `scripts/refresh-usage.sh` from `ccusage daily|weekly|monthly --json`.
public struct UsagePeriod: Codable, Sendable {
    public let period: String
    public let cost: Double
    public let tokens: Int64
}

/// Per-agent breakdown for the current month, from `ccusage monthly --by-agent`.
public struct AgentUsage: Codable, Sendable {
    public let name: String
    public let cost: Double
    public let tokens: Int64
}

/// One day row for the 7-day sparkline, from `ccusage daily --last 7`.
public struct DailyUsage: Codable, Sendable {
    public let date: String
    public let cost: Double
    public let tokens: Int64
}

/// The whole snapshot the widget renders. Written atomically by the launchd
/// refresh job; read by both the widget extension and the status app.
public struct UsageSummary: Codable, Sendable {
    public let generatedAt: String
    public let today: UsagePeriod
    public let week: UsagePeriod
    public let month: UsagePeriod
    public let agents: [AgentUsage]
    public let daily7: [DailyUsage]
    /// Last 30 days for the detail window's trend chart and table. Optional so
    /// snapshots written before this field existed still decode.
    public let daily30: [DailyUsage]?
}

/// The `refresh-state.json` sidecar written by `scripts/refresh-usage.sh`:
/// when a refresh was attempted, when it last succeeded, and why the last
/// attempt failed. All fields optional — a partial/corrupt file decodes with
/// whatever it has (missing/undecodable file yields nil, not an error).
public struct RefreshState: Codable, Sendable {
    public let lastAttemptAt: String?
    public let lastSuccessAt: String?
    public let lastError: String?
}

/// Localized string lookup against Bundle.main — whichever bundle (the app
/// or the widget extension) is rendering. Keys live in
/// Localization/<lang>.lproj/Localizable.strings.
public func localized(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

public enum UsageStore {
    public static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("CCUsageWidget", isDirectory: true)
    }

    public static var fileURL: URL {
        directory.appendingPathComponent("usage.json", isDirectory: false)
    }

    public static var refreshStateURL: URL {
        directory.appendingPathComponent("refresh-state.json", isDirectory: false)
    }

    /// Refresh sidecar; missing file, unreadable file or bad JSON → nil
    /// (never throws — freshness display simply falls back to generatedAt).
    public static func loadRefreshState() -> RefreshState? {
        guard let data = try? Data(contentsOf: refreshStateURL) else { return nil }
        return try? JSONDecoder().decode(RefreshState.self, from: data)
    }

    /// Single read/decode pass returning both the snapshot and, when it is
    /// missing, the human-readable reason for the status app UI.
    public static func loadWithReason() -> (summary: UsageSummary?, reason: String?) {
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return (nil, "usage.json missing — launchd refresh job has not run yet.")
        }
        guard let data = try? Data(contentsOf: fileURL) else {
            return (nil, "usage.json unreadable: \(fileURL.path)")
        }
        do {
            return (try JSONDecoder().decode(UsageSummary.self, from: data), nil)
        } catch {
            return (nil, "usage.json decode error: \(error.localizedDescription)")
        }
    }

    public static func load() -> UsageSummary? {
        loadWithReason().summary
    }

    /// Human-readable reason the load failed, for the status app UI.
    public static func loadFailureReason() -> String? {
        loadWithReason().reason
    }
}

public enum UsageFormat {
    public static func money(_ value: Double) -> String {
        value.formatted(.currency(code: "USD").precision(.fractionLength(2)))
    }

    /// Privacy-mode money placeholder: a FIXED mask (localized
    /// "privacy.masked", "••••" in both bundled languages) identical for
    /// every amount, so the mask itself leaks no digit count, magnitude or
    /// currency. Token counts are not masked (not sensitive).
    public static func maskedMoney(_ value: Double) -> String {
        _ = value // intentionally unused: the mask is length-invariant
        return localized("privacy.masked")
    }

    /// 1234567890 -> "1.23B", 456789 -> "457K", 1234 -> "1.2K"
    public static func tokens(_ value: Int64) -> String {
        let v = Double(value)
        let magnitude = Swift.abs(v)
        if magnitude >= 1_000_000_000 { return String(format: "%.2fB", v / 1_000_000_000) }
        if magnitude >= 1_000_000 { return String(format: "%.1fM", v / 1_000_000) }
        if magnitude >= 1_000 { return String(format: "%.1fK", v / 1_000) }
        return String(value)
    }

    /// Tokens with the localized unit suffix, e.g. "1.23B tok".
    public static func tokensWithUnit(_ value: Int64) -> String {
        tokens(value) + " " + localized("unit.tok")
    }

    /// Share of `total` clamped to [0, 1]; 0 when total is non-positive.
    public static func share(_ value: Double, _ total: Double) -> Double {
        guard total > 0 else { return 0 }
        return min(1, value / total)
    }

    /// "2026-12-23" -> "Dec 23"
    public static func shortDate(_ iso: String) -> String {
        let parts = iso.split(separator: "-")
        guard parts.count == 3, let month = Int(parts[1]), month >= 1, month <= 12 else { return iso }
        var components = DateComponents()
        components.year = 2000
        components.month = month
        components.day = Int(parts[2]) ?? 1
        let date = shortDateCalendar.date(from: components) ?? Date()
        return formatter.string(from: date)
    }

    private static let shortDateCalendar = Calendar(identifier: .gregorian)

    private static let formatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = .current
        f.dateFormat = "MMM d"
        return f
    }()

    private static let isoDateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()

    /// "2026-12-23" -> Date (UTC midnight), for Charts axes and sorting.
    public static func date(_ iso: String) -> Date? {
        isoDateFormatter.date(from: iso)
    }

    // MARK: - Data freshness grading

    /// Freshness bands derived from usage.json's `generatedAt` plus the
    /// refresh sidecar's last error. Thresholds are constants so tests (and
    /// every UI surface) share one definition; all functions take an
    /// injected `now` so callers and tests never depend on the clock.
    public enum Freshness: Equatable, Sendable {
        /// Snapshot young enough that no notice is shown.
        case fresh
        /// Aged past `staleAfter`: show "data from N ago".
        case stale
        /// Older than `expiredAfter`, or the last refresh reported an error.
        case expired
    }

    /// Age (seconds) up to which a snapshot is still "fresh".
    public static let freshnessStaleAfter: TimeInterval = 15 * 60
    /// Age (seconds) beyond which a snapshot is "expired" (or the last
    /// refresh recorded an error).
    public static let freshnessExpiredAfter: TimeInterval = 60 * 60

    /// Grade a snapshot's freshness. A non-empty `lastError` from the
    /// refresh sidecar forces `.expired` regardless of age; an unparseable
    /// or missing `generatedAt` also yields `.expired` (freshness unknown).
    public static func freshness(generatedAt: String?,
                                 lastError: String?,
                                 now: Date) -> Freshness {
        if let err = lastError, !err.isEmpty { return .expired }
        guard let iso = generatedAt, let generated = parseISO8601(iso) else { return .expired }
        let age = now.timeIntervalSince(generated)
        if age <= freshnessStaleAfter { return .fresh }
        if age <= freshnessExpiredAfter { return .stale }
        return .expired
    }

    /// Localized relative age of `generatedAt` (e.g. "37 minutes ago" /
    /// "37 分钟前"), for the stale/expired notices. Empty string when the
    /// timestamp is missing or unparseable.
    public static func relativeAge(of generatedAt: String?, now: Date) -> String {
        guard let iso = generatedAt, let generated = parseISO8601(iso) else { return "" }
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .short
        return formatter.localizedString(for: generated, relativeTo: now)
    }

    /// Parse the ISO-8601 timestamps written by the scripts
    /// (`new Date().toISOString()` → "…Z" with optional milliseconds;
    /// `date -u +%FT%TZ` → no fractional part). Returns nil on garbage.
    static func parseISO8601(_ value: String) -> Date? {
        for withFractional in [true, false] {
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = withFractional
                ? [.withInternetDateTime, .withFractionalSeconds]
                : [.withInternetDateTime]
            if let date = formatter.date(from: value) { return date }
        }
        return nil
    }
}
