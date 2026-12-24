import Foundation
import os

/// User-facing widget settings, persisted as `settings.json` next to
/// usage.json. Deliberately NOT UserDefaults: the host app is non-sandboxed
/// while the widget extension runs in its own container, so their
/// UserDefaults suites are separate stores — a toggle flipped in the status
/// window would never reach the card. A shared JSON file in the
/// Application Support directory (dual-written, see below) is visible to
/// both processes exactly like usage.json.
///
/// All fields decode with a default so an older/partial file keeps working
/// (same "ignore unknown / default missing" pattern as UsageSummary.daily30).
public struct AppSettings: Codable, Sendable {
    /// When true, every money figure renders as the fixed "••••" mask
    /// (localized "privacy.masked"); token counts stay visible.
    public let privacyMode: Bool

    /// Launchd refresh cadence in minutes (maps to the refresh job plist's
    /// `StartInterval` in seconds). Legal domain 60...1440; anything else —
    /// missing key, non-number or out-of-range value — normalizes to
    /// `defaultRefreshIntervalMinutes`.
    public let refreshIntervalMinutes: Int

    public init(privacyMode: Bool,
                refreshIntervalMinutes: Int = AppSettings.defaultRefreshIntervalMinutes) {
        self.privacyMode = privacyMode
        self.refreshIntervalMinutes = AppSettings.normalizedInterval(refreshIntervalMinutes)
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        privacyMode = (try? c.decode(Bool.self, forKey: .privacyMode)) ?? false
        refreshIntervalMinutes = AppSettings.normalizedInterval(
            (try? c.decode(Int.self, forKey: .refreshIntervalMinutes)) ?? 0)
    }

    /// Out-of-range or missing values fall back to the default, never to a
    /// clamped edge: a corrupt field must not silently produce 60 or 1440.
    public static func normalizedInterval(_ value: Int) -> Int {
        (AppSettings.minRefreshIntervalMinutes...AppSettings.maxRefreshIntervalMinutes)
            .contains(value) ? value : defaultRefreshIntervalMinutes
    }

    public static let defaultRefreshIntervalMinutes = 600
    public static let minRefreshIntervalMinutes = 60
    public static let maxRefreshIntervalMinutes = 1440

    private enum CodingKeys: String, CodingKey {
        case privacyMode
        case refreshIntervalMinutes
    }
}

public enum SettingsStore {
    private static let wlog = OSLog(subsystem: "com.xuyao.ccusage-widget",
                                    category: "settings")

    /// settings.json in whichever directory this process resolves
    /// (real dir for the host app / launchd, container mirror for the
    /// widget extension) — same resolution rule as UsageStore.
    public static var fileURL: URL {
        UsageStore.directory.appendingPathComponent("settings.json", isDirectory: false)
    }

    /// The widget extension's sandbox container copy of the directory.
    /// Mirrors the REAL_DIR/CONT_DIR pair hardcoded in refresh-usage.sh;
    /// nil-identical to UsageStore.directory when we run inside the
    /// extension itself (then there is nothing to mirror).
    public static var mirrorDirectory: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let mirror = home
            .appendingPathComponent(
                "Library/Containers/com.xuyao.ccusage-widget.widget/Data/"
                    + "Library/Application Support/CCUsageWidget",
                isDirectory: true)
        return mirror.path == UsageStore.directory.path ? nil : mirror
    }

    /// Missing file, unreadable file or bad JSON → default settings
    /// (privacyMode = false). Never throws.
    public static func load() -> AppSettings {
        load(in: UsageStore.directory)
    }

    /// Testable overload: read settings.json from an explicit directory.
    public static func load(in directory: URL) -> AppSettings {
        let url = directory.appendingPathComponent("settings.json", isDirectory: false)
        guard let data = try? Data(contentsOf: url) else {
            return AppSettings(privacyMode: false)
        }
        return (try? JSONDecoder().decode(AppSettings.self, from: data))
            ?? AppSettings(privacyMode: false)
    }

    /// Write settings.json with `privacyMode` to this process's directory
    /// (the source of truth for the host app) and best-effort mirror it to
    /// the container copy so the sandboxed extension sees the change too.
    ///
    /// The primary write is authoritative: a mirror failure (e.g. the
    /// container is absent because no widget instance was ever placed) is
    /// logged to os_log/stderr and does NOT fail the toggle. Returns true
    /// when the primary write succeeded.
    @discardableResult
    public static func save(privacyMode: Bool, refreshIntervalMinutes: Int) -> Bool {
        let settings = AppSettings(privacyMode: privacyMode,
                                   refreshIntervalMinutes: refreshIntervalMinutes)
        let data = (try? JSONEncoder().encode(settings)) ?? Data()
        var primaryOK = false
        do {
            try FileManager.default.createDirectory(at: UsageStore.directory,
                                                    withIntermediateDirectories: true)
            try data.write(to: fileURL, options: .atomic)
            primaryOK = true
        } catch {
            report("primary write failed", error)
        }
        if let mirror = mirrorDirectory {
            do {
                try FileManager.default.createDirectory(at: mirror,
                                                        withIntermediateDirectories: true)
                try data.write(to: mirror.appendingPathComponent("settings.json",
                                                                 isDirectory: false),
                               options: .atomic)
            } catch {
                report("mirror write failed", error)
            }
        }
        return primaryOK
    }

    /// Convenience: flip privacy mode while preserving the current refresh
    /// interval (load-then-save; races with an interval change are benign —
    /// both paths dual-write the whole file).
    @discardableResult
    public static func save(privacyMode: Bool) -> Bool {
        save(privacyMode: privacyMode,
             refreshIntervalMinutes: load().refreshIntervalMinutes)
    }

    private static func report(_ what: String, _ error: Error) {
        let message = "settings.json \(what): \(error.localizedDescription)"
        os_log("%{public}@", log: wlog, type: .error, message)
        fputs("CCUsageWidget: \(message)\n", stderr)
    }
}
