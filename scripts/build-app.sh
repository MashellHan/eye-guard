#!/bin/bash
# build-app.sh — Packages the SPM-built EyeGuard executable into a proper macOS .app bundle.
#
# Usage:
#   bash scripts/build-app.sh
#
# The script:
#   1. Builds the release binary via `swift build -c release`
#   2. Creates EyeGuard.app/Contents/{MacOS,Resources}
#   3. Copies the executable into the bundle
#   4. Generates Info.plist with LSUIElement=true (menu-bar-only app)

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"

APP_NAME="EyeGuard"
BUNDLE_ID="com.eyeguard.app"
VERSION="2.0.0"
BUILD_VERSION="20"
COPYRIGHT="Copyright $(date +%Y) EyeGuard. All rights reserved."

APP_BUNDLE="$PROJECT_DIR/$APP_NAME.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

echo "==> Building $APP_NAME (release)..."
cd "$PROJECT_DIR"
swift build -c release

# Locate the built executable
EXECUTABLE="$(swift build -c release --show-bin-path)/$APP_NAME"
if [ ! -f "$EXECUTABLE" ]; then
    echo "ERROR: Built executable not found at $EXECUTABLE"
    exit 1
fi

echo "==> Creating app bundle at $APP_BUNDLE..."

# Clean previous bundle
rm -rf "$APP_BUNDLE"

# Create directory structure
mkdir -p "$MACOS_DIR"
mkdir -p "$RESOURCES_DIR"

# Copy executable
cp "$EXECUTABLE" "$MACOS_DIR/$APP_NAME"
chmod +x "$MACOS_DIR/$APP_NAME"

# T1 fix: Copy the SPM-emitted resource bundle(s) into Resources/.
# Without this, NSLocalizedString returns keys verbatim once the .app
# leaves the dev machine.
BIN_PATH="$(swift build -c release --show-bin-path)"
SHIPPED_BUNDLE=""
shopt -s nullglob
for b in "$BIN_PATH"/*.bundle; do
    cp -R "$b" "$RESOURCES_DIR"/
    name="$(basename "$b")"
    echo "    Copied resource bundle: $name"
    if [ "$name" = "EyeGuard_EyeGuard.bundle" ]; then
        SHIPPED_BUNDLE="$RESOURCES_DIR/$name"
    fi
done
shopt -u nullglob

# T2(a) defensive: SPM has historically lower-cased zh-Hans.lproj on some
# toolchains, which breaks BCP-47 region matching. Restore canonical casing
# if needed (no-op when SPM already preserved it).
if [ -n "$SHIPPED_BUNDLE" ] && [ -d "$SHIPPED_BUNDLE/zh-hans.lproj" ] && [ ! -d "$SHIPPED_BUNDLE/zh-Hans.lproj" ]; then
    mv "$SHIPPED_BUNDLE/zh-hans.lproj" "$SHIPPED_BUNDLE/zh-Hans.lproj"
    echo "    Restored zh-Hans.lproj casing in resource bundle."
fi

# T2(b): Ensure the resource bundle's Info.plist declares the locales it
# ships AND CFBundleAllowMixedLocalizations=true (so Foundation will resolve
# localized strings even when AppleLanguages prefers a non-base locale).
if [ -n "$SHIPPED_BUNDLE" ]; then
    BUNDLE_PLIST="$SHIPPED_BUNDLE/Info.plist"
    if [ ! -f "$BUNDLE_PLIST" ]; then
        /usr/libexec/PlistBuddy -c "Save" "$BUNDLE_PLIST" 2>/dev/null || \
            /bin/echo '{}' | plutil -convert xml1 -o "$BUNDLE_PLIST" -
    fi
    /usr/libexec/PlistBuddy -c "Delete :CFBundleDevelopmentRegion" "$BUNDLE_PLIST" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleDevelopmentRegion string zh-Hans" "$BUNDLE_PLIST"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleLocalizations" "$BUNDLE_PLIST" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations array" "$BUNDLE_PLIST"
    /usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations: string zh-Hans" "$BUNDLE_PLIST"
    /usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations: string en" "$BUNDLE_PLIST"
    /usr/libexec/PlistBuddy -c "Delete :CFBundleAllowMixedLocalizations" "$BUNDLE_PLIST" 2>/dev/null || true
    /usr/libexec/PlistBuddy -c "Add :CFBundleAllowMixedLocalizations bool true" "$BUNDLE_PLIST"
fi

# Generate main Info.plist via PlistBuddy (T4: defaultRegion=zh-Hans + CFBundleLocalizations).
MAIN_PLIST="$CONTENTS_DIR/Info.plist"
rm -f "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleDevelopmentRegion string zh-Hans" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string ${APP_NAME}" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string ${BUNDLE_ID}" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleInfoDictionaryVersion string 6.0" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleName string ${APP_NAME}" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundlePackageType string APPL" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string ${VERSION}" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string ${BUILD_VERSION}" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations array" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations: string zh-Hans" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleLocalizations: string en" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :CFBundleAllowMixedLocalizations bool true" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :LSMinimumSystemVersion string 14.0" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :LSUIElement bool true" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :NSHumanReadableCopyright string ${COPYRIGHT}" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :NSAppleEventsUsageDescription string EyeGuard needs to monitor system events for break scheduling." "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :NSSupportsAutomaticTermination bool false" "$MAIN_PLIST"
/usr/libexec/PlistBuddy -c "Add :NSSupportsSuddenTermination bool false" "$MAIN_PLIST"

# T1 smoke check: fail loudly if localized resources didn't make it.
echo "==> Smoke-checking shipped resource bundle..."
ZH_STRINGS="$RESOURCES_DIR/EyeGuard_EyeGuard.bundle/zh-Hans.lproj/Localizable.strings"
EN_STRINGS="$RESOURCES_DIR/EyeGuard_EyeGuard.bundle/en.lproj/Localizable.strings"
if [ ! -f "$ZH_STRINGS" ]; then
    echo "ERROR: resource bundle missing zh-Hans.lproj/Localizable.strings — i18n will be broken."
    echo "       expected at: $ZH_STRINGS"
    exit 1
fi
if [ ! -f "$EN_STRINGS" ]; then
    echo "ERROR: resource bundle missing en.lproj/Localizable.strings — i18n will be broken."
    echo "       expected at: $EN_STRINGS"
    exit 1
fi
BUNDLE_PLIST="$RESOURCES_DIR/EyeGuard_EyeGuard.bundle/Info.plist"
if ! /usr/libexec/PlistBuddy -c "Print :CFBundleLocalizations" "$BUNDLE_PLIST" 2>/dev/null | grep -q "zh-Hans"; then
    echo "ERROR: resource bundle Info.plist is missing CFBundleLocalizations=zh-Hans."
    exit 1
fi
echo "    OK — zh-Hans.lproj + en.lproj + Info.plist localizations all present."

echo "==> App bundle created successfully."
echo "    $APP_BUNDLE"
echo ""
echo "    To run:  open $APP_BUNDLE"
echo "    To kill: pkill -f EyeGuard.app"
