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
        guard let script = UsageRefreshRunner.scriptURL() else {
            throw CocoaError(.fileNoSuchFile)
        }
        _ = try await UsageRefreshRunner.run(script: script)
        WidgetReloader.reloadAll()
        return .result()
    }
}
