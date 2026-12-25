#!/bin/zsh
# Checks what the updater installs and what it refuses, on copies in a temporary folder. Uses no network and never touches Applications.
set -uo pipefail
cd "${0:a:h}/.."; public="build/public.noindex/Cablespan.app"; X=Contents/PlugIns/Extension.appex/Contents/Resources
new=$(find Sources/{BridgeCore,SafariBridgeApp,SafariExtension,Sidebar,safari-bridge} Extension scripts/build.sh -newer "$public/Contents/Info.plist" 2>/dev/null | head -1)
[[ -d $public && -z $new ]] || scripts/build.sh > /dev/null || exit 1
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}'); src=(Sources/BridgeCore/{Trust,Version,Updater}.swift Tests/updater/main.swift)
[[ -x build/updater-test && -z $(find $src -newer build/updater-test) ]] || { swiftc -swift-version 6 -Onone -target arm64-apple-macos27.3 $src -o build/updater-test && codesign -f -s $ID -i org.safaribridge.test.updater build/updater-test 2>/dev/null; } || exit 1
d=$(mktemp -d); trap 'rm -rf $d' EXIT; bad=0
check() { if [[ "$2" == ${~3} ]]; then echo "  ok $1"; else echo "  FAILED $1 -> $2"; bad=1; fi; }
keep=(-f --preserve-metadata=identifier,entitlements,flags)
# make <name> <version> <signing identity> [identifier]: a download with that version
make() { mkdir $d/$1; ditto "$public" "$d/$1/Cablespan.app"; local p="$d/$1/Cablespan.app"; plutil -replace CFBundleShortVersionString -string $2 "$p/Contents/Info.plist"
  if [[ -n ${4:-} ]]; then codesign -f -s $3 -i $4 "$p" 2>/dev/null; else codesign $keep -s $3 "$p" 2>/dev/null; fi; }
pack() { ditto -c -k --keepParent "$d/$1/Cablespan.app" $d/$1.zip; }
installed() { rm -rf $d/apps; mkdir $d/apps; ditto "$public" "$d/apps/Cablespan.app"; }
version() { defaults read "$d/apps/Cablespan.app/Contents/Info" CFBundleShortVersionString; }
try() { build/updater-test "$d/apps/Cablespan.app" $d/$1.zip $2 2>&1 | tail -1; }

make good 9.0.0 $ID; pack good; make fake 9.0.0 -; pack fake; make other 9.0.0 $ID org.safaribridge.helper; pack other
ditto "$d/good" $d/changed; echo "// added" >> "$d/changed/Cablespan.app/$X/background.js"; pack changed
ditto "$d/good" $d/extra; echo x > "$d/extra/Cablespan.app/Contents/Helpers/more"; pack extra
mkdir $d/link; ln -s "$d/good/Cablespan.app" "$d/link/Cablespan.app"; (cd $d/link; zip -qy ../link.zip "Cablespan.app"); echo "not a zip" > $d/junk.zip

installed
for c in "fake:signed by nobody" "other:another program of ours" "changed:a changed file" "extra:an added file" "link:a link instead of an app" "junk:a broken download"; do
  check "refuses ${c#*:}" "$(try ${c%%:*} v9.0.0)" "not installed*"; done
check "refuses a version under another name" "$(try good v9.1.0)" "not installed*claims to be*"
check "refuses an older version" "$(try good v0.0.9)" "not installed*current*"
check "a refusal changes nothing" "$(version) $(codesign --verify --deep --strict "$d/apps/Cablespan.app" 2>&1)" "$(defaults read "$PWD/$public/Contents/Info" CFBundleShortVersionString) "
check "installs a newer version" "$(try good v9.0.0) $(version)" "installed 9.0.0"

# The installed update is whole and keeps its rights.
app="$d/apps/Cablespan.app"
check "and it's signed properly" "$(codesign --verify --deep --strict "$app" 2>&1)" ""
ent() { codesign -d --entitlements - --xml "$1" 2>/dev/null; codesign -dv "$1" 2>&1 | grep -o "flags=.*runtime\|^Identifier.*"; }
for p in "" /Contents/PlugIns/Extension.appex /Contents/Helpers/safari-bridge; do check "with the same rights${p:+ (${p:t})}" "$([[ -n "$(ent "$app$p")" && "$(ent "$app$p")" == "$(ent "$public$p")" ]] && echo same)" same; done
# A session of Claude that was open before the update goes on with the new helper.
cp "$public/Contents/Helpers/safari-bridge" $d/helper
check "an open session moves to the new helper" "$(python3 -I - $d <<'P'
import json, os, subprocess, sys
d = sys.argv[1]; h = subprocess.Popen([d + "/helper"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True)
def ask(i): h.stdin.write(json.dumps({"jsonrpc": "2.0", "id": i, "method": "ping"}) + "\n"); h.stdin.flush(); return h.stdout.readline().strip()
old = ask(1)
open(d + "/next", "w").write('#!/bin/sh\nwhile read -r l; do echo "new $l"; done\n'); os.chmod(d + "/next", 0o755); os.replace(d + "/next", d + "/helper")
new = ask(2) + ask(3); h.stdin.close(); print("result" in old, new.count("new {"), '"id": 3' in new, h.wait(5))
P
)" "True 2 True 0"
(( bad )) && { echo "FAIL update"; exit 1; }; echo "PASS update"
