#!/bin/zsh
# Puts a finished build in Applications, in place of the copy there, and opens it in the background. Never touches Safari.
# Usage: scripts/install.sh
set -euo pipefail
cd "${0:a:h}/.."; name=Cablespan
new="build/public.noindex/$name.app"; to="/Applications/$name.app"
codesign --verify --deep --strict "$new"
newer=$(find Sources Extension plugin .claude-plugin scripts/build.sh -type f ! -name .DS_Store -newer "$new/Contents/Info.plist")
[[ -z $newer ]] || { echo "Run scripts/build.sh first. Changed since the last build:"; echo $newer; exit 1; }
if [[ -e $to && $(defaults read "$to/Contents/Info" CFBundleIdentifier 2>/dev/null) != org.safaribridge.app ]]; then echo "There is another app called $name in Applications."; exit 1; fi
pids=($(ps -axo pid=,args= | awk '{p=$1} /\/(Safari Bridge|Cablespan)\.app\/Contents\/MacOS\/SafariBridge( |$)/ && !/awk/ {print p}'))
(( $#pids )) && kill $pids; for i in {1..50}; do (( $#pids )) && kill -0 $pids 2>/dev/null || break; sleep 0.1; done
rm -rf "$to"; ditto "$new" "$to"
open -g "$to" --args --background && echo "INSTALLED: $to"
