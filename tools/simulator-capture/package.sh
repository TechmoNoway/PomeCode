#!/bin/sh
set -eu

if [ "$#" -lt 1 ] || [ "$#" -gt 2 ] || { [ "$#" -eq 2 ] && [ "$2" != '--development' ]; }; then
    echo 'Usage: sh package.sh OUTPUT.pkg [--development]' >&2
    exit 2
fi
output=$1
case "$output" in /*.pkg) ;; *) echo 'Use an absolute output path ending in .pkg.' >&2; exit 2 ;; esac
if [ -e "$output" ]; then
    echo "Output already exists: $output" >&2
    exit 1
fi
development=${2:-}
if [ -z "$development" ]; then
    : "${POME_DEVELOPER_ID_APPLICATION:?Set the Developer ID Application signing identity.}"
    : "${POME_DEVELOPER_ID_INSTALLER:?Set the Developer ID Installer signing identity.}"
    : "${POME_NOTARY_PROFILE:?Set the notarytool Keychain profile name.}"
else
    unset POME_DEVELOPER_ID_APPLICATION
fi

source_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
parent=$(dirname -- "$output")
/bin/mkdir -p "$parent"
work=$(/usr/bin/mktemp -d "$parent/.pome-package.XXXXXXXX")
trap '/bin/rm -rf -- "$work"' EXIT
export POME_MAC_ARCHS='x86_64 arm64'
root="$work/apps"
capture="$root/Pome Simulator Capture.app"
input="$root/Pome Simulator Input.app"
/bin/sh "$source_dir/build.sh" "$capture"
/bin/sh "$source_dir/build.sh" "$input" input
/usr/bin/xcrun lipo "$capture/Contents/MacOS/Capture" -verify_arch x86_64 arm64
/usr/bin/xcrun lipo "$input/Contents/MacOS/Input" -verify_arch x86_64 arm64

/usr/bin/pkgbuild --analyze --root "$root" "$work/components.plist"
/usr/libexec/PlistBuddy -c 'Set :0:BundleIsRelocatable false' -c 'Set :1:BundleIsRelocatable false' "$work/components.plist"
/usr/bin/pkgbuild --root "$root" --component-plist "$work/components.plist" \
    --identifier dev.pomecode.simulatorhelpers --version 1.0.0 \
    --install-location /Applications "$work/component.pkg"
/bin/cat > "$work/Distribution.xml" <<'XML'
<?xml version="1.0" encoding="UTF-8"?>
<installer-gui-script minSpecVersion="2">
  <title>PomeCode Simulator Helpers</title>
  <options customize="never" require-scripts="false" hostArchitectures="x86_64,arm64" />
  <domains enable_anywhere="false" enable_currentUserHome="false" enable_localSystem="true" />
  <volume-check>
    <allowed-os-versions><os-version min="15.0" /></allowed-os-versions>
  </volume-check>
  <choices-outline><line choice="helpers" /></choices-outline>
  <choice id="helpers" visible="false"><pkg-ref id="dev.pomecode.simulatorhelpers" /></choice>
  <pkg-ref id="dev.pomecode.simulatorhelpers">component.pkg</pkg-ref>
</installer-gui-script>
XML
package="$work/$(basename -- "$output")"
set -- --distribution "$work/Distribution.xml" --package-path "$work"
if [ -n "$development" ]; then
    /usr/bin/productbuild "$@" "$package"
else
    /usr/bin/productbuild "$@" --sign "$POME_DEVELOPER_ID_INSTALLER" "$package"
    /usr/sbin/pkgutil --check-signature "$package"
    /usr/bin/xcrun notarytool submit "$package" --keychain-profile "$POME_NOTARY_PROFILE" --wait
    /usr/bin/xcrun stapler staple "$package"
    /usr/bin/xcrun stapler validate "$package"
fi
/bin/ln "$package" "$output"
printf '%s\n' "$output"
