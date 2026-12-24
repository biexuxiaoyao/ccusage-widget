import Combine
import Foundation
import CCUsageCore

/// Shared snapshot + refresh state for the status and detail windows.
/// Both windows render the same usage.json and expose the same refresh
/// action; keeping the state here removes the duplicated @State quadruple
/// (summary / failure / refreshing / refreshLog) and refresh plumbing.
@MainActor
final class UsageSession: ObservableObject {
    @Published var summary: UsageSummary?
    @Published var failure: String?
    @Published var refreshing = false
    @Published var refreshLog = ""
    /// refresh-state.json sidecar (nil when missing/undecodable); drives the
    /// freshness notice. Loaded together with the snapshot in reload().
    @Published var refreshState: RefreshState?
    /// Privacy mode (settings.json): when true, every money figure renders
    /// as the fixed "••••" mask. Loaded in reload() so both windows share
    /// the same source of truth.
    @Published var privacyMode = false
    /// Launchd refresh cadence in minutes (settings.json field
    /// `refreshIntervalMinutes`; mirrors the job plist's StartInterval).
    @Published var refreshIntervalMinutes = AppSettings.defaultRefreshIntervalMinutes
    /// Result of the last refresh-interval change: success confirmation or
    /// the launchd/plist failure verbatim. `intervalMessageIsError` picks
    /// the rendering colour (orange = failure, secondary = confirmation).
    @Published var intervalMessage: String?
    @Published var intervalMessageIsError = false

    func reload() {
        let (loaded, reason) = UsageStore.loadWithReason()
        summary = loaded
        failure = reason
        refreshState = UsageStore.loadRefreshState()
        let settings = SettingsStore.load()
        privacyMode = settings.privacyMode
        refreshIntervalMinutes = settings.refreshIntervalMinutes
    }

    /// Money rendering honouring privacy mode: masked "••••" when on,
    /// real currency otherwise. All app surfaces go through this.
    func money(_ value: Double) -> String {
        privacyMode ? UsageFormat.maskedMoney(value) : UsageFormat.money(value)
    }

    /// Flip privacy mode: persist to settings.json (dual-write, host app
    /// side), refresh this window's display, then ask WidgetKit to reload
    /// both timelines so the desktop cards pick up the change immediately
    /// instead of waiting for their next scheduled reload.
    func setPrivacyMode(_ enabled: Bool) {
        SettingsStore.save(privacyMode: enabled)
        privacyMode = enabled
        WidgetReloader.reloadAll()
    }

    /// Change the refresh cadence end to end:
    /// 1. normalize to the legal domain (out-of-range → default 600),
    /// 2. persist settings.json (dual-write, same path as privacy mode),
    /// 3. rewrite ONLY `StartInterval` in the launchd job plist
    ///    (idempotent, atomic, other keys preserved),
    /// 4. `launchctl bootout && bootstrap && kickstart` so the new cadence
    ///    takes effect without re-running install.sh.
    /// bootout failure is tolerated (job may not be loaded); bootstrap
    /// failure is reported in the UI via intervalMessage.
    func setRefreshInterval(minutes: Int) {
        let normalized = AppSettings.normalizedInterval(minutes)
        intervalMessage = nil
        intervalMessageIsError = false
        guard SettingsStore.save(privacyMode: privacyMode,
                                 refreshIntervalMinutes: normalized) else {
            refreshIntervalMinutes = SettingsStore.load().refreshIntervalMinutes
            intervalMessage = localized("settings.save.failed")
            intervalMessageIsError = true
            return
        }
        refreshIntervalMinutes = normalized
        Task { [weak self] in
            let outcome = await Self.applyIntervalToLaunchd(normalized)
            guard let self else { return }
            switch outcome {
            case .success:
                self.intervalMessage = String(
                    format: localized("settings.interval.applied"),
                    "\(normalized)")
                self.intervalMessageIsError = false
            case .failure(let message):
                self.intervalMessage = String(
                    format: localized("settings.interval.failed"), message)
                self.intervalMessageIsError = true
            }
        }
    }

    private enum IntervalOutcome {
        case success
        case failure(String)
    }

    /// plist rewrite + launchctl reload, off the main actor.
    private static func applyIntervalToLaunchd(_ minutes: Int) async -> IntervalOutcome {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let plistURL = RefreshJobPlist.defaultURL
                do {
                    try RefreshJobPlist.write(startInterval: minutes * 60, to: plistURL)
                } catch {
                    continuation.resume(returning: .failure(error.localizedDescription))
                    return
                }
                // bootout: job may legitimately be absent — tolerate failure.
                _ = LaunchCtl.run(["bootout",
                                   "\(LaunchCtl.guiDomain)/\(RefreshJobPlist.label)"])
                let bootstrap = LaunchCtl.run(["bootstrap", LaunchCtl.guiDomain, plistURL.path])
                guard bootstrap.status == 0 else {
                    let detail = bootstrap.output.isEmpty
                        ? "exit \(bootstrap.status)"
                        : bootstrap.output
                    continuation.resume(returning: .failure("launchctl bootstrap: \(detail)"))
                    return
                }
                // kickstart: best effort (RunAtLoad already fires it).
                _ = LaunchCtl.run(["kickstart", "-k",
                                   "\(LaunchCtl.guiDomain)/\(RefreshJobPlist.label)"])
                continuation.resume(returning: .success)
            }
        }
    }

    /// Freshness grade of the current snapshot (shared by the status and
    /// detail windows). `now` is injectable for tests/previews.
    func freshness(now: Date = Date()) -> UsageFormat.Freshness {
        UsageFormat.freshness(generatedAt: summary?.generatedAt,
                              lastError: refreshState?.lastError,
                              now: now)
    }

    /// Run the refresh script, report its combined output, then ask WidgetKit
    /// to re-run both timeline providers. Must run inside the app process.
    func refresh() {
        refreshing = true
        refreshLog = ""
        Task { [weak self] in
            guard let script = UsageRefreshRunner.scriptURL() else {
                self?.refreshLog = localized("app.no.script")
                self?.refreshing = false
                return
            }
            do {
                let output = try await UsageRefreshRunner.run(script: script)
                self?.refreshLog = (output.text.isEmpty ? "ok (exit \(output.status))" : output.text)
                    + " (exit \(output.status))"
                WidgetReloader.reloadAll()
            } catch {
                self?.refreshLog = "spawn failed: \(error.localizedDescription)"
            }
            self?.refreshing = false
            self?.reload()
        }
    }
}
