#!/bin/bash
# Builds dist/MacGPU-Z.app for Intel Macs. Ad-hoc signed unless SIGN_IDENTITY is set.
set -euo pipefail
cd "$(dirname "$0")/.."
version=$(<VERSION)
app="dist/MacGPU-Z.app"

swift build -c release --arch x86_64
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp THIRD_PARTY_NOTICES.md "$app/Contents/Resources/"
cp "$(swift build -c release --arch x86_64 --show-bin-path)/MacGPUZ" "$app/Contents/MacOS/MacGPU-Z"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.kodekit.MacGPU-Z</string>
    <key>CFBundleExecutable</key><string>MacGPU-Z</string>
    <key>CFBundleName</key><string>MacGPU-Z</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleShortVersionString</key><string>$version</string>
    <key>CFBundleVersion</key><string>$version</string>
    <key>LSMinimumSystemVersion</key><string>26.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --options runtime --sign "${SIGN_IDENTITY:--}" "$app"
codesign --verify --strict "$app"
echo "Built $app"
