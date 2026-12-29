#!/bin/sh
# Builds build/Sharply.app with an ad-hoc signature. Everything stays inside the repository folder.
set -eu
cd "$(dirname "$0")/.."

nice -n 10 swift build -c release --product Sharply -Xswiftc -gnone -Xcc -g0
bin="$(swift build -c release --show-bin-path)/Sharply"

app=build/Sharply.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin" "$app/Contents/MacOS/Sharply"
strip -S -x "$app/Contents/MacOS/Sharply"
cp Resources/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app" 2>/dev/null
codesign --verify --strict "$app"
echo "$app"
