import Foundation
import WidgetKit

/// Timeline kinds of the two widget cards. Single source of truth shared by
/// the widget configurations and every reload call site.
public enum WidgetKind {
    public static let small = "CCUsageSmall"
    public static let medium = "CCUsageMedium"
    public static let all: [String] = [small, medium]
}

/// Asks WidgetKit to re-run both timeline providers so the desktop cards
/// re-read usage.json immediately. Must run inside the bundled app process
/// (a bare CLI gets ChronoCoreError 27).
public enum WidgetReloader {
    public static func reloadAll() {
        for kind in WidgetKind.all {
            WidgetCenter.shared.reloadTimelines(ofKind: kind)
        }
    }
}

/// Spawns `refresh-usage.sh` once for every caller (widget intent, status
/// window, detail window) with a watchdog and combined-output capture.
public enum UsageRefreshRunner {
    public struct Output: Sendable {
        public let status: Int32
        public let text: String
    }

    /// Locate refresh-usage.sh: the copy bundled in whichever process runs,
    /// then the installed app's copy as a stable fallback.
    public static func scriptURL() -> URL? {
        var candidates: [String] = []
        if let resourcePath = Bundle.main.resourcePath {
            candidates.append(resourcePath + "/refresh-usage.sh")
        }
        candidates.append("/Applications/CCUsageWidget.app/Contents/Resources/refresh-usage.sh")
        for path in candidates where FileManager.default.isExecutableFile(atPath: path) {
            return URL(fileURLWithPath: path)
        }
        return nil
    }

    /// Run the script synchronously on a background queue with a watchdog and
    /// return its combined output plus exit status.
    ///
    /// Default 300 s: refresh-usage.sh waits up to 240 s for its `mkdir`
    /// mutual-exclusion lock before failing, so the watchdog MUST exceed that
    /// lock timeout (240 s) or a legitimate in-lock wait gets killed early.
    /// 300 s leaves headroom for the lock wait plus a normal ccusage/merge run.
    public static func run(script: URL, watchdog: TimeInterval = 300) async throws -> Output {
        try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = [script.path]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    let deadline = Date().addingTimeInterval(watchdog)
                    while process.isRunning && Date() < deadline {
                        usleep(200_000)
                    }
                    if process.isRunning { process.terminate() }
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .newlines) ?? ""
                    continuation.resume(returning: Output(status: process.terminationStatus, text: output))
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}
