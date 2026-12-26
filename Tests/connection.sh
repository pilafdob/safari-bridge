#!/bin/zsh
# Checks who may use the socket, with test programs signed under a separate test identity. Doesn't touch Safari or the real app.
set -uo pipefail
cd "${0:a:h}/.."
ID=$(security find-identity -v -p codesigning | awk '/Apple Development/{print $2; exit}')
TEAM=$(security find-certificate -c "Apple Development" -p | openssl x509 -noout -subject -nameopt multiline | awk -F' = ' '/organizationalUnitName/{print $2}')
bad=0; check() { if [[ "$2" == ${~3} ]]; then echo "  ok $1"; else echo "  FAILED $1 -> $2"; bad=1; fi; }
src=(Sources/BridgeCore/{Trust,Wire}.swift Tests/peer/main.swift); mkdir -p build
[[ -x build/peer && -z $(find $src -newer build/peer) ]] || swiftc -swift-version 6 -Onone -target arm64-apple-macos27.3 $src -o build/peer || exit 1
d=$(mktemp -d); sock=$d/s; pids=(); trap 'exec 3>&- 4>&- 5>&-; kill $pids 2>/dev/null; rm -rf $d' EXIT
copy() { cp build/peer $d/$1; codesign -f -s $2 -o runtime -i $3 $d/$1 2>/dev/null; }
copy app $ID org.safaribridge.test.app; copy ext $ID org.safaribridge.test.app.Extension; copy helper $ID org.safaribridge.test.helper
copy other $ID org.safaribridge.test.other; copy fake - org.safaribridge.test.helper; copy fakeapp - org.safaribridge.test.app
mkfifo $d/in $d/in2 $d/in3
ready() { for i in {1..50}; do grep -q ready $1 2>/dev/null && return; sleep 0.1; done; echo "  FAILED test app didn't start"; bad=1; }
$d/app $TEAM serve $sock < $d/in > $d/out & pids+=($!); exec 3> $d/in
ready $d/out

check "extension is recognised" "$($d/ext $TEAM call $sock hi)" "app.Extension:hi"
check "helper is recognised, as a different role" "$($d/helper $TEAM call $sock hi)" "helper:hi"
check "same team, unknown program is refused" "$($d/other $TEAM call-unchecked $sock hi)" "refused:*"
check "right name, wrong signature is refused" "$($d/fake $TEAM call-unchecked $sock hi)" "refused:*"
check "the app itself isn't a client" "$($d/app $TEAM call-unchecked $sock hi)" "refused:*"
check "a second app can't take over the socket" "$($d/app $TEAM serve $sock < /dev/null 2>&1)" "*system?48?*"
check "each helper is a session of its own" "$($d/helper $TEAM call $sock session)" "me true false"
check "which ends with its process" "$($d/helper $TEAM call $sock session)" "me true false"
check "the extension isn't a session" "$($d/ext $TEAM call $sock session)" "0 false false"
$d/helper $TEAM hangup $sock wait; sleep 0.4
check "hanging up cancels the request" "$(<$d/out)" "*cancelled*"
check "no network port" "$(lsof -nP -a -p $pids[1] -i 2>/dev/null)" ""
exec 3>&-; wait $pids[1] 2>/dev/null
check "says so when the app is gone" "$($d/helper $TEAM call $sock hi)" "refused: notRunning"
$d/app $TEAM serve $sock < $d/in2 > $d/out2 & pids+=($!); exec 4> $d/in2
ready $d/out2
check "works again after the app restarts" "$($d/helper $TEAM call $sock hi)" "helper:hi"
exec 4>&-; wait $pids[2] 2>/dev/null
$d/fakeapp $TEAM serve $sock < $d/in3 > $d/out3 & pids+=($!); exec 5> $d/in3; ready $d/out3
check "nothing is sent to a wrongly signed app" "$($d/helper $TEAM call $sock hi)" "refused: untrusted"
(( bad )) && { echo "FAIL connection"; exit 1; }; echo "PASS connection"
