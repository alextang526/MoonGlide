#!/bin/zsh
set -eu
cd -- "$(dirname -- "$0")"
unset SDKROOT
bundle="${1:?Pass the path of a temporary directory}/MPTests.app/Contents"
mkdir -p "$bundle/MacOS" "$bundle/Resources"
cp MoonGlide.Info.plist "$bundle/Info.plist"
plutil -replace CFBundleIdentifier -string local.MoonGlide.Tests "$bundle/Info.plist"
plutil -replace CFBundleExecutable -string MPTests "$bundle/Info.plist"
cp LICENSE "$bundle/Resources/MoonGlide-LICENSE.txt"
cp MonitorControl-LICENSE.txt "$bundle/Resources/"
cp -R en.lproj zh-Hans.lproj "$bundle/Resources/"
xcrun --sdk macosx clang -fobjc-arc -mmacosx-version-min=14.0 -framework Cocoa -framework CoreAudio \
    -framework SystemConfiguration -framework IOKit -framework ServiceManagement \
    -framework ApplicationServices Tests.m -o "$bundle/MacOS/MPTests"
for language in en zh-Hans; do
    "$bundle/MacOS/MPTests" -AppleLanguages "($language)" -ExpectedLanguage "$language"
done
