#!/bin/zsh
set -euo pipefail
unset SDKROOT
cd -- "$(dirname -- "$0")"
app="${1:?Usage: ./build.sh /absolute/output/directory}/MoonGlide.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp MoonGlide.Info.plist "$app/Contents/Info.plist"
cp SleepNow.icns LICENSE MonitorControl-LICENSE.txt "$app/Contents/Resources/"
mv "$app/Contents/Resources/LICENSE" "$app/Contents/Resources/MoonGlide-LICENSE.txt"
cp -R en.lproj zh-Hans.lproj "$app/Contents/Resources/"
xcrun --sdk macosx clang -Oz -Wl,-dead_strip,-x -fobjc-arc -arch arm64 -mmacosx-version-min=14.0 \
    -framework SystemConfiguration -framework CoreAudio -framework Cocoa -framework IOKit \
    -framework ServiceManagement -framework ApplicationServices \
    SleepNowMenuBar.m Display.m Input.m Controls.m Settings.m -o "$app/Contents/MacOS/MoonGlide"
codesign --force --options runtime --sign "${SIGN_ID:--}" "$app"
codesign --verify --deep --strict "$app"
plutil -lint "$app/Contents/Info.plist"
