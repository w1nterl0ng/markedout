#!/bin/zsh
# Run ./build.sh first. Package in a fresh directory to exclude local data.
set -eu
cd "${0:A:h}/.."
version=$(<VERSION)
[[ "$version" =~ '^[0-9]+\.[0-9]+\.[0-9]+-beta\.[1-9][0-9]*$' ]]
sourceApp="Marked Out.app"
[[ "$(plutil -extract MarkedOutVersion raw "$sourceApp/Contents/Info.plist")" == "$version" ]]
runtime=.build/python/cpython-3.14.10-macos-aarch64-none
[[ -x "$runtime/bin/python3.14" ]] || uv python install 3.14.10 --install-dir .build/python --no-bin
stage=$(mktemp -d "$PWD/.build/package.XXXXXXXX")
app="$stage/$sourceApp"
ditto "$sourceApp" "$app"
res="$app/Contents/Resources"
mkdir -p "$res/runtime/bin" "$res/models" "$res/src/beatcop/assets"
cp "$runtime/bin/python3.14" "$res/runtime/bin/"
rsync -a --exclude libpython3.14.dylib --exclude pkgconfig --exclude site-packages --exclude __pycache__ --exclude '*.pyc' "$runtime/lib" "$res/runtime/"
uv pip install --python "$runtime/bin/python3.14" --target "$res/runtime/lib/python3.14/site-packages" --link-mode copy -r requirements.txt
# Leave out command-line entry points and local build paths.
mv "$res/runtime/lib/python3.14/site-packages/bin" "$stage/cli"
sed -i '' "s|$PWD/$runtime|/usr/local|g" "$res/runtime/lib/python3.14"/_sysconfig*darwin*.{py,json}
cp launch.py "$res/"
cp src/*.py "$res/src/"
cp src/beatcop/*.{py,LICENSE} "$res/src/beatcop/"
cp src/beatcop/assets/blank.gp* "$res/src/beatcop/assets/"
cp models/beatthis_final0.onnx "$res/models/"
cp README.md "$res/"
codesign --force --deep --sign - "$app"
codesign --verify --deep --strict "$app"
mkdir -p .build/releases
archive="$PWD/.build/releases/MarkedOut-$version-macOS-arm64.zip"
ditto -c -k --norsrc --keepParent "$app" "$archive"
cd "${archive:h}"
shasum -a 256 "${archive:t}" > "${archive:t}.sha256"
echo "$archive"
