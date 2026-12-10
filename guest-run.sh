#!/bin/sh
set -eu

if [ "$1" = schemes ]; then
    action=schemes
    kind=xcode
    target_flag=$2
    target_path=$3
    detailed_logs=$4
else
    kind=$1
    target_flag=$2
    target_path=$3
    scheme=$4
    device=$5
    requested_app=$6
    flutter=$7
    boot_timeout=$8
    action=$9
    detailed_logs=${10}
    flavor=${11:-}
fi

# Reserve stdout for the bundle ID or scheme listing returned to the Windows CLI.
exec 3>&1 1>&2

work=$(/usr/bin/mktemp -d "${TMPDIR:-/tmp}/pome-build.XXXXXXXX")
trap '/bin/rm -rf -- "$work"' EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM

/bin/mkdir "$work/source"
/usr/bin/tar -xzf - -C "$work/source"
cd "$work/source"
source_root=$PWD
if [ "$detailed_logs" = true ]; then
    printf 'POME_SOURCE_ROOT %s\t%s\n' "$source_root" "$(pwd -P)"
fi

export PATH="$HOME/.local/bin:/usr/local/bin:/opt/homebrew/bin:$PATH"

install_pods() (
    cd "$target_dir" || exit 1
    set -- pod install
    if [ -f Podfile.lock ]; then
        set -- "$@" --deployment
    fi

    # A Gemfile can live beside the Podfile or in a parent project directory.
    search_dir=$PWD
    while :; do
        if [ -f "$search_dir/Gemfile" ]; then
            if ! command -v bundle >/dev/null 2>&1; then
                echo "error: Install Bundler on macOS to use $search_dir/Gemfile."
                exit 1
            fi
            export BUNDLE_GEMFILE="$search_dir/Gemfile"
            set -- bundle exec "$@"
            break
        fi
        [ "$search_dir" != "$source_root" ] || break
        search_dir=${search_dir%/*}
    done
    if [ "$1" = pod ] && ! command -v pod >/dev/null 2>&1; then
        echo "error: Install CocoaPods on macOS to use $target_dir/Podfile."
        exit 1
    fi
    COCOAPODS_DISABLE_STATS=true LANG=en_US.UTF-8 "$@"
)

if [ "$kind" = flutter ]; then
    printf 'POME_STAGE build\n'
    export FLUTTER_SUPPRESS_ANALYTICS=true
    set -- build ios --debug --simulator
    if [ -n "$flavor" ]; then
        set -- "$@" "--flavor=$flavor"
    fi
    if [ "$detailed_logs" = true ]; then
        set -- "$@" --verbose
    fi
    "$flutter" "$@"
    products="$work/source/build/ios/iphonesimulator"
else
    target_dir=$(/usr/bin/dirname "./$target_path")
    if [ -f "$target_dir/Podfile" ]; then
        printf 'POME_STAGE pods\n'
        install_pods || {
            pod_status=$?
            printf 'error: CocoaPods installation exited with status %s.\n' "$pod_status"
            exit "$pod_status"
        }
        if [ "$target_flag" = -project ]; then
            target_path=${target_path%.xcodeproj}.xcworkspace
            target_flag=-workspace
            if [ ! -d "./$target_path" ]; then
                echo "error: CocoaPods did not create $target_path. Select the workspace named in your Podfile."
                exit 1
            fi
        fi
    fi
    if [ "$action" = schemes ]; then
        printf 'POME_STAGE schemes\n'
        /usr/bin/xcodebuild "$target_flag" "./$target_path" -list -json >&3
        exit 0
    fi
    printf 'POME_STAGE build\n'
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
if [ "$action" = build ]; then
    printf '%s\n' "$bundle_id" >&3
    exit 0
fi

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
if [ "$action" = debug ]; then
    # LLDB needs the object files in DerivedData for the life of the session.
    printf '%s\n%s\n' "$work" "$bundle_id" >&3
    trap '/bin/rmdir -- "$lock"' EXIT
    exit 0
fi
printf 'POME_STAGE launch\n'
/usr/bin/xcrun simctl launch --terminate-running-process "$device" "$bundle_id"
printf '%s\n' "$bundle_id" >&3
