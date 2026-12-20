#!/bin/zsh
set -eu
cd "${0:A:h}"
app="Marked Out.app/Contents"
mkdir -p "$app/MacOS"
cat > "$app/Info.plist" <<'END'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.markedout.app</string>
<key>CFBundleName</key><string>Marked Out</string>
<key>CFBundleExecutable</key><string>MarkedOut</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
END
swiftc -module-cache-path "$PWD/.build/modules" -swift-version 5 -parse-as-library App.swift Preview.swift -o "$app/MacOS/MarkedOut"
codesign --force --sign - "Marked Out.app"
