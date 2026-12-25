#!/bin/zsh
# The debugging loop: every check that needs no Safari and no permissions, side by side.
# Usage: scripts/check.sh [test name filter]
set -euo pipefail
cd "${0:a:h}/.."; mkdir -p build
for f in Extension/*.js Tests/fixtures/*.mjs; do node --check $f; done
if grep -n '"content_scripts"\|externally_connectable\|web_accessible' Extension/manifest.json; then echo "FAIL manifest adds page access"; exit 1; fi
v=$(sed -n 's/.*current = "\(.*\)".*/\1/p' Sources/BridgeCore/Version.swift)
grep -q "\"version\": \"$v\"" plugin/.claude-plugin/plugin.json && grep -q "^## $v" CHANGELOG.md || { echo "FAIL the plugin and CHANGELOG.md must have version $v too"; exit 1; }
python3 -I -c 'import html,re,sys
a=re.search(r"```text\n(.*?)\n```", open("README.md").read(), re.S)[1]; b=html.unescape(re.search(r"class=\"code prompt\".*?<code>(.*?)</code>", open("site/index.html").read(), re.S)[1])
sys.exit(a != b and "FAIL the install prompt differs between README.md and site/index.html")'
src=(Sources/BridgeCore/*.swift Tests/harness/*.swift)
if [[ ! -x build/harness || -n $(find $src -newer build/harness) ]]; then
  swiftc -swift-version 6 -Onone -target arm64-apple-macos27.3 $src -o build/harness
fi
[[ $# -gt 0 ]] && exec build/harness "$PWD" "$@"
# Six separate test browsers, each with its own test site.
out=$(mktemp -d); trap 'rm -rf $out' EXIT; pids=(); bad=0
for i in {0..5}; do build/harness "$PWD" $i/6 > $out/$i & pids+=($!); done
swift test > $out/swift 2>&1 & pids+=($!)
Tests/sidebar/run.sh > $out/sidebar 2>&1 & pids+=($!)
if security find-identity -v -p codesigning | grep -q "Apple Development"; then Tests/connection.sh > $out/connection & pids+=($!); signed=1
else echo "SKIPPED connection and update checks: no Apple Development certificate"; fi
for p in $pids; do wait $p || bad=1; done
# After the rest: it builds the app, and the test browsers miss their timing on a busy Mac.
if [[ -n ${signed:-} ]]; then Tests/update.sh > $out/update 2>&1 || bad=1; fi
cat $out/<0-5> $out/sidebar $out/connection(N) $out/update(N); grep -v " started\.$" $out/swift | tail -n ${${bad/0/2}/1/40}
(( bad )) && { echo "CHECK FAILED"; exit 1; }
echo "CHECK PASSED"
