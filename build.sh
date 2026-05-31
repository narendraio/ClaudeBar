#!/bin/bash
# Builds ClaudeBar and assembles a runnable .app bundle.
set -euo pipefail
cd "$(dirname "$0")"

APP="ClaudeBar.app"
CONTENTS="$APP/Contents"

echo "==> Compiling (release)…"
swift build -c release

BIN="$(swift build -c release --show-bin-path)/ClaudeBar"

echo "==> Assembling ${APP}…"
rm -rf "$APP"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources"
cp "$BIN" "$CONTENTS/MacOS/ClaudeBar"
cp Sources/ClaudeBar/Resources/*.png "$CONTENTS/Resources/"
cp Sources/ClaudeBar/Resources/*.json "$CONTENTS/Resources/"

cat > "$CONTENTS/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>ClaudeBar</string>
    <key>CFBundleDisplayName</key><string>ClaudeBar</string>
    <key>CFBundleIdentifier</key><string>com.claudebar.app</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleExecutable</key><string>ClaudeBar</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

# Ad-hoc sign so macOS will launch it without quarantine fuss.
codesign --force --deep --sign - "$APP" >/dev/null 2>&1 || true

echo "==> Done: $(pwd)/$APP"
echo "    Launch with: open $APP"
