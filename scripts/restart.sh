#!/bin/zsh
# Quits the running Safari Bridge app, if any, and opens the current build in the background. Never touches Safari.
cd "${0:a:h}/.."; main="$PWD/build/Safari Bridge.app/Contents/MacOS/SafariBridge"
pids=($(ps -axo pid=,args= | awk -v m="$main" '{p=$1; sub(/^ *[0-9]+ /,"")} index($0,m)==1 {print p}'))
(( $#pids )) && kill $pids; for i in {1..50}; do kill -0 $pids 2>/dev/null || break; sleep 0.1; done
open -g "build/Safari Bridge.app" --args --background && echo "RESTARTED"
