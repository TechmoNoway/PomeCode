#!/bin/sh
set -eu

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ]; then
    echo "Usage: sh build.sh OUTPUT.app [capture|input]" >&2
    exit 2
fi

app=$1
case "${2:-capture}" in
    capture)
        name='Pome Simulator Capture'
        identifier=dev.pomecode.simulatorcapture
        executable=Capture
        version=5
        ;;
    input)
        name='Pome Simulator Input'
        identifier=dev.pomecode.simulatorinput
        executable=Input
        version=2
        ;;
    *) echo 'Choose capture or input.' >&2; exit 2 ;;
esac
case "$app" in
    /*.app) ;;
    *) echo "Use an absolute output path ending in .app." >&2; exit 2 ;;
esac
if [ -e "$app" ]; then
    echo "Output already exists: $app" >&2
    exit 1
fi

source_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
parent=$(dirname -- "$app")
mkdir -p "$parent"
work=$(mktemp -d "$parent/.pome-capture.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
bundle="$work/$(basename -- "$app")"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key>
  <string>$identifier</string>
  <key>CFBundleExecutable</key>
  <string>$executable</string>
  <key>CFBundleName</key>
  <string>$name</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleVersion</key>
  <string>$version</string>
  <key>LSMinimumSystemVersion</key>
  <string>15.0</string>
  <key>LSUIElement</key>
  <true/>
</dict>
</plist>
PLIST
if [ "$executable" = Capture ]; then
    /usr/libexec/PlistBuddy -c 'Add :NSScreenCaptureUsageDescription string PomeCode captures the selected iPhone Simulator window.' "$bundle/Contents/Info.plist"
fi
set --
for arch in ${POME_MAC_ARCHS:-$(/usr/bin/uname -m)}; do
    case "$arch" in x86_64|arm64) ;; *) echo "Unsupported Mac architecture: $arch" >&2; exit 2 ;; esac
    binary="$work/$executable-$arch"
    case "$executable" in
        Capture)
            /usr/bin/xcrun swiftc -parse-as-library -O -target "$arch-apple-macosx15.0" \
                "$source_dir/Capture.swift" "$source_dir/LiveCapture.swift" "$source_dir/H264.swift" -o "$binary"
            ;;
        Input)
            /usr/bin/xcrun clang -fobjc-arc -O2 -target "$arch-apple-macosx15.0" -framework AppKit \
                "$source_dir/SimulatorHID.m" -o "$binary"
            ;;
    esac
    set -- "$@" "$binary"
done
/usr/bin/xcrun lipo -create "$@" -output "$bundle/Contents/MacOS/$executable"
if [ -n "${POME_DEVELOPER_ID_APPLICATION:-}" ]; then
    /usr/bin/codesign --force --sign "$POME_DEVELOPER_ID_APPLICATION" --options runtime --timestamp "$bundle"
else
    /usr/bin/codesign --force --sign - "$bundle"
fi
/usr/bin/codesign --verify --strict "$bundle"
/bin/mv -n "$bundle" "$parent"
if [ -e "$bundle" ]; then
    echo "Output already exists: $app" >&2
    exit 1
fi
