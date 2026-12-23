import Foundation
import WidgetKit
import CCUsageCore

/// Runs the bundled `refresh-usage.sh` and reports its combined output.
/// Shared by the status window and the detail window; the completion always
/// arrives on the main thread.
enum UsageRefresher {
    static func run(completion: @escaping (String) -> Void) {
        DispatchQueue.global().async {
            guard let script = Bundle.main.path(forResource: "refresh-usage", ofType: "sh") else {
                DispatchQueue.main.async { completion(localized("app.no.script")) }
                return
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/zsh")
            process.arguments = [script]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = pipe
            do {
                try process.run()
                process.waitUntilExit()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                let output = String(data: data, encoding: .utf8) ?? ""
                let trimmed = output.trimmingCharacters(in: .newlines)
                let text = (trimmed.isEmpty ? "ok (exit \(process.terminationStatus))" : trimmed)
                    + " (exit \(process.terminationStatus))"
                DispatchQueue.main.async { completion(text) }
            } catch {
                DispatchQueue.main.async { completion("spawn failed: \(error.localizedDescription)") }
            }
        }
    }

    /// Refresh, then ask WidgetKit to re-run both timeline providers so the
    /// desktop cards re-read usage.json immediately. Must run inside the
    /// bundled app process (a bare CLI gets ChronoCoreError 27).
    static func runAndReloadWidget(completion: @escaping (String) -> Void) {
        run { output in
            completion(output)
            WidgetCenter.shared.reloadTimelines(ofKind: "CCUsageSmall")
            WidgetCenter.shared.reloadTimelines(ofKind: "CCUsageMedium")
        }
    }
}
