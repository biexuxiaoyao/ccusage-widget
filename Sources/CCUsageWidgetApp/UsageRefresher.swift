import CCUsageCore

/// Runs the bundled `refresh-usage.sh` and reports its combined output.
/// Shared by the status window and the detail window; the completion always
/// arrives on the main thread.
enum UsageRefresher {
    static func run(completion: @escaping (String) -> Void) {
        Task {
            guard let script = UsageRefreshRunner.scriptURL() else {
                await MainActor.run { completion(localized("app.no.script")) }
                return
            }
            do {
                let output = try await UsageRefreshRunner.run(script: script)
                let text = (output.text.isEmpty ? "ok (exit \(output.status))" : output.text)
                    + " (exit \(output.status))"
                await MainActor.run { completion(text) }
            } catch {
                await MainActor.run { completion("spawn failed: \(error.localizedDescription)") }
            }
        }
    }

    /// Refresh, then ask WidgetKit to re-run both timeline providers so the
    /// desktop cards re-read usage.json immediately. Must run inside the
    /// bundled app process (a bare CLI gets ChronoCoreError 27).
    static func runAndReloadWidget(completion: @escaping (String) -> Void) {
        run { output in
            completion(output)
            WidgetReloader.reloadAll()
        }
    }
}
