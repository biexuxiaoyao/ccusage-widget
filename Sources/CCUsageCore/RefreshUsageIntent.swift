import AppIntents
import Foundation
import WidgetKit

/// Manual refresh exposed inside the widget card as `Button(intent:)`.
///
/// Feasibility (verified against Apple docs "Adding interactivity to widgets
/// and Live Activities"): interactive widgets need macOS 14+; the button runs
/// an App Intent instead of opening the app. CCUsageCore is linked into both
/// the app and the widget extension, so the intent type is visible to the
/// extension at compile time; for widget taps the system executes `perform()`
/// in the app process (app launched in the background, window not shown
/// because `openAppWhenRun` is false). That process is NOT sandboxed, so the
/// refresh script can write its real-directory output there.
///
/// After the script finishes we ask WidgetKit to reload both timelines so the
/// card re-reads usage.json immediately instead of waiting for the next
/// launchd/system reload.
public struct RefreshUsageIntent: AppIntent {
    public static var title: LocalizedStringResource { "intent.refresh.title" }
    public static var description: IntentDescription? {
        IntentDescription("intent.refresh.subtitle")
    }
    public static var openAppWhenRun: Bool { false }

    public init() {}

    public func perform() async throws -> some IntentResult {
        _ = try await Self.runRefreshScript()
        WidgetCenter.shared.reloadTimelines(ofKind: "CCUsageSmall")
        WidgetCenter.shared.reloadTimelines(ofKind: "CCUsageMedium")
        return .result()
    }

    // MARK: - Script plumbing

    /// Locate refresh-usage.sh: the copy bundled in whichever process runs the
    /// intent first, then the installed app's copy as a stable fallback.
    static func scriptURL() -> URL? {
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

    /// Run the refresh script synchronously with a 120 s watchdog and return
    /// its combined output plus exit status.
    static func runRefreshScript() async throws -> String {
        guard let script = scriptURL() else {
            throw CocoaError(.fileNoSuchFile)
        }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: "/bin/zsh")
                process.arguments = [script.path]
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do {
                    try process.run()
                    let deadline = Date().addingTimeInterval(120)
                    while process.isRunning && Date() < deadline {
                        usleep(200_000)
                    }
                    if process.isRunning { process.terminate() }
                    process.waitUntilExit()
                    let data = pipe.fileHandleForReading.readDataToEndOfFile()
                    let output = String(data: data, encoding: .utf8)?
                        .trimmingCharacters(in: .newlines) ?? ""
                    continuation.resume(returning: "exit \(process.terminationStatus)\n\(output)")
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }
}