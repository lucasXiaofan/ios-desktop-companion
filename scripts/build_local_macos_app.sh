#!/bin/zsh
set -euo pipefail

SCRIPT_DIR="${0:A:h}"
REPOSITORY_ROOT="${SCRIPT_DIR:h}"
PACKAGE_PATH="$REPOSITORY_ROOT/apps/macos"
BUILD_ROOT="$PACKAGE_PATH/.build/arm64-apple-macosx/debug"
EXECUTABLE_PATH="$BUILD_ROOT/DesktopCompanion"
PLIST_PATH="$PACKAGE_PATH/LocalApp-Info.plist"
DIST_DIRECTORY="$REPOSITORY_ROOT/dist"
APP_PATH="$DIST_DIRECTORY/Desktop Companion.app"

if [[ ! -d "$REPOSITORY_ROOT/core/companion" || ! -f "$PACKAGE_PATH/Package.swift" ]]; then
    print -u2 "Refusing to build: repository markers are missing from $REPOSITORY_ROOT"
    exit 1
fi

swift build --package-path "$PACKAGE_PATH"

if [[ ! -x "$EXECUTABLE_PATH" ]]; then
    print -u2 "Swift build did not produce the expected executable."
    exit 1
fi

STAGING_DIRECTORY="$(mktemp -d "${TMPDIR:-/tmp}/desktop-companion-app.XXXXXX")"
STAGED_APP="$STAGING_DIRECTORY/Desktop Companion.app"
trap 'rm -rf "$STAGING_DIRECTORY"' EXIT

mkdir -p "$STAGED_APP/Contents/MacOS" "$STAGED_APP/Contents/Resources"
cp "$PLIST_PATH" "$STAGED_APP/Contents/Info.plist"
cp "$EXECUTABLE_PATH" "$STAGED_APP/Contents/MacOS/DesktopCompanion"
print -r -- "$REPOSITORY_ROOT" > "$STAGED_APP/Contents/Resources/companion-repository-root.txt"

codesign \
    --force \
    --deep \
    --sign - \
    --requirements '=designated => identifier "com.xiaofanlu.desktopcompanion.local"' \
    "$STAGED_APP"

mkdir -p "$DIST_DIRECTORY"
if [[ -e "$APP_PATH" ]]; then
    rm -rf "$APP_PATH"
fi
ditto "$STAGED_APP" "$APP_PATH"

print "Built: $APP_PATH"
print "Open it with: open '$APP_PATH'"
