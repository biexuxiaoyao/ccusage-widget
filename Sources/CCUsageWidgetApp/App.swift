import AppIntents
import AppKit
import SwiftUI
import WidgetKit
import CCUsageCore

@main
struct CCUsageWidgetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // Single-instance status window (a `Window` scene, not a WindowGroup:
        // repeated widget taps must refocus, not pile up windows).
        Window(localized("app.title"), id: "status") {
            RootView()
        }
        .defaultSize(width: 460, height: 460)

        // Detail window the widget deep-links into (ccusage-widget://detail).
        Window(localized("detail.title"), id: "detail") {
            DetailView()
        }
        .defaultSize(width: 620, height: 700)
    }
}

/// Dock tile fix: on this machine the Dock kept showing the generic placeholder
/// for the running app despite a valid CFBundleIconFile (IconServices cache).
/// Loading the bundled .icns into NSApp.applicationIconImage at launch makes
/// the Dock tile, window proxy icons and the widget gallery resolve the
/// artwork regardless of that cache.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let url = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
              let image = NSImage(contentsOf: url) else { return }
        NSApp.applicationIconImage = image
    }
}

/// Root of the status window. Forwards widget-tap deep links
/// (`ccusage-widget://…`, registered as the app's URL scheme) to the detail
/// window; `.onOpenURL` fires both on cold launch via the URL and when the
/// running app is re-activated by a widget tap.
struct RootView: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        StatusView()
            .onOpenURL { url in
                guard url.scheme == "ccusage-widget" else { return }
                openWindow(id: "detail")
            }
    }
}

/// Exposes the in-widget refresh intent to Shortcuts/Siri so it can be
/// triggered (and tested from the CLI) without tapping the widget:
/// `shortcuts run "刷新 ccusage 用量"`.
struct CCUsageShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(
            intent: RefreshUsageIntent(),
            phrases: [
                "Refresh \(.applicationName) usage",
                "刷新 \(.applicationName) 用量",
            ],
            systemImageName: "arrow.clockwise"
        )
    }
}

struct StatusView: View {
    @Environment(\.openWindow) private var openWindow
    @StateObject private var session = UsageSession()
    @State private var intervalText = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localized("app.title"))
                .font(.title2.bold())
            if let failure = session.failure {
                Text(failure)
                    .foregroundStyle(.orange)
            }
            if let summary = session.summary {
                Text(String(format: localized("app.generated"), summary.generatedAt))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                FreshnessNotice(summary: summary, refreshState: session.refreshState)
                let rows: [(String, UsagePeriod)] = [
                    (localized("period.month"), summary.month),
                    (localized("period.week"), summary.week),
                    (localized("period.today"), summary.today),
                ]
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 6) {
                    ForEach(rows, id: \.0) { key, period in
                        GridRow {
                            Text(localized(key)).foregroundStyle(.secondary)
                            Text(session.money(period.cost)).bold()
                            Text(UsageFormat.tokensWithUnit(period.tokens))
                        }
                    }
                }
                if !summary.agents.isEmpty {
                    Divider()
                    Text(localized("by.agent.month"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ForEach(Array(summary.agents.enumerated()), id: \.offset) { _, agent in
                        HStack {
                            Text(agent.name)
                            Spacer()
                            Text(session.money(agent.cost))
                            Text(UsageFormat.tokensWithUnit(agent.tokens))
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                    }
                }
            }
            Divider()
            Toggle(localized("settings.privacy"), isOn: Binding(
                get: { session.privacyMode },
                set: { session.setPrivacyMode($0) }
            ))
            .toggleStyle(.checkbox)
            .font(.callout)
            intervalRow
            if let message = session.intervalMessage {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(session.intervalMessageIsError ? .orange : .secondary)
            }
            if !session.refreshLog.isEmpty {
                Text(session.refreshLog)
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(4)
            }
            HStack {
                Button(session.refreshing ? localized("app.refreshing") : localized("app.refresh.now")) {
                    session.refresh()
                }
                .disabled(session.refreshing)
                Button(localized("app.open.detail")) {
                    openWindow(id: "detail")
                }
                Spacer()
                Text(localized("app.add.hint"))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: 200, alignment: .trailing)
            }
        }
        .padding(20)
        .onAppear { session.reload() }
        .onOpenURL { _ in session.reload() }
    }

    /// Refresh-cadence input: an integer number of minutes. On submit the
    /// value is normalized (out-of-range → default), persisted to
    /// settings.json, written into the launchd job plist's StartInterval and
    /// reloaded via launchctl (see UsageSession.setRefreshInterval). The
    /// text field tracks the persisted value so external changes sync back.
    private var intervalRow: some View {
        HStack(spacing: 8) {
            Text(localized("settings.refresh-interval"))
                .font(.callout)
            TextField("", text: $intervalText)
                .textFieldStyle(.roundedBorder)
                .frame(width: 70)
                .onSubmit {
                    session.setRefreshInterval(
                        minutes: Int(intervalText.trimmingCharacters(in: .whitespaces)) ?? 0)
                }
            Text(localized("settings.refresh-interval-hint"))
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .onAppear { intervalText = String(session.refreshIntervalMinutes) }
        .onChange(of: session.refreshIntervalMinutes) { newValue in
            intervalText = String(newValue)
        }
    }
}

/// Freshness banner shared by the status and detail windows: fresh →
/// nothing, stale → "data from N ago", expired (age or last refresh error)
/// → orange warning. `now` is injectable for tests/previews.
struct FreshnessNotice: View {
    let summary: UsageSummary
    let refreshState: RefreshState?
    var now: Date = Date()

    var body: some View {
        let grade = UsageFormat.freshness(generatedAt: summary.generatedAt,
                                          lastError: refreshState?.lastError,
                                          now: now)
        switch grade {
        case .fresh:
            EmptyView()
        case .stale:
            Text(String(format: localized("freshness.stale"),
                        UsageFormat.relativeAge(of: summary.generatedAt, now: now)))
                .font(.caption)
                .foregroundStyle(.secondary)
        case .expired:
            let hasError = !(refreshState?.lastError ?? "").isEmpty
            Label(localized(hasError ? "freshness.expired.error" : "freshness.expired"),
                  systemImage: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
        }
    }
}
