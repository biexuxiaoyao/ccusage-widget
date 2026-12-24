import Foundation

/// Minimal `/bin/launchctl` runner for the refresh job lifecycle
/// (bootout / bootstrap / kickstart). The host app is NOT sandboxed, so it
/// may drive launchctl directly — verified on this machine (maintainer notes
/// §一.7: widget-tap intent perform runs in the non-sandboxed app process).
/// Every call captures combined output and the exit status so failures can
/// be surfaced verbatim in the status window.
enum LaunchCtl {
    struct Result: Sendable {
        let status: Int32
        let output: String
    }

    /// Run one launchctl command synchronously (these return in milliseconds;
    /// callers already run on a background queue).
    static func run(_ arguments: [String]) -> Result {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/launchctl")
        process.arguments = arguments
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            return Result(status: -1, output: error.localizedDescription)
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Result(status: process.terminationStatus, output: text)
    }

    static var guiDomain: String { "gui/\(getuid())" }
}
