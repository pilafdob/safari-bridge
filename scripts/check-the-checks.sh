#!/bin/zsh
# Usage: scripts/check-the-checks.sh [part of a name]
# Proves the checks notice when a protection is removed. Works on throwaway copies, never on the project itself.
set -uo pipefail; only=${1:-}
cd "${0:a:h}/.."; [[ -x build/harness ]] || scripts/check.sh > /dev/null
tmp=$(mktemp -d); trap 'rm -rf $tmp' EXIT; pids=(); n=0
break_it() { # name, test filter, file, exact text, replacement
  [[ $1 == *$only* ]] || return 0
  local d=$tmp/$n; n=$((n+1)); mkdir $d; cp -R Extension Tests $d/
  python3 -I -c 'import sys
p,a,b=sys.argv[1:]; s=open(p).read(); assert s.count(a)==1, "text to break not found once"; open(p,"w").write(s.replace(a,b))' "$d/$3" "$4" "$5" || { echo "BROKEN TEST: $1"; echo 1 > $d/missed; return; }
  ( if build/harness $d "$2" > $d/log 2>&1; then echo "MISSED: $1"; touch $d/missed; else echo "caught: $1"; fi ) & pids+=($!)
}
break_it "extension stops checking tab ownership" "private tabs" Extension/background.js 'if (tabId !== undefined && !allowed.has(tabId)) throw new Error("Claude can'"'"'t use this tab.");' ''
break_it "page may change site before reading" "page moves" Extension/background.js 'if ((/^https?:$/.test(location.protocol) ? location.origin : self.origin) !== origin) return { moved: true };' ''
break_it "a tab may change site between listing and use" "open tabs in the sidebar" Extension/background.js ' || new URL(tab.url).origin !== origin) throw new Error("That tab' ') throw new Error("That tab'
break_it "a page Safari hides counts as an empty tab" "open tabs in the sidebar" Extension/background.js 't.url === "favorites://" && ' '!isPage(t) && '
break_it "closing the sidebar leaves tabs open in the extension" "open tabs in the sidebar" Extension/background.js 'async drop({ id }) { allowed.delete(id); }' 'async drop({ id }) {}'
break_it "a tab may open in the user's window" "several agents" Extension/background.js 'if (claudeWindows.has(windowId)) tab =' 'if (windowId) tab ='
break_it "expired commands still run" "late" Extension/background.js ' || Date.now() > m.expires' ''
break_it "repeated commands run twice" "late" Extension/background.js 'handled.has(m.id) || ' ''
break_it "settings page may share any tab" "settings page" Extension/background.js 'async function fromSettings({ type, url, rule, on, who }) {' 'async function fromSettings({ type, url, rule, on, who, tabId }) { if (tabId) clicked = tabId;'
break_it "Claude's tabs start on an extension page" "read a page" Extension/background.js 'const w = await browser.windows.create({ url: "about:blank" });' 'const w = await browser.windows.create({ url: settingsPage });'
break_it "page code runs in the page's own world" "hostile" Extension/background.js '{ target, func: callPage' '{ target, world: "MAIN", func: callPage'
break_it "the browser's hidden field parts are read" "secret" Extension/page.js 'hosts.has(el.localName) || el.localName.includes("-") ?' 'true ?'
break_it "secret fields can be typed into" "secret" Extension/page.js 'if (key.length === 1 || ["Backspace", "Delete"].includes(key)) refuseSecret(el);' ''
break_it "a shown password counts as plain text" "secret" Extension/page.js 'if (seenAsPassword.has(el)) return true;' ''
break_it "secret fields show in screenshots" "screenshots" Extension/page.js 'if (forbidden(el, frames)) {' 'if (false) {'
break_it "the user's tab is brought to the front" "screenshots" Extension/background.js 'if (!mayActivate) throw' 'if (false) throw'
break_it "a new-tab link opens unchecked by the page" "links" Extension/page.js 'e.preventDefault(); open = a.href;' ''
break_it "tabs are forgotten when the script restarts" "idle" Extension/background.js 'if (open.has(id)) allowed.add(id);' ';'
break_it "no timer wakes the extension" "idle" Extension/background.js 'await browser.alarms.create("awake", { periodInMinutes: 0.5 });' ';'
break_it "code runs wherever the tab is now" "javascript" Extension/background.js 'if (location.origin !== origin) return { moved: true };
      try' 'try'
break_it "addresses keep their logins" "network" Extension/page.js 'if (loginWords.test(k) || u.searchParams.get(k).length > 60)' 'if (false)'
break_it "a covered page draws nothing" "dialogs" Extension/background.js 'if (document.hidden) waiting.set' 'if (false) waiting.set'
break_it "a picture is taken while a dialog fades in" "dialogs" Extension/page.js 'if (document.hidden) for (const a of moving)' 'if (false) for (const a of moving)'
break_it "an old ref still works" "form" Extension/page.js 'Number(inDoc) === doc ?' 'true ?'
for p in $pids; do wait $p; done; pids=()

# These change Swift code, so each copy is built first.
break_swift() { # name, how to test it (harness filter, or "connection"), file, exact text, replacement
  [[ $1 == *$only* ]] || return 0
  local d=$tmp/$n; n=$((n+1)); mkdir -p $d/build; cp -R Extension Tests Sources $d/
  python3 -I -c 'import sys
p,a,b=sys.argv[1:]; s=open(p).read(); assert s.count(a)==1, "text to break not found once"; open(p,"w").write(s.replace(a,b))' "$d/$3" "$4" "$5" || { echo "BROKEN TEST: $1"; touch $d/missed; return; }
  ( cd $d
    if [[ $2 == connection ]]; then Tests/connection.sh > log 2>&1; r=$?; grep -q "FAILED" log || { [[ $r == 0 ]] || r=broken; }
    else swiftc -swift-version 6 -Onone -target arm64-apple-macos27.3 Sources/BridgeCore/*.swift Tests/harness/*.swift -o build/harness > log 2>&1 && { build/harness $d "$2" >> log 2>&1; r=$?; } || r=broken; fi
    case $r in 0) echo "MISSED: $1"; touch missed;; broken) echo "BROKEN TEST: $1"; touch missed;; *) echo "caught: $1";; esac ) & pids+=($!)
}
B=Sources/BridgeCore/BridgeService.swift
break_swift "other clients see the sidebar's tabs" "open tabs in the sidebar" $B '!$0.value.sidebarOnly && (' '('
break_swift "sessions see each other's tabs" "several agents" $B '($0.value.shared || !isTaken($0.value))' 'true'
break_swift "a subagent's link opens in another window" "several agents" Sources/BridgeCore/PageTools.swift 'openTab(beside: id)' 'openTab()'
break_swift "two sessions may go on with the same leftover tabs" "several agents" $B '    adopt(n.intValue)' ''
break_swift "other clients may take the user's tabs" "open tabs in the sidebar" $B 'if Caller.isSidebar, tabs[n.intValue] == nil' 'if tabs[n.intValue] == nil'
break_swift "the sidebar lists blocked sites" "open tabs in the sidebar" $B 'case .deny: continue' 'case .deny: lines.append("\(id): \(site)")'
break_swift "address isn't checked again after a redirect" "blocked" $B 'do { try await authorize(url, "navigate", "open this site", approved: approved) }' 'do { }'
break_swift "stop doesn't close an open question" "questions" $B 'question?.cancel()' ''
break_swift "listing tabs shows sites that need asking" "ask" $B 'on \(site), where the user is asked first\(shared)' '\(title) \(url.absoluteString) asked first'
break_swift "the sidebar shows more of sites that need asking" "open tabs in the sidebar" $B 'on \(site), where the user is asked first\(note)' '\(url.absoluteString) asked first'
break_swift "old profile keeps its tabs" "switching" $B '    run = new
    tabs = [:]' '    run = new'
W=Sources/BridgeCore/WindowTools.swift
break_swift "other clients can look in attached folders" "uploads" Sources/BridgeCore/DeveloperTools.swift 'guard Caller.isSidebar else' 'guard true else'
break_swift "other clients can use the sidebar's attachments" "uploads" Sources/BridgeCore/DeveloperTools.swift 'guard Caller.isSidebar, name' 'guard name'
break_swift "other clients see the user's windows" "windows" $W 'guard Caller.isSidebar || (!ids.isEmpty' 'guard true || (!ids.isEmpty'
break_swift "Claude may close the user's window" "windows" $W 'guard !w.tabs.isEmpty, w.tabs.allSatisfy({ tabs[$0]?.shared == false }) else' 'guard true else'
for p in $pids; do wait $p; done; pids=()
break_swift "blocked embedded pages are used" "embedded" Sources/BridgeCore/PageTools.swift 'default: leftOut += 1' 'default: leftOut += 1; allowed["\(n)"] = origin'
break_swift "a click may lead to a blocked site" "links" Sources/BridgeCore/PageTools.swift 'try await stayOnlyIfAllowed(id, url, approved: approved)' ''
break_swift "a new-tab link skips the rules" "links" Sources/BridgeCore/PageTools.swift 'try await authorize(link, "navigate", "open this site", approved: p.site)' 'p.site'
break_swift "waiting may follow a page to a blocked site" "waiting for a page" Sources/BridgeCore/PageTools.swift 'try await stayOnlyIfAllowed(id, now, approved: p.site); ' ''
D=Sources/BridgeCore/DeveloperTools.swift
break_swift "code runs without asking" "javascript" $B '?? true: record' '?? true, .allow: record'
break_swift "code can step outside its function" "javascript" $D 'guard reason.isEmpty else' 'guard true || reason.isEmpty else'
break_swift "always allowing uploads allows code too" "uploads" $B 'case .code: \.scriptSites;' 'case .code: \.uploadSites;'
break_swift "one yes covers all uploads" "uploads" $B 'case .once: record(' 'case .once: if let special { policy.settings[keyPath: special.kind.sites].insert(site) }; record('
for p in $pids; do wait $p; done; pids=()
break_swift "hidden files can be uploaded" "uploads" Sources/BridgeCore/PrivatePath.swift 'if parts.contains(where: { $0.hasPrefix(".") })' 'if false'
break_swift "a file may be swapped after the yes" "uploads" $D 'let now = try check(file.path)' 'let now = file'
break_swift "code may lead to a blocked site" "javascript" $D 'let moved = try await whereabouts(id, from: url, approved: site)' 'let moved = ""'
for p in $pids; do wait $p; done; pids=()
break_swift "any signature with the right name is accepted" connection Sources/BridgeCore/Trust.swift 'anchor apple generic and certificate leaf[subject.OU] = \"\(team)\" and ' ''
break_swift "any program from the team is accepted" connection Sources/BridgeCore/Trust.swift ' and identifier \"\(base).\(role.rawValue)\"' ''
break_swift "helper doesn't check the app" connection Sources/BridgeCore/Wire.swift 'trust.role(of: c.fd) == .app else' 'true else'
# The updater is tested with real signed apps. The build is shared, and only the test program is made anew.
[[ -d build/public.noindex ]] || scripts/build.sh > /dev/null
break_update() { # name, exact text, replacement
  [[ $1 == *$only* ]] || return 0
  local d=$tmp/$n; n=$((n+1)); mkdir -p $d/build; ditto build/public.noindex $d/build/public.noindex; cp -R Extension Tests Sources scripts $d/
  python3 -I -c 'import sys
p,a,b=sys.argv[1:]; s=open(p).read(); assert s.count(a)==1, "text to break not found once"; open(p,"w").write(s.replace(a,b))' "$d/Sources/BridgeCore/Updater.swift" "$2" "$3" || { echo "BROKEN TEST: $1"; touch $d/missed; return; }
  find $d/Sources $d/Extension $d/scripts -exec touch -t 202601010000 {} +
  ( cd $d; if Tests/update.sh > log 2>&1; then echo "MISSED: $1"; touch missed; elif grep -q "FAILED" log; then echo "caught: $1"; else echo "BROKEN TEST: $1"; touch missed; fi ) & pids+=($!)
}
break_update "an update may be signed by anyone" 'SecStaticCodeCheckValidity(code, flags, wanted) == errSecSuccess' 'SecStaticCodeCheckValidity(code, flags, nil) == errSecSuccess'
break_update "an update may be an older version" 'if Version.isNewer(r.version, than: version) {' 'if true {'
break_update "an update may be another version than it says" 'info?["CFBundleShortVersionString"] as? String == version' 'info != nil'
for p in $pids; do wait $p; done; pids=()
# The sidebar has its own test program.
break_sidebar() { # name, file, exact text, replacement
  [[ $1 == *$only* ]] || return 0
  local d=$tmp/$n; n=$((n+1)); mkdir -p $d; cp -R Extension Tests Sources $d/
  python3 -I -c 'import sys
p,a,b=sys.argv[1:]; s=open(p).read(); assert s.count(a)==1, "text to break not found once"; open(p,"w").write(s.replace(a,b))' "$d/Sources/Sidebar/$2" "$3" "$4" || { echo "BROKEN TEST: $1"; touch $d/missed; return; }
  ( cd $d; if NO_SKILL=1 Tests/sidebar/run.sh > log 2>&1; then echo "MISSED: $1"; touch missed; elif grep -q "FAIL" log; then echo "caught: $1"; else echo "BROKEN TEST: $1"; touch missed; fi ) & pids+=($!)
}
break_sidebar "the sidebar allows tools that aren't ours" SidebarModel.swift 'guard Step.name(tool) != nil else' 'guard true else'
break_sidebar "the sidebar allows calls after Stop" SidebarModel.swift 'guard state == .working, !isStopped() else { process?' 'guard true else { process?'
break_sidebar "page text may be long enough to reach the disk" Step.swift 'input["max_chars"] = min(' 'input["max_chars"] = max('
break_sidebar "a file name can start a new line in the prompt" Attachment.swift '.union(.newlines)' ''
break_sidebar "attached files outlive the chat" SidebarModel.swift 'names = [:]; sent = [:];' 'names = [:];'
break_sidebar "attached folders outlive the chat" SidebarModel.swift 'folders = [];' ''
break_sidebar "Claude can read outside an attached folder" AttachedFolder.swift 'first(where: { isInside($0, folders) })' 'first'
break_sidebar "Claude can read hidden files in an attached folder" AttachedFolder.swift 'if let why = PrivatePath.reason(place) { throw Problem(text: "That is' 'if false, let why = PrivatePath.reason(place) { throw Problem(text: "That is'
break_sidebar "the whole home folder can be attached" AttachedFolder.swift '"/System", home]' '"/System", home.map { $0 + "x" }]'
for p in $pids; do wait $p; done; pids=()
break_sidebar "Codex may run its own commands" Codex.swift 'default: foreign(type ?? "")' 'default: break'
break_sidebar "Codex may let someone else approve" Codex.swift '"approvalsReviewer": "user"' '"approvalsReviewer": "auto_review"'
break_sidebar "other servers stay on in Codex" Codex.swift '($0, ["enabled": false])' '($0, ["enabled": true])'
break_sidebar "Codex uses the user's own Codex folder" Codex.swift '["CODEX_HOME": home.path]' '[:]'
break_sidebar "the user's Codex instructions come along" Codex.swift 'for name in ["auth.json",' 'for name in ["AGENTS.md", "auth.json",'
break_sidebar "an ended Codex chat signs the next one out" Codex.swift 'if $0[home] == owner { clear(home) }' '_ = $0; clear(home)'
break_sidebar "the skill check waits for Codex's online catalogue" Skill.swift 'place == .codex ? ["--marketplace", "cablespan"] : []' '[]'
break_sidebar "Codex's answer about who approves isn't read" Codex.swift 'guard r["approvalsReviewer"] as? String == "user", ' 'guard '
break_sidebar "any program may stand in for Codex" AssistantProcess.swift ' and identifier \"\(identifier)\" and certificate leaf[subject.OU] = \"\(team)\"' ''
for p in $pids; do wait $p; done
[[ -z $(find $tmp -name missed) ]] && echo "ALL CAUGHT" || { echo "SOME MISSED"; exit 1; }
