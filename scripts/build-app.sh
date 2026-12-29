#!/bin/sh
# Builds build/Sharply.app with an ad-hoc signature. Everything stays inside the repository folder.
# With --zip it also makes build/Sharply-<version>.zip to copy to another Mac.
set -eu
cd "$(dirname "$0")/.."

nice -n 10 swift build -c release --product Sharply -Xswiftc -gnone -Xcc -g0
bin="$(swift build -c release --show-bin-path)/Sharply"

app=build/Sharply.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$bin" "$app/Contents/MacOS/Sharply"
strip -S -x "$app/Contents/MacOS/Sharply"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns LICENSE THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
codesign --force --sign - "$app" 2>/dev/null
codesign --verify --strict "$app"
echo "$app"

if [ "${1:-}" = "--zip" ]; then
    version="$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)"
    zip="build/Sharply-$version.zip"
    rm -f "$zip"
    ditto -c -k --keepParent "$app" "$zip"
    echo "$zip"
fi
