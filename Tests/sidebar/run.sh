#!/bin/zsh
# Builds and checks the sidebar by itself. Usage: run.sh [live | real | demo [bridge program and arguments]]
#   (nothing)  stand-ins only, a few seconds       live [claude | codex]  also asks the user's real program, both unless you name one. Uses a little of their plan
#   real [claude | codex]  the whole chain in real Safari on the test site, with the built app and helper. Shows the sidebar on screen for about a minute
#   demo       opens the sidebar beside the front Safari window, on the test site with a stand-in bridge unless you name another
set -euo pipefail
here=${0:a:h}; cd "$here/../.."; mkdir -p build
bin=build/sidebar-test; src=(Sources/BridgeCore/{Version,PrivatePath,Tools,Assistant}.swift Sources/Sidebar/*.swift Tests/sidebar/*.swift)
if [[ ! -x $bin || -n $(find $src -newer $bin) ]]; then
  swiftc -swift-version 6 -warnings-as-errors -Onone -target arm64-apple-macos27.3 $src -o $bin
  codesign -f -s - -i org.safaribridge.test.sidebar $bin 2>/dev/null
fi
tmp=$(mktemp -d); pids=(); server=; trap '[[ -n $server ]] && kill $server; rm -rf $tmp' EXIT
site() { mkfifo $tmp/in; node Tests/fixtures/server.mjs < $tmp/in > $tmp/port 2>/dev/null & server=$!; exec 3> $tmp/in; until [[ -s $tmp/port ]]; do sleep 0.05; done; url="http://localhost:$(<$tmp/port)"; }
if [[ ${1:-} == demo ]]; then
  shift; if (( $# )); then $bin demo "$@"; else site; echo "Test site: $url"; $bin demo /usr/bin/python3 -I $here/standin-bridge.py $url; fi
  exit
fi
if [[ ${1:-} == real ]]; then
  site; mkdir -p build/sidebar-pictures; $bin real "/Applications/Cablespan.app/Contents/Helpers/safari-bridge" $url build/sidebar-pictures ${2:-claude}; exit
fi
bad=0
TEST_SECRET=1 ANTHROPIC_API_KEY=test $bin checks $here > $tmp/checks & pids+=($!)
TEST_SECRET=1 OPENAI_API_KEY=test $bin codex $here > $tmp/codex & pids+=($!)
[[ -n ${NO_SKILL:-} ]] || { $bin skill $here > $tmp/skill & pids+=($!); }
mkdir -p build/sidebar-pictures; $bin pictures build/sidebar-pictures Extension/logo.png > $tmp/pictures & pids+=($!)
if [[ ${1:-} == live ]]; then site; for w in ${=2:-claude codex}; do $bin live $here $url $w > $tmp/live-$w & pids+=($!); done; fi
for p in $pids; do wait $p || bad=1; done
cat $tmp/{checks,codex,pictures}; [[ ! -f $tmp/skill ]] || cat $tmp/skill; for f in $tmp/live-*(N); do echo "${f:t}:"; cat $f; done
(( bad )) && { echo "SIDEBAR FAILED"; exit 1; }; echo "SIDEBAR PASSED"
