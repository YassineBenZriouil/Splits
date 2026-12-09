#!/bin/zsh
# Builds Splits.app into ./build. With --install, also copies it to ~/Documents/App (if that
# folder exists, else /Applications) and opens it.
set -e
cd "$(dirname "$0")"

APP=build/Splits.app
rm -rf $APP
mkdir -p $APP/Contents/MacOS $APP/Contents/Resources
cp Resources/AppIcon.icns $APP/Contents/Resources/
cat > $APP/Contents/Info.plist <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Splits</string>
<key>CFBundleIdentifier</key><string>com.ybz.splits</string>
<key>CFBundleExecutable</key><string>Splits</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.0</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
</dict></plist>
PLIST

swiftc -O -parse-as-library -import-objc-header Sources/VirtualDisplay.h Sources/*.swift -o $APP/Contents/MacOS/Splits

# Signing: macOS ties the Screen Recording and Accessibility permissions to the app's designated
# requirement. With a local identity named "Splits Local Signing" (a self-signed code-signing
# certificate in your login keychain) that requirement is the same on every build, so the
# permissions survive rebuilds. Without it, fall back to an ad-hoc signature: every rebuild is then a
# "new" app to macOS and the permissions must be granted again.
SIGN_ID="Splits Local Signing"
if security find-identity -p codesigning 2>/dev/null | grep -q "\"$SIGN_ID\""; then
  codesign -s "$SIGN_ID" --force -i com.ybz.splits $APP
else
  echo "Note: no \"$SIGN_ID\" identity found; signing ad-hoc (permissions reset on each rebuild)."
  codesign -s - --force $APP
fi
echo "Built $APP"

if [[ "$1" == "--install" ]]; then
  pkill -f Splits.app/Contents/MacOS || true
  # The author keeps the apps they run in ~/Documents/App; everyone else gets /Applications.
  DEST_DIR=/Applications
  [[ -d "$HOME/Documents/App" ]] && DEST_DIR="$HOME/Documents/App"
  rm -rf "$DEST_DIR/Splits.app"
  cp -R $APP "$DEST_DIR/"
  open "$DEST_DIR/Splits.app"
  echo "Installed $DEST_DIR/Splits.app"
fi
