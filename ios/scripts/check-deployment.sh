#!/bin/sh
# Check what a phone would load, including the keyboard embedded in the app.
set -eu
products=${1:?Pass the directory containing the built Silas.app}
floor=17.0

check_binary() {
    # vtool prints a build version for each architecture in the executable.
    metadata=$(xcrun vtool -show-build "$1")
    versions=$(printf '%s\n' "$metadata" | awk '$1 == "minos" {print $2}')
    test -n "$versions" || { echo "No minimum OS in $1" >&2; exit 1; }
    for version in $versions; do
        if [ "$version" != "$floor" ]; then
            echo "$1 requires iOS $version, expected $floor" >&2
            exit 1
        fi
    done
}

check_bundle() {
    plist="$1/Info.plist"
    version=$(plutil -extract MinimumOSVersion raw -o - "$plist")
    if [ "$version" != "$floor" ]; then
        echo "$plist requires iOS $version, expected $floor" >&2
        exit 1
    fi
    executable=$(plutil -extract CFBundleExecutable raw -o - "$plist")
    check_binary "$1/$executable"
    if [ -f "$1/$executable.debug.dylib" ]; then
        check_binary "$1/$executable.debug.dylib"
    fi
    echo "$executable supports iOS $floor"
}

check_bundle "$products/Silas.app"
check_bundle "$products/Silas.app/PlugIns/SilasKeyboard.appex"
if [ -d "$products/SilasUITests-Runner.app" ]; then
    check_bundle "$products/SilasUITests-Runner.app/PlugIns/SilasUITests.xctest"
fi
