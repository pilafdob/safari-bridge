#!/bin/zsh
# Builds and signs Cablespan with Command Line Tools only. Needs an Apple Development certificate.
# Usage: scripts/build.sh [public | personal]   The app goes to build/<edition>.noindex/, a folder macOS doesn't search for apps.
#   public    the bridge logo everywhere. The only one that may be published
#   personal  the same, with personal/logo.png in the toolbar and sidebar. That folder is never committed
set -euo pipefail
cd "${0:a:h}/.."
edition=${1:-public}; [[ $edition == (public|personal) ]] || { echo "Usage: scripts/build.sh [public | personal]"; exit 1; }
[[ $edition == public || -f personal/logo.png ]] || { echo "The personal version needs personal/logo.png."; exit 1; }
VERSION=$(sed -n 's/.*current = "\(.*\)".*/\1/p' Sources/BridgeCore/Version.swift); BASE=org.safaribridge; REPO=pilafdob/safari-bridge; T=arm64-apple-macos27.3
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
[[ -n $ID ]] || { echo "No Apple Development certificate found."; exit 1; }
TEAM=$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | awk -F' = ' '/organizationalUnitName/{print $2}')
NAME=Cablespan
tmp=$(mktemp -d); trap 'rm -rf $tmp' EXIT
APP="$tmp/$NAME.app"; AX="$APP/Contents/PlugIns/Extension.appex"; HELPER="$APP/Contents/Helpers/safari-bridge"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$AX/Contents/MacOS" "$AX/Contents/Resources"
core=Sources/BridgeCore; flags=(-swift-version 6 -O -warnings-as-errors -target $T); pids=()
swiftc $flags $core/*.swift Sources/SafariBridgeApp/*.swift Sources/Sidebar/*.swift -module-name SafariBridge -o "$APP/Contents/MacOS/SafariBridge" & pids+=($!)
swiftc $flags $core/{Trust,Wire,Tools,Version}.swift Sources/safari-bridge/main.swift -module-name SafariBridgeHelper -o "$HELPER" & pids+=($!)
swiftc $flags -application-extension -parse-as-library -module-name SafariBridgeExtension $core/{Trust,Wire}.swift Sources/SafariExtension/*.swift \
  -Xlinker -e -Xlinker _NSExtensionMain -o "$AX/Contents/MacOS/Extension" & pids+=($!)
for p in $pids; do wait $p; done
cp Extension/* "$AX/Contents/Resources/"; sed -i '' "s/\"version\": \".*\"/\"version\": \"$VERSION\"/" "$AX/Contents/Resources/manifest.json"
mkdir -p "$APP/Contents/Resources"; cp Sources/SafariBridgeApp/AppIcon.icns "$APP/Contents/Resources/"
if [[ $edition == personal ]]; then mkdir "$APP/Contents/Resources/personal"; cp personal/logo.png "$APP/Contents/Resources/personal/"; cp personal/logo.png "$AX/Contents/Resources/"; fi

plist() { # file, executable, identifier, type, extra
cat > "$1" <<P
<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>$2</string><key>CFBundleIdentifier</key><string>$3</string>
<key>CFBundleName</key><string>$NAME</string><key>CFBundleDisplayName</key><string>$NAME</string>
<key>CFBundlePackageType</key><string>$4</string><key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
<key>CFBundleShortVersionString</key><string>$VERSION</string><key>CFBundleVersion</key><string>$(date +%Y%m%d%H%M%S)</string>
<key>CFBundleSupportedPlatforms</key><array><string>MacOSX</string></array><key>LSMinimumSystemVersion</key><string>27.3</string>$5</dict></plist>
P
plutil -lint -s "$1"; }
plist "$APP/Contents/Info.plist" SafariBridge $BASE.app APPL '<key>LSUIElement</key><true/><key>CFBundleIconFile</key><string>AppIcon</string><key>SafariBridgeRepo</key><string>'$REPO'</string>'
plist "$AX/Contents/Info.plist" Extension $BASE.app.Extension 'XPC!' '<key>NSExtension</key><dict><key>NSExtensionPointIdentifier</key><string>com.apple.Safari.web-extension</string><key>NSExtensionPrincipalClass</key><string>Handler</string></dict>'

ent() { print -r -- "<?xml version=\"1.0\" encoding=\"UTF-8\"?><plist version=\"1.0\"><dict>$2<key>com.apple.security.application-groups</key><array><string>$TEAM.$BASE</string></array></dict></plist>" > $tmp/$1.ent; }
ent plain ""; ent sandbox "<key>com.apple.security.app-sandbox</key><true/>"
sign() { codesign -f -s $ID -o runtime "$@" 2>&1 | grep -v 'replacing existing signature' || true; }
sign -i $BASE.helper --entitlements $tmp/plain.ent "$HELPER"
sign --entitlements $tmp/sandbox.ent "$AX"
sign --entitlements $tmp/plain.ent "$APP"
codesign --verify --deep --strict "$APP"

out=build/$edition.noindex; mkdir -p $out; rm -rf $out/*.app(N); mv "$APP" $out/
echo "BUILD OK: $out/$NAME.app ($VERSION)"
