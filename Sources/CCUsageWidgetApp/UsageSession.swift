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

    func reload() {
        let (loaded, reason) = UsageStore.loadWithReason()
        summary = loaded
        failure = reason
        refreshState = UsageStore.loadRefreshState()
        privacyMode = SettingsStore.load().privacyMode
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
