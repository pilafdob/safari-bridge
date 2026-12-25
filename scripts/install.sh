#!/bin/zsh
# Puts a finished build in Applications, in place of the copy there, and opens it in the background. Never touches Safari.
# Usage: scripts/install.sh [personal | public]
set -euo pipefail
cd "${0:a:h}/.."; edition=${1:-personal}; name=Cablespan
new="build/$edition.noindex/$name.app"; to="/Applications/$name.app"
codesign --verify --deep --strict "$new"
if [[ -e $to && $(defaults read "$to/Contents/Info" CFBundleIdentifier 2>/dev/null) != org.safaribridge.app ]]; then echo "There is another app called $name in Applications."; exit 1; fi
pids=($(ps -axo pid=,args= | awk '{p=$1} /\/(Safari Bridge|Cablespan)\.app\/Contents\/MacOS\/SafariBridge( |$)/ && !/awk/ {print p}'))
(( $#pids )) && kill $pids; for i in {1..50}; do (( $#pids )) && kill -0 $pids 2>/dev/null || break; sleep 0.1; done
rm -rf "$to"; ditto "$new" "$to"
open -g "$to" --args --background && echo "INSTALLED: $to"
