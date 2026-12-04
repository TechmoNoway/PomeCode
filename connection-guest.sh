#!/bin/sh

if [ "$(/usr/bin/stat -f %Su /dev/console)" = "$(/usr/bin/id -un)" ] && test "$(/usr/bin/id -u)" -ne 0; then
    echo desktop=ready
    helper='/Applications/Pome Simulator Capture.app'
    [ -d "$helper" ] || helper="$HOME/Applications/Pome Simulator Capture.app"
    version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$helper/Contents/Info.plist" 2>/dev/null) || version=
    if [ ! -d "$helper" ]; then
        echo capture=missing
    elif ! [ "$version" -ge 5 ] 2>/dev/null; then
        echo capture=upgrade
    elif work=$(/usr/bin/mktemp -d /tmp/pome-capture-check.XXXXXXXX); then
        trap '/bin/rm -f -- "$work/permission.txt"; /bin/rmdir -- "$work" 2>/dev/null || :' EXIT
        if /usr/bin/open -n -a "$helper" --args --check-permission "$work" >/dev/null 2>&1; then
            for attempt in 1 2 3 4 5 6 7 8; do
                [ ! -s "$work/permission.txt" ] || break
                /bin/sleep 1
            done
        fi
        case "$(/bin/cat "$work/permission.txt" 2>/dev/null)" in
            allowed) echo capture=ready ;;
            denied) echo capture=permission ;;
            *) echo capture=error ;;
        esac
    else
        echo capture=error
    fi
else
    echo desktop=login
fi

developer=$(/usr/bin/xcode-select -p 2>/dev/null) || developer=
if [ -z "$developer" ] || [ ! -x "$developer/usr/bin/xcodebuild" ]; then
    echo xcode=missing
elif /usr/bin/xcodebuild -checkFirstLaunchStatus >/dev/null 2>&1; then
    echo xcode=ready
    printf '@pome-runtimes\n'
    /usr/bin/xcrun simctl list runtimes --json
else
    echo xcode=setup
fi
