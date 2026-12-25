#!/bin/zsh
# Packs the public version for GitHub. Usage: scripts/release.sh [--publish]
# Without --publish it only makes and checks build/release/Cablespan.zip. With it, it also creates the GitHub release.
set -euo pipefail
cd "${0:a:h}/.."; scripts/build.sh
app="build/public.noindex/Cablespan.app"; v=$(defaults read "$PWD/$app/Contents/Info" CFBundleShortVersionString)
cmp -s Extension/logo.png "$app/Contents/PlugIns/Extension.appex/Contents/Resources/logo.png" || { echo "The build holds another logo."; exit 1; }
mkdir -p build/release; rm -f build/release/Cablespan.zip; ditto -c -k --keepParent "$app" build/release/Cablespan.zip
echo "PACKED: build/release/Cablespan.zip ($v)"
[[ ${1:-} == --publish ]] || exit 0
[[ -z $(git status --porcelain) ]] || { echo "Commit your changes first."; exit 1; }
git fetch -q; [[ $(git rev-parse HEAD) == $(git rev-parse '@{u}') ]] || { echo "Push your commits first."; exit 1; }
awk -v v="$v" '/^## /{on = index($0, "## " v) == 1; next} on' CHANGELOG.md > build/release/notes.md; [[ -s build/release/notes.md ]] || { echo "CHANGELOG.md says nothing about $v."; exit 1; }
gh release create "v$v" build/release/Cablespan.zip --target "$(git rev-parse HEAD)" --title "Cablespan $v" --notes-file build/release/notes.md
