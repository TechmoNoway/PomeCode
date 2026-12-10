#!/bin/sh
set -eu
device=$1
bundle=$2
work=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/pome-preview.XXXXXXXX")
trap '/bin/rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
app="$work/PomePreview.app"
/bin/mkdir "$app"
/bin/cat > "$work/Canvas.swift"
sdk=$(/usr/bin/xcrun --sdk iphonesimulator --show-sdk-path)
arch=$(/usr/bin/uname -m)
/usr/bin/xcrun --sdk iphonesimulator swiftc -parse-as-library -target "$arch-apple-ios17.0-simulator" -sdk "$sdk" "$work/Canvas.swift" -o "$app/PomePreview" >&2
cat > "$app/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$bundle</string>
<key>CFBundleName</key><string>PomePreview</string>
<key>CFBundleDisplayName</key><string>PomeCode Preview</string>
<key>CFBundleExecutable</key><string>PomePreview</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>MinimumOSVersion</key><string>17.0</string>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
<key>UILaunchScreen</key><dict/>
<key>UIApplicationSceneManifest</key><dict><key>UIApplicationSupportsMultipleScenes</key><false/></dict>
</dict></plist>
PLIST
/usr/bin/codesign --force --sign - "$app" >&2
/usr/bin/xcrun simctl bootstatus "$device" -b >&2
/usr/bin/open -a "$(/usr/bin/xcode-select -p)/Applications/Simulator.app" --args -CurrentDeviceUDID "$device" >&2
/usr/bin/xcrun simctl install "$device" "$app" >&2
/usr/bin/xcrun simctl launch --terminate-running-process "$device" "$bundle" >&2
printf '%s\n' "$bundle"
