#!/bin/bash
# Builds Dayline.app (Apple silicon) with the Swift command-line tools (Xcode's actool for the icon).
# Output: build/Dayline.app, copied to ../outputs/Dayline.app and ../outputs/Dayline-mac-<version>.zip
set -euo pipefail
cd "$(dirname "$0")"
VERSION="$(cat VERSION)"
BUILD="$(date -u +%y%m%d%H%M)"
# Swift 6.4's new build system links the app as built for macOS 14, which loses Liquid Glass; the original
# one records the real SDK (checked below).
SPM="-c release --arch arm64 --build-system native"

swift build $SPM --product Dayline
BIN="$(swift build $SPM --show-bin-path)/Dayline"
# Linked without the SDK's real version (after an Xcode update, until `sudo xcodebuild -runFirstLaunch`),
# the app says it was built for macOS 14 and macOS 26+ draw it in the old style instead of Liquid Glass.
# Releases are built against the macOS 27 SDK (Xcode 27).
SDKV="$(xcrun vtool -show-build "$BIN" 2>/dev/null | awk '$1 == "sdk" {print $2; exit}')"
case "$SDKV" in 2[7-9]*|[3-9][0-9]*) ;;
  *) echo "error: Dayline was linked against macOS SDK ${SDKV:-unknown}, not 27 or later (Xcode 27), so it would lose macOS 26 and 27's look."
     echo "Update Xcode to 27 if it is older, then run: sudo xcodebuild -runFirstLaunch   (and build again)"; exit 1 ;;
esac

APP=build/Dayline.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Dayline"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
# The app icon from its Icon Composer file: macOS 26 and later draw it at their own shape (an .icns alone
# is shrunk onto a grey tile there), and actool also writes the .icns that macOS 14 and 15 use.
ICONS="$(mktemp -d)"
if xcrun actool Resources/AppIcon.icon --compile "$ICONS" --platform macosx --minimum-deployment-target 14.0 \
     --app-icon AppIcon --include-all-app-icons --output-partial-info-plist "$ICONS/icon.plist" > "$ICONS/log.txt" 2>&1 && [ -f "$ICONS/Assets.car" ]; then
  cp "$ICONS/Assets.car" "$APP/Contents/Resources/Assets.car"
  [ -f "$ICONS/AppIcon.icns" ] && cp "$ICONS/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
else
  # Xcode updates can leave actool unable to run until `sudo xcodebuild -runFirstLaunch`. The icon compiled
  # last time is kept in Resources/CompiledIcon, so a build never falls back to the old-style icon.
  echo "warning: couldn't compile Resources/AppIcon.icon, using Resources/CompiledIcon:"; cat "$ICONS/log.txt"
  cp Resources/CompiledIcon/Assets.car "$APP/Contents/Resources/Assets.car"
  cp Resources/CompiledIcon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi
cp Resources/WidgetArt/*.png "$APP/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" Resources/Info.plist > "$APP/Contents/Info.plist"

# Desktop widgets: a WidgetKit extension inside the app.
swift build $SPM --product DaylineWidgets
WBIN="$(swift build $SPM --show-bin-path)/DaylineWidgets"
APPEX="$APP/Contents/PlugIns/DaylineWidgets.appex"
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
cp "$WBIN" "$APPEX/Contents/MacOS/DaylineWidgets"
cp Resources/WidgetArt/*.png "$APPEX/Contents/Resources/"
sed -e "s/__VERSION__/$VERSION/g" -e "s/__BUILD__/$BUILD/g" Resources/Widgets-Info.plist > "$APPEX/Contents/Info.plist"
# App Intents metadata, so the widgets' buttons (tick a task, check in a habit) work.
TMPD="$(mktemp -d)"
find "$(pwd)/Sources/DaylineWidgets" -name '*.swift' > "$TMPD/sources.txt"
# (SwiftPM's older layout, then the one Xcode 26.2's toolchain writes)
{ find "$(swift build $SPM --show-bin-path)/DaylineWidgets.build" -name '*.swiftconstvalues' 2>/dev/null || true
  find .build/out/Intermediates.noindex -path '*/Release/DaylineWidgets*' -name '*.swiftconstvalues' 2>/dev/null || true; } > "$TMPD/constvals.txt"
echo "const values: $(wc -l < "$TMPD/constvals.txt") file(s)"
if xcrun --find appintentsmetadataprocessor >/dev/null 2>&1; then
  xcrun appintentsmetadataprocessor \
    --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun --find swiftc)")")")" \
    --module-name DaylineWidgets --sdk-root "$(xcrun --show-sdk-path)" \
    --xcode-version "$(xcodebuild -version 2>/dev/null | awk '/Build version/{print $3}')" \
    --platform-family macOS --deployment-target 14.0 --bundle-identifier com.dayline.mac.widgets \
    --output "$APPEX/Contents/Resources" --target-triple arm64-apple-macos14.0 \
    --dependency-file "$TMPD/deps.d" --stringsdata-file "$TMPD/intents.stringsdata" \
    --source-file-list "$TMPD/sources.txt" --swift-const-vals-list "$TMPD/constvals.txt" \
    --deployment-aware-processing --no-app-shortcuts-localization --force \
    || { echo "warning: App Intents metadata step failed"; xcrun appintentsmetadataprocessor --help 2>&1 | head -60; }
fi
ls -R "$APPEX/Contents/Resources" | head -20

# Ad-hoc signature (free; no Apple developer account). Keeps the same identity for updates.
# The widget is signed first (sandboxed), then the app around it.
codesign --force --sign - --entitlements Resources/Widgets.entitlements --identifier com.dayline.mac.widgets "$APPEX"
codesign --force --sign - --identifier com.dayline.mac "$APP"
codesign --verify --deep --strict "$APP" && echo "Signature OK"

mkdir -p ../outputs
rm -rf ../outputs/Dayline.app ../outputs/Dayline-mac*.zip
cp -R "$APP" ../outputs/Dayline.app
ditto -c -k --keepParent "$APP" "../outputs/Dayline-mac-$VERSION.zip"
echo "Built Dayline $VERSION ($BUILD)"
