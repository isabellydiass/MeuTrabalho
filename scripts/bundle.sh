#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
mode="${1:-release}"
destination="${2:-$PWD/dist}"
swift build -c release
binary="$(swift build -c release --show-bin-path)/MeuTrabalho"
name='Meu Trabalho'
identifier='app.meutrabalho.local'
if [[ "$mode" == qa ]]; then
  name='Meu Trabalho QA'
  identifier='app.meutrabalho.local.qa'
fi
app="$destination/$name.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/MeuTrabalho"
cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MeuTrabalho</string>
<key>CFBundleIdentifier</key><string>$identifier</string>
<key>CFBundleName</key><string>$name</string>
<key>CFBundleDisplayName</key><string>$name</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>1.0.1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
swift scripts/icon.swift "$app/Contents/Resources"
codesign --force --sign - "$app"
echo "$app"
