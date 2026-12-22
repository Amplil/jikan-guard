#!/bin/sh
set -eu
if ! command -v xcodebuild >/dev/null || ! command -v xcodegen >/dev/null; then
    printf '%s\n' "Requires macOS with Xcode (xcodebuild) and XcodeGen." >&2
    exit 1
fi

here=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
# Copy only project inputs so existing Xcode worktrees and settings are untouched.
mkdir "$tmp/ios"
for item in project.yml App Monitor Shared; do
    cp -R "$here/../$item" "$tmp/ios/"
done
cd "$tmp/ios"
xcodegen generate
xcodebuild -project JikanGuard.xcodeproj -scheme JikanGuard -configuration Debug \
    -destination 'generic/platform=iOS Simulator' -derivedDataPath "$tmp/DerivedData" \
    CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build

app="$tmp/DerivedData/Build/Products/Debug-iphonesimulator/JikanGuard.app"
extension="$app/PlugIns/GuardMonitor.appex"
group='group.jp.jarvis.dopagakiguard'
check_key() {
    actual=$(/usr/libexec/PlistBuddy -c "Print $2" "$1")
    if [ "$actual" != "$3" ]; then
        printf '%s: %s = %s (expected %s)\n' "$1" "$2" "$actual" "$3" >&2
        exit 1
    fi
}

check_key "$app/Info.plist" :CFBundleIdentifier jp.jarvis.dopagakiguard
check_key "$extension/Info.plist" :CFBundleIdentifier jp.jarvis.dopagakiguard.monitor
check_key "$app/Info.plist" :GuardAppGroup "$group"
check_key "$extension/Info.plist" :GuardAppGroup "$group"
for entitlement in App/JikanGuard.entitlements Monitor/GuardMonitor.entitlements; do
    check_key "$entitlement" :com.apple.security.application-groups:0 '$(GUARD_APP_GROUP)'
    check_key "$entitlement" :com.apple.developer.family-controls true
done
printf '%s\n' "Unsigned Simulator build, embedded extension, IDs and entitlements source checks passed."
