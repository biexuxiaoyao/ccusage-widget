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

    func reload() {
        let (loaded, reason) = UsageStore.loadWithReason()
        summary = loaded
        failure = reason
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
