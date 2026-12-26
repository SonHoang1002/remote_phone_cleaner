#!/bin/sh
# Đóng gói dist/PhoneCleaner.app
set -eu
cd "$(dirname "$0")/.."
swift build -c release --product PhoneCleaner
app=dist/PhoneCleaner.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$(swift build -c release --show-bin-path)/PhoneCleaner" "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>PhoneCleaner</string>
<key>CFBundleIdentifier</key><string>local.toolkit.phonecleaner</string>
<key>CFBundleName</key><string>Phone Cleaner</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
EOF
codesign --force --sign - "$app"
echo "Xong: $app"
