#!/bin/sh
set -eu

kind=$1
target_flag=$2
target_path=$3
scheme=$4
device=$5
requested_app=$6
flutter=$7
boot_timeout=$8

# Reserve stdout for the bundle ID returned to the Windows CLI.
exec 3>&1 1>&2

work=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/pome-build.XXXXXXXX")
trap '/bin/rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM

/bin/mkdir "$work/source"
/usr/bin/tar -xzf - -C "$work/source"
cd "$work/source"

printf 'POME_STAGE build\n'
if [ "$kind" = flutter ]; then
    export PATH="$HOME/.local/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"
    export FLUTTER_SUPPRESS_ANALYTICS=true
    "$flutter" build ios --debug --simulator
    products="$work/source/build/ios/iphonesimulator"
else
    /usr/bin/xcodebuild "$target_flag" "./$target_path" -scheme "$scheme" \
        -configuration Debug -sdk iphonesimulator \
        -destination "platform=iOS Simulator,id=$device" \
        -derivedDataPath "$work/DerivedData" CODE_SIGNING_ALLOWED=NO build
    products="$work/DerivedData/Build/Products/Debug-iphonesimulator"
fi

if [ -n "$requested_app" ]; then
    set -- "$products/$requested_app"
else
    set -- "$products"/*.app
fi
if [ "$#" -ne 1 ] || [ ! -d "$1" ]; then
    echo "Expected one built .app in $products. Use --app NAME.app if there are multiple products."
    exit 1
fi
app=$1
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$app/Info.plist")
printf 'POME_STAGE boot\n'
/usr/bin/xcrun simctl bootstatus "$device" -b &
boot_pid=$!
(
    /bin/sleep "$boot_timeout" &
    sleep_pid=$!
    trap 'kill "$sleep_pid" 2>/dev/null || :; exit 0' TERM
    wait "$sleep_pid"
    if kill -0 "$boot_pid" 2>/dev/null; then
        printf 'Simulator did not finish booting within %s seconds.\n' "$boot_timeout"
        kill -TERM "$boot_pid" 2>/dev/null || :
    fi
) &
timer_pid=$!
trap 'kill "$timer_pid" "$boot_pid" 2>/dev/null || :; exit 130' INT
trap 'kill "$timer_pid" "$boot_pid" 2>/dev/null || :; exit 143' HUP TERM
boot_result=0
wait "$boot_pid" || boot_result=$?
kill "$timer_pid" 2>/dev/null || :
wait "$timer_pid" || :
trap 'exit 130' INT
trap 'exit 143' HUP TERM
test "$boot_result" -eq 0 || exit "$boot_result"
simulator="$(/usr/bin/xcode-select -p)/Applications/Simulator.app"
if [ -d "$simulator" ]; then
    /usr/bin/open -a "$simulator" --args -CurrentDeviceUDID "$device"
fi

# Serialize install and launch on this simulator across simultaneous runs.
lock="${TMPDIR:-/tmp}/pome-sim-$(/usr/bin/id -u)-$device.lock"
if ! /bin/mkdir "$lock"; then
    echo "Another run is installing on $device (lock: $lock)."
    exit 1
fi
trap '/bin/rmdir -- "$lock"; /bin/rm -rf -- "$work"' EXIT
printf 'POME_STAGE install\n'
/usr/bin/xcrun simctl install "$device" "$app"
printf 'POME_STAGE launch\n'
/usr/bin/xcrun simctl launch --terminate-running-process "$device" "$bundle_id"
printf '%s\n' "$bundle_id" >&3
