# CCUsageWidget

[English](README.en.md) | 简体中文

[![CI](https://github.com/biexuxiaoyao/ccusage-widget/actions/workflows/ci.yml/badge.svg)](https://github.com/biexuxiaoyao/ccusage-widget/actions/workflows/ci.yml)

Native macOS WidgetKit desktop widget: renders local usage from [ccusage](https://github.com/ryoppippi/ccusage) (today / week / month cost and tokens, share by tool) as Desktop / Notification Center cards. **No resident daemon** — data is refreshed to local JSON on a launchd schedule; WidgetKit renders it.

![ccusage desktop widget (medium card)](assets/readme-card.png)

*Medium card: month/week/day summaries + per-tool share bars; tap the card to open the detail window (7/30/90-day selectable trend / daily table).*

**Gallery**

| Status window | Detail window | Privacy mode | Dark mode | Desktop card (medium) | Desktop card (small) |
| --- | --- | --- | --- | --- | --- |
| ![Status window](assets/screenshots/status-window.png) | ![Detail window](assets/screenshots/detail-window.png) | ![Privacy mode masks amounts](assets/screenshots/status-privacy-on.png) | ![Status window in dark mode](assets/screenshots/status-window-dark.png) | ![Desktop medium card](assets/screenshots/desktop-medium.png) | ![Desktop small card](assets/screenshots/desktop-small.png) |
| Month/week/day summaries and refresh | 7/30/90-day selectable trend chart, share by tool, daily table | Amounts masked (••••) for screen sharing; tokens kept | Follows the system appearance (schedule-driven when Auto is on) | Three period rows + per-agent panel, live on desktop | Headline month figure + today row, inline freshness notice when stale, live on desktop |

## Features

- Two widget sizes: small (month cost + today), medium (month/week/day summaries + per-tool share bars)
- Detail window: three stat tiles, cost bar chart (Swift Charts, 7/30/90-day selectable), per-tool share, daily table
- Privacy mode: amounts masked (••••) while sharing your screen (tokens kept); one-tap toggle in the status window
- Custom refresh interval: 60–1440 minutes (status window; default 600; the launchd job is rewritten and re-registered)
- One-tap in-card refresh (App Intents); tapping the card deep-links to the detail window
- Chinese / English, rendered in the system language
- Same numbers as the `ccusage` CLI (local reads only — no uploads, no account)

## Requirements

- macOS 14+ (required for interactive widgets; Xcode 16+ for development)
- [xcodegen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`)
- node (for the data refresh scripts)
- [ccusage](https://github.com/ryoppippi/ccusage) — the **upstream data engine**: every number in this widget comes from it:

  ```sh
  npm install -g ccusage   # or pnpm / bun / brew; make sure ccusage is on PATH
  ccusage daily --json     # verify: it should print JSON
  ```

## Build & Install

### Contributor verification path (no system changes)

To only verify that the code compiles and tests pass, use the three-step flow — it writes nothing to `/Applications` and registers no launchd job:

```sh
./scripts/doctor.sh    # read-only environment diagnostics: toolchain / node / ccusage / launchd / data files, per-item OK/WARN/FAIL
./scripts/build.sh     # pure build: xcodegen generate + xcodebuild → build/ (log: /tmp/ccusage-widget-build.log)
./scripts/test.sh      # Swift unit tests (Tests/CCUsageCoreTests) + node contract tests (scripts/*.test.js)
```

### Install on this machine

Homebrew (no build required, recommended for end users):

```sh
brew tap biexuxiaoyao/tap
brew install --cask biexuxiaoyao/tap/ccusage-widget
```

Requires Node.js and ccusage (`npm install -g ccusage`). On Homebrew 7+, if the tap is reported untrusted after tapping, run `brew trust biexuxiaoyao/tap`. The cask registers the launchd refresh job automatically (every 600 minutes by default; changeable in the status window); uninstall with `brew uninstall --cask biexuxiaoyao/tap/ccusage-widget` (add `--zap` to also remove the refresh logs).

The release zip is ad-hoc signed and **not notarized**: if macOS blocks first launch, right-click `/Applications/CCUsageWidget.app` → Open once (same for the DMG / source paths).

The cask and `scripts/install.sh` share the same app path (`/Applications/CCUsageWidget.app`) and the same launchd job (`com.xuyao.ccusage-widget.refresh`), so the two channels overwrite each other — pick one and stick with it. Re-running `install.sh` after `brew install` replaces the app but leaves the brew receipt behind (`brew info` still reports it installed); `brew uninstall --cask` also removes an app installed by install.sh; re-running `install.sh` resets a custom refresh interval to the 600-minute default (`doctor.sh` warns on the mismatch); and `brew uninstall --cask` removes the LaunchAgents plist as well — re-run `install.sh` to restore the refresh job.

Alternatively, download the DMG from GitHub Releases (`CCUsageWidget-<version>-macOS.dmg`): open it and drag `CCUsageWidget.app` into `Applications`; verify integrity with the accompanying `.sha256` file.

From source (contributor path):

```sh
./scripts/build.sh      # build first (install.sh consumes its output)
./scripts/install.sh    # patch plists/resources → ad-hoc sign → /Applications → register the launchd refresh job (every 600 minutes by default; changeable in the status window)
```

Combined entry point ( = `build.sh` + `install.sh`, backward compatible):

```sh
./scripts/package.sh
```

Uninstall (stops the launchd job, removes the plist and `/Applications/CCUsageWidget.app`; supports `--dry-run` preview):

```sh
./scripts/uninstall.sh
```

After installing: right-click the Desktop → Edit Widgets → search "ccusage" → drag it in. The host app (`/Applications/CCUsageWidget.app`) provides a status window with a manual Refresh button.

Signing: ad-hoc (`CODE_SIGN_IDENTITY="-"`) is enough to run locally; override with the `CCUSAGE_SIGN_IDENTITY` environment variable for distribution / notarization.

See [docs/troubleshooting.md](docs/troubleshooting.md) for troubleshooting; [docs/data-contract.md](docs/data-contract.md) for the data file field contract.

## Architecture

```
ccusage CLI
   │  launchd job runs scripts/refresh-usage.sh on the configured interval (600 minutes by default)
   ▼
scripts/merge-usage.js  →  usage.json (atomic write; dual-written to the real dir + sandbox container mirror)
   │                          │
   ▼                          ▼
WidgetKit extension        Host app (status window: values + Refresh button)
(Desktop/NC cards, read-only)
   │  tap card → widgetURL
   ▼
 ccusage-widget://detail → detail window (7/30/90-day selectable trend / per-tool share / daily table)
```

## Data & Privacy

- Data file: `~/Library/Application Support/CCUsageWidget/usage.json` (written by launchd; the sandboxed extension reads the mirror inside its own container — `refresh-usage.sh` dual-writes both)
- Everything happens on this machine: local CLI produces JSON → scripts write it → WidgetKit reads it read-only. No network service, no stored credentials
- Refresh logs: `~/Library/Logs/ccusage-widget-refresh.{log,err.log}`
- Refresh interval: customizable in the status window (60–1440 minutes, default 600; stored in `settings.json` beside the data file — changing it rewrites and re-registers the launchd job)

## Cost Accounting Notes

The money figures on the cards are a **reference cost**, independent from the two concepts below — do not conflate them:

- **≠ your subscription bill**: subscriptions (e.g. Claude Pro / Max) charge a fixed monthly fee, not per token; these numbers are not bill amounts.
- **≠ your subscription quota balance**: the usage quota of a subscription plan (e.g. a time-window limit) is a separate metering system this widget does not read.
- **= API-equivalent cost**: [ccusage](https://github.com/ryoppippi/ccusage) converts token usage to USD using each model's API pricing — i.e. "roughly what this would cost at API list prices".

Other accounting notes:

- Periods follow your local time zone ("today" is validated against the local calendar day; week / month periods are cut by ccusage on the local calendar).
- Unpriced models count toward token totals but contribute 0 to cost.
- Data is produced and stored entirely on this machine; nothing is uploaded.

Field-level definitions (`usage.json` / `refresh-state.json`): see [docs/data-contract.md](docs/data-contract.md).

## Acknowledgements

- The data source and accounting semantics come from the upstream project [ccusage](https://github.com/ryoppippi/ccusage) (MIT); this widget reimplements no pricing logic.
- The added value of this project on top of it: launchd-scheduled caching (no CLI run per render), real-dir + sandbox-container dual write, WidgetKit desktop card rendering, Chinese / English localization.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md). Flow: fork → branch → verify with `./scripts/doctor.sh` → `./scripts/build.sh` → `./scripts/test.sh` → PR.

## Open Source

This project is open source under the [MIT License](LICENSE).

- [Contributing guide](CONTRIBUTING.md) · [Security policy](SECURITY.md) · [AI collaboration policy](AI_POLICY.md)
- [Changelog](CHANGELOG.md) · [Agent engineering instructions](AGENTS.md)
- [Data contract](docs/data-contract.md) · [Troubleshooting](docs/troubleshooting.md)

## Star History

If this project helped you, a Star would be appreciated ⭐

<a href="https://www.star-history.com/#biexuxiaoyao/ccusage-widget&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date&theme=dark" />
    <source media="(prefers-color-scheme: light)" srcset="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date" />
    <img alt="Star History Chart" src="https://api.star-history.com/svg?repos=biexuxiaoyao/ccusage-widget&type=Date" />
  </picture>
</a>
