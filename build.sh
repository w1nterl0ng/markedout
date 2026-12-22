#!/bin/zsh
set -eu
cd "${0:A:h}"
version=$(<VERSION)
base=${version%-beta.*}
beta=${version##*-beta.}
app="${BUILD_DIR:-.}/Marked Out.app/Contents"
mkdir -p "$app/Resources" .build/MarkedOut.iconset
swift -module-cache-path "$PWD/.build/modules" scripts/icon.swift .build/MarkedOut.iconset
iconutil -c icns .build/MarkedOut.iconset -o "$app/Resources/MarkedOut.icns"
cp .build/MarkedOut.iconset/icon_256x256.png docs/MarkedOut.png
mkdir -p "$app/MacOS"
cat > "$app/Info.plist" <<END
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.markedout.app</string>
<key>CFBundleName</key><string>Marked Out</string>
<key>CFBundleExecutable</key><string>MarkedOut</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$base</string>
<key>CFBundleVersion</key><string>$beta</string>
<key>MarkedOutVersion</key><string>$version</string>
<key>CFBundleIconFile</key><string>MarkedOut.icns</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
END
swiftc -target arm64-apple-macos15.0 -O -module-cache-path "$PWD/.build/modules" -swift-version 5 -parse-as-library App.swift Model.swift Transcribe.swift Bar.swift Preview.swift WaveZoom.swift Regroup.swift Reanalysis.swift MapEditing.swift RegroupPanel.swift -o "$app/MacOS/MarkedOut"
codesign --force --sign - "${app:h}"
