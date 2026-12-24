#!/bin/zsh
# install.sh — post-build packaging + system install, extracted from the
# legacy monolithic package.sh:
#   patch generated plists (NSExtension / URL scheme / icon) →
#   bundle scripts + localized strings + icon → ad-hoc sign →
#   copy to /Applications → lsregister → (re)install launchd refresh job.
# Requires a prior build (./scripts/build.sh); re-runnable.
# System-mutating: writes /Applications, ~/Library/LaunchAgents, launchd.
set -eu
cd "$(dirname "$0")/.."

APP="build/Build/Products/Release/CCUsageWidget.app"
if [[ ! -d "$APP" ]]; then
  echo "error: $APP not found — run ./scripts/build.sh first" >&2
  exit 1
fi

APEX_PLIST="$APP/Contents/PlugIns/CCUsageWidgetExtension.appex/Contents/Info.plist"

# xcodegen drops the NSExtension dict from custom info plists; re-insert it
# (idempotent: plutil -insert fails when the key exists, hence the || true).
plutil -insert NSExtension -xml '<dict><key>NSExtensionPointIdentifier</key><string>com.apple.widgetkit-extension</string></dict>' "$APEX_PLIST" 2>/dev/null || true
plutil -insert CFBundleDisplayName -string CCUsageWidgetExtension "$APEX_PLIST" 2>/dev/null || true

# Register the widget-tap deep-link scheme (ccusage-widget://detail) in the
# app's generated Info.plist — there is no INFOPLIST_KEY for URL types, so
# insert it post-build. Tapping a widget card then launches/activates the
# app and opens the detail window via .onOpenURL.
plutil -insert CFBundleURLTypes -xml '<array><dict><key>CFBundleURLName</key><string>com.xuyao.ccusage-widget</string><key>CFBundleURLSchemes</key><array><string>ccusage-widget</string></array></dict></array>' "$APP/Contents/Info.plist" 2>/dev/null || true

# Bundle the refresh scripts so the status app can run them and launchd can point at them.
# env.sh travels along: the bundled refresh-usage.sh sources it for node/ccusage probing.
APEX="$APP/Contents/PlugIns/CCUsageWidgetExtension.appex"
mkdir -p "$APP/Contents/Resources"
cp scripts/refresh-usage.sh scripts/merge-usage.js scripts/env.sh "$APP/Contents/Resources/"
chmod +x "$APP/Contents/Resources/refresh-usage.sh" "$APP/Contents/Resources/merge-usage.js"

# Localized strings: xcodegen ignores target-level `resources:`, so install
# the .lproj directories post-build into BOTH bundles (the extension resolves
# Bundle.main to the appex, the app to the .app; system language picks the
# folder at render time).
for BUNDLE in "$APP" "$APEX"; do
  for LPROJ in zh-Hans en; do
    mkdir -p "$BUNDLE/Contents/Resources/$LPROJ.lproj"
    cp "Localization/$LPROJ.lproj/Localizable.strings" "$BUNDLE/Contents/Resources/$LPROJ.lproj/Localizable.strings"
  done
done

# App icon (Dock tile / About / widget gallery). Regenerate with:
#   swift scripts/make-icon.swift Resources/AppIcon.iconset /tmp/preview.png
#   iconutil -c icns Resources/AppIcon.iconset -o Resources/AppIcon.icns
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
plutil -insert CFBundleIconFile -string AppIcon "$APP/Contents/Info.plist" 2>/dev/null || true

# The widget extension process may resolve Bundle.main to the appex; keep a
# script copy there so RefreshUsageIntent.scriptURL() always finds it.
mkdir -p "$APEX/Contents/Resources"
cp scripts/refresh-usage.sh scripts/merge-usage.js scripts/env.sh "$APEX/Contents/Resources/"
chmod +x "$APEX/Contents/Resources/refresh-usage.sh" "$APEX/Contents/Resources/merge-usage.js"

# Ad-hoc signing is sufficient once the sandbox entitlement is in place
# (verified: pluginkit enumerates the extension either way). Ad-hoc also means
# rebuilds never prompt for the login-keychain password. Override with
# CCUSAGE_SIGN_IDENTITY to use a real identity (e.g. Apple Development) if ever
# needed for notarization or distribution.
SIGN_IDENTITY="${CCUSAGE_SIGN_IDENTITY:--}"
echo "signing with: $SIGN_IDENTITY"
sign() {
  local ent="${2:-}"
  for _ in 1 2 3; do
    if [[ -n "$ent" ]]; then
      codesign --force --sign "$SIGN_IDENTITY" --timestamp=none --entitlements "$ent" "$1" && return 0
    else
      codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$1" && return 0
    fi
    sleep 2
  done
  echo "codesign failed after retries: $1" >&2
  return 1
}
sign "$APP/Contents/PlugIns/CCUsageWidgetExtension.appex" "Config/WidgetExtension.entitlements"
sign "$APP"

# Install into /Applications: the WidgetKit gallery enumeration has been
# observed to skip widget extensions hosted from ~/Applications on this machine.
rm -rf /Applications/CCUsageWidget.app
cp -R "$APP" /Applications/CCUsageWidget.app

# Re-register with LaunchServices so the new/changed URL scheme and bundle
# metadata resolve immediately for widget taps.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f /Applications/CCUsageWidget.app

# Install/refresh the launchd refresh job (10-minute cadence).
PLIST="$HOME/Library/LaunchAgents/com.xuyao.ccusage-widget.refresh.plist"
SCRIPT="/Applications/CCUsageWidget.app/Contents/Resources/refresh-usage.sh"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>com.xuyao.ccusage-widget.refresh</string>
	<key>ProgramArguments</key>
	<array>
		<string>/bin/zsh</string>
		<string>$SCRIPT</string>
	</array>
	<key>StartInterval</key>
	<integer>36000</integer>
	<!-- StartInterval is in seconds: 36000 = the 600-minute default in
	     settings.json (refreshIntervalMinutes, phase 7b). The app rewrites
	     this key whenever the user changes the interval in the status
	     window; install.sh only seeds the default. -->
	<key>RunAtLoad</key>
	<true/>
	<key>StandardOutPath</key>
	<string>$HOME/Library/Logs/ccusage-widget-refresh.log</string>
	<key>StandardErrorPath</key>
	<string>$HOME/Library/Logs/ccusage-widget-refresh.err.log</string>
</dict>
</plist>
EOF
launchctl bootout "gui/$UID/com.xuyao.ccusage-widget.refresh" 2>/dev/null || true
launchctl bootstrap "gui/$UID" "$PLIST"
launchctl kickstart -k "gui/$UID/com.xuyao.ccusage-widget.refresh" 2>/dev/null || true

echo "installed: /Applications/CCUsageWidget.app"
