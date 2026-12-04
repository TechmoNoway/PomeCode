#!/bin/sh
set -eu

helper='/Applications/Pome Simulator Capture.app'
[ -d "$helper" ] || helper="$HOME/Applications/Pome Simulator Capture.app"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$helper/Contents/Info.plist" 2>/dev/null) || version=
if [ "$version" != 2 ] && [ "$version" != 3 ] && [ "$version" != 4 ] && [ "$version" != 5 ]; then
    echo 'Install Pome Simulator Capture in Applications on macOS.' >&2
    exit 1
fi
simulator_title=$1
input_mode=$2
device=$3
fps=${5:-30}
if [ "$fps" = 60 ] && [ "$version" -lt 4 ]; then
    echo 'Install Pome Simulator Capture version 4 or newer to select 60 FPS.' >&2
    exit 1
fi
capture_mode=live
if [ "${4:-jpeg}" = h264 ]; then
    if [ "$version" = 2 ]; then
        echo 'Install Pome Simulator Capture version 3 or newer for H.264.' >&2
        exit 1
    fi
    capture_mode=live-h264
fi

work=$(/usr/bin/mktemp -d /tmp/pome-simulator-stream.XXXXXXXX)
relay=
input_relay=
reference_worker=
cleanup() {
    if [ -n "$reference_worker" ]; then
        kill "$reference_worker" 2>/dev/null || :
        wait "$reference_worker" 2>/dev/null || :
    fi
    if [ -n "$input_relay" ]; then
        kill "$input_relay" 2>/dev/null || :
        wait "$input_relay" 2>/dev/null || :
    fi
    if [ -n "$relay" ]; then
        kill "$relay" 2>/dev/null || :
        wait "$relay" 2>/dev/null || :
    fi
    /bin/rm -rf -- "$work"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM

/usr/bin/mkfifo "$work/frames"
/bin/cat "$work/frames" &
relay=$!
set -- "$work" "$simulator_title" "$capture_mode"
if [ "$version" -ge 4 ]; then set -- "$@" "$fps"; fi
/usr/bin/open -n -a "$helper" --args "$@"

if [ "$input_mode" = input ]; then
    input_helper='/Applications/Pome Simulator Input.app'
    [ -d "$input_helper" ] || input_helper="$HOME/Applications/Pome Simulator Input.app"
    input_version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$input_helper/Contents/Info.plist" 2>/dev/null) || input_version=
    if [ "$input_version" = 2 ]; then
        developer_dir=$(/usr/bin/xcode-select -p)
        exec 3<&0
        "$input_helper/Contents/MacOS/Input" "$work" "$device" "$developer_dir" <&3 >&2 &
        input_relay=$!
        exec 3<&-
    else
        echo '@pome-input Install Pome Simulator Input version 2 in Applications on macOS.' >&2
    fi
fi

startup=0
reported=
reported_input=
reference_started=
while kill -0 "$relay" 2>/dev/null; do
    status=$(/bin/cat "$work/status.txt" 2>/dev/null) || status=
    case "$status" in
        permission-required*)
            echo 'Grant Pome Simulator Capture Screen & System Audio Recording access in macOS, then reconnect.' >&2
            exit 1
            ;;
        error*) printf '%s\n' "$status" >&2; exit 1 ;;
        capturing*)
            if [ -z "$reported" ]; then
                printf '%s\n' "$status" >&2
                reported=1
            fi
            ;;
    esac
    if [ -n "$input_relay" ]; then
        input_status=$(/bin/cat "$work/input-status.txt" 2>/dev/null) || input_status=
        if [ "$input_status" = 'Input ready' ] && ! kill -0 "$input_relay" 2>/dev/null; then
            input_status='Simulator input disconnected.'
        fi
        if [ -n "$input_status" ] && [ "$input_status" != "$reported_input" ]; then
            printf '@pome-input %s\n' "$input_status" >&2
            reported_input=$input_status
        fi
        if [ -n "$reference_worker" ] && ! kill -0 "$reference_worker" 2>/dev/null; then
            wait "$reference_worker" 2>/dev/null || :
            reference_worker=
        fi
        if [ "$reported" = 1 ] && [ "$input_status" = 'Input ready' ] && [ -z "$reference_worker" ] &&
            { [ -z "$reference_started" ] || [ -f "$work/reference-request" ]; }; then
            /bin/rm -f "$work/reference-request"
            reference_started=1
            (
                if /usr/bin/xcrun simctl io "$device" screenshot "$work/device.png" >/dev/null 2>&1 &&
                    /usr/bin/sips -Z 192 "$work/device.png" --out "$work/reference.png" >/dev/null 2>&1; then
                    printf '@pome-input-reference %s\n' "$(/usr/bin/base64 -b 0 -i "$work/reference.png")" >&2
                else
                    echo '@pome-input-reference-failed' >&2
                fi
            ) &
            reference_worker=$!
        fi
    fi
    if [ -z "$reported" ] && [ "$startup" -ge 25 ]; then
        echo 'The macOS capture helper did not start within 25 seconds.' >&2
        exit 1
    fi
    startup=$((startup + 1))
    /bin/sleep 1
done
status=$(/bin/cat "$work/status.txt" 2>/dev/null) || status=
case "$status" in error*) printf '%s\n' "$status" >&2; exit 1 ;; esac
wait "$relay"
