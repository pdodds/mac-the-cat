#!/bin/zsh
# Builds build/Mac the Cat.app. Needs only the Command Line Tools (xcode-select --install).
#   ./build.sh               the first time, downloads the web page the cat comes from; later builds reuse what was taken from it
#   ./build.sh page.html     takes the cat from a copy of the page that you saved, with its app.js next to it
set -euo pipefail
page="${1:+${1:A}}"
cd "${0:A:h}"
app="build/Mac the Cat.app"
origin="https://cat-cursor-xi.vercel.app/"
written_for="cd55b0dc2968e036bf2025b0b8e0b34cbc023bf04e7528d1945a57e9254509e3"   # SHA-256 of the page and its app.js on 26 December 2026

if [[ -n "$page" || ! -f Resources/page/glyph.svg ]]; then
  mkdir -p build
  rm -f build/app.js
  if [[ -n "$page" ]]; then
    cp "$page" build/page.html
    if [[ -f "${page:h}/app.js" ]]; then cp "${page:h}/app.js" build/app.js; fi
  else
    echo "Getting the cat from $origin"
    curl -fsSL "$origin" -o build/page.html
    curl -fsSL "${origin}app.js" -o build/app.js
  fi
  if [[ "$(cat build/page.html build/app.js(N) | shasum -a 256 | cut -d' ' -f1)" != "$written_for" ]]; then
    echo "Note: the page has changed since this app was written for it. Building with the page as it is now."
  fi
  python3 -I Tools/extract.py build/page.html
fi

swift build -c release
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/MacTheCat" "$app/Contents/MacOS/"
cp -R Resources/host.js Resources/page "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.mac-the-cat</string>
  <key>CFBundleName</key><string>Mac the Cat</string>
  <key>CFBundleExecutable</key><string>MacTheCat</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
# Without this right JavaScriptCore only interprets, which takes ten times as long: 24 ms a frame instead of 2.
cat > build/jit.entitlements <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>com.apple.security.cs.allow-jit</key><true/></dict></plist>
PLIST
"$app/Contents/MacOS/MacTheCat" --icon build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
codesign --force --sign - --entitlements build/jit.entitlements "$app"
echo "Built $app"
