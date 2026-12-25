#!/bin/zsh
# Builds the spike with Command Line Tools only (no Xcode).
set -euo pipefail
cd "${0:a:h}"
TEAM=$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | awk -F' = ' '/organizationalUnitName/{print $2}')
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
BID=org.safaribridge.spike; GROUP=$TEAM.safaribridge.spike
APP="build/Safari Bridge Spike.app"; AX="$APP/Contents/PlugIns/Extension.appex"
rm -rf build; mkdir -p "$APP/Contents/MacOS" "$AX/Contents/MacOS" "$AX/Contents/Resources"
T=arm64-apple-macos27.3
swiftc -O -target $T main.swift Helper.swift -o "$APP/Contents/MacOS/SafariBridgeSpike"
swiftc -O -target $T -application-extension -parse-as-library -module-name SpikeExt Handler.swift -Xlinker -e -Xlinker _NSExtensionMain -o "$AX/Contents/MacOS/Extension"
cp ext/* "$AX/Contents/Resources/"
plist(){ # file exe id type extra
cat > "$1" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>$2</string><key>CFBundleIdentifier</key><string>$3</string>
<key>CFBundleName</key><string>Safari Bridge Spike</string><key>CFBundleDisplayName</key><string>Safari Bridge Spike</string>
<key>CFBundlePackageType</key><string>$4</string><key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleShortVersionString</key><string>0.0.4</string><key>CFBundleVersion</key><string>1</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array><key>LSMinimumSystemVersion</key><string>27.3</string>
<key>BridgeGroup</key><string>$GROUP</string>$5</dict></plist>
P
plutil -lint -s "$1"; }
plist "$APP/Contents/Info.plist" SafariBridgeSpike $BID APPL '<key>LSUIElement</key><true/>'
plist "$AX/Contents/Info.plist" Extension $BID.Extension 'XPC!' '<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.Safari.web-extension</string><key>NSExtensionPrincipalClass</key><string>Handler</string></dict>'
ent(){ print -r -- "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>$2<key>com.apple.security.application-groups</key><array><string>$GROUP</string></array></dict></plist>" > $1; }
ent build/app.ent ""; ent build/ext.ent "<key>com.apple.security.app-sandbox</key><true/>"
codesign -f -s $ID -o runtime --entitlements build/ext.ent "$AX"
codesign -f -s $ID -o runtime --entitlements build/app.ent "$APP"
codesign --verify --deep --strict "$APP" && echo "BUILD OK"
