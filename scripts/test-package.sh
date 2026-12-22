#!/bin/zsh
set -eu
cd "${0:A:h}/.."
input="${1:A}"
work=$(mktemp -d)
ditto -x -k .build/releases/MarkedOut-$(<VERSION)-macOS-arm64.zip "$work"
cd "$work"
codesign --verify --deep --strict "Marked Out.app"
res="$work/Marked Out.app/Contents/Resources"
runengine() {
    env -i HOME="$work" PATH=/usr/bin:/bin "$res/runtime/bin/python3.14" -I -B "$res/$1" "${@:2}"
}
runengine src/prepare.py "$input" "$work/test.wav"
runengine launch.py analyse "$work/test.wav" "$work/map.json" 0
runengine launch.py export "$input" "$work/map.json" "$work/export.gp"
unzip -tq export.gp
codesign --verify --deep --strict "Marked Out.app"
echo "Verified package in $work"
