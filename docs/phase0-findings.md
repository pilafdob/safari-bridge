# Phase 0 findings

Tested 2026-12-25 on macOS 27.4 beta (26D5036l), Safari 27.4. Test code: `spikes/phase0`.

| Question | Result | Evidence |
|---|---|---|
| Build and sign without Xcode | Works | `swiftc` + `codesign` with Command Line Tools; `codesign --verify --deep --strict` passes; Safari lists and runs the extension |
| Wake the extension with `dispatchMessage` | Works | It starts from a cold state. Round trips are about 80-150 ms for simple commands |
| Read a page on demand | Works | `scripting.executeScript` on example.com, with no always-on content script |
| Screenshot a covered window | Works | `tabs.captureVisibleTab` returned the correct page while an opaque window covered every screen. No Screen Recording permission used |
| Survive a Safari restart | **Not tested** | Needs Safari to be quit |
| Tab group through Shortcuts | **Blocked, not disproved** | Two hand-written shortcut files were refused on import: "contains features not supported on this device". The Safari action itself has not run yet |

## Rules for the real design

1. **Window IDs change when the extension reloads**, and launching the containing app reloads it. Never save an allowed-tab list by ID. Clear it on every reload.
2. **One extension copy runs per Safari profile** (three here), and `dispatchMessage` reaches all of them. Every command needs a target profile.
3. **Late commands still run.** After a timeout, two attempts both executed. Commands need unique IDs, run-once handling and an expiry time.
4. **Keep one long-running app process.** Short-lived processes reload the extension on every launch, and commands get lost.
5. **The first connection can be slow.** One run took about 12 s, later runs under 1 s. Wait for the "started" message before sending.
6. `windows.create({focused: false})` still made the new window Safari's focused window.
7. macOS blocks other processes from reading the app group folder, so the helper must go through the app.

## Shortcut import attempts

- `shortcuts sign` accepts a file that Shortcuts later refuses to import, so signing proves nothing about validity.
- Tried action IDs `com.apple.Safari.CreateNewTabGroup` and `com.apple.mobilesafari.CreateNewTabGroup`, with the matching `AppIntentDescriptor`. Both were refused. Apple's bundled samples use iOS app names (`com.apple.mobilenotes`), so the second is the better lead.
- Dropped in favour of the menu bar helper below.

## Tab group through the menu bar helper (user's idea, 2026-12-25)

The app presses Safari's own File > New Empty Tab Group through macOS Accessibility. No shortcut needed, but the user must let it control Safari.

- The user clicks the extension's toolbar button, which also picks the Safari profile.
- The helper opens a window whose title holds a one-time code, and presses the command only if that window is in front.
- Verified so far: it builds, runs in the menu bar, connects to all three profiles and opens no TCP port. **The tab-group step has not run yet.**
- The command is found by its English title. Other languages need its Accessibility identifier, which the helper logs on first use.

## Permission to control Safari (macOS 27.3 and later)

Sources: Apple's macOS 27.3 release notes (192585326), support article 149699, and `AXUIElement.h` in the 27.3 SDK.

- The setting is now **System & App Protection Override**, and it can be limited to chosen apps, each set to Ask First or At Any Time. "Accessibility" is now meant for assistive technology.
- Ask for `com.apple.Safari` only, using `kAXTrustedCheckOptionTargetBundleIdentifier`. Never ask for all apps, and warn if the user granted that.
- Do not use `AXIsProcessTrusted()`: it is true once any one app is allowed. Do not cache the answer, and handle `kAXErrorAPIDisabled`.
- Safari-only access still technically reaches every Safari window, including other profiles. The app must never pass anything it reads this way to Claude, and must stay optional: without it, use a plain Claude window.
- Developers report that sending real key and mouse events may not work with chosen apps only. That affects the optional native input in Phase 3; pressing controls through Accessibility is the route to test first.

**Why access stayed off after three tries** (system log, 2026-12-25): the request reached macOS each time. No app had any per-app access recorded, and by the third try macOS logged `recentlyDenied` and showed nothing. A developer reports the same on Apple's forum: on 27.3 the targeted request shows no alert until the user has added the app by hand. That fits, but adding it by hand is **not tested here**.

Steps to give the user:

1. System Settings > Privacy & Security > **System & App Protection Override**.
2. Click **+** and pick the app.
3. Click **Choose Apps**, never **Bypass System Protections**, and choose only **Safari**.
4. Set the menu next to Safari to **At Any Time** (or **Ask First**), then try again.

## Phase 1 findings (2026-12-25, same versions)

- **A sandboxed program can use a Unix socket in the app group folder.** Confirmed with the real extension in Safari on 2026-12-25. No network permission needed. A round trip takes 2-3 ms with both signature checks.
- **It can't run a full signature check on the app.** `SecCodeCopyGuestWithAttributes` fails with 100001, because the sandbox can't read the app's files. `SecTaskCreateWithAuditToken` still gives the identifier and entitlements.
- **Replacing an app's files while it runs breaks its signature check**, so the helper refuses it until it's reopened.
- **SwiftUI's `@State` needs a compiler plugin that only Xcode has.** With Command Line Tools, use `ObservableObject`. Swift Testing works.
- **Safari puts the extension to sleep, and `dispatchMessage` then doesn't wake it.** Two commands sent to a sleeping extension were lost without an error. In the test browser the connection ends between 108 and 134 s after the last use, messages from the app don't prevent that, and an alarm both prevents it and wakes the extension again. Fix: a 30 s alarm in Claude's profile only, and the app treats 75 s of silence as asleep.
- **Safari still restarts the extension's script between alarms**, so everything it held in memory is lost. Twice, Claude had lost its tab after 150 s without use. The tab list and run ID now sit in `storage.session`, which is memory only and survives this, but not an extension reload. Confirmed in Safari: a tab still reads after 150 s idle.
- **Without website access, tabs open and load but their address is missing** (`tab.url` is empty). First real run: opening tabs, listing only Claude's tabs and refusing all others passed; everything that needs a page's address failed. The test browser shows the same when access is denied.
- **A tab gets a new ID when it goes from an extension page to a website.** Safari reports the old one as closed, so Claude lost its tab on the first navigation. Claude's tabs therefore start at `about:blank`, and the start page has its own tab. Confirmed in Safari.
- **A tab keeps its ID when it goes from one website to another.** Confirmed in Safari.
- **`browser.dom.openOrClosedShadowRoot` also opens the browser's own hidden parts of fields**, which hold a password's plain text. Only enter elements a website may attach shadow content to.
- **`runtime.getFrameId`, `executeScript` in embedded pages and simulated clicks and keys all work** in Safari on the test site. A sandboxed `srcdoc` page isn't reachable.
- Socket paths are limited to 103 bytes. Ours is 83 for this user, so a user name up to 20 characters longer still fits.

## Not proven

- Whether tab IDs also change on reload. Assume they do.
- That the chosen profile connects after a Safari restart while no window is open in it.
- Control of Safari after adding the app by hand. No longer needed: there is no tab group.

## Phase 2 in a real web app (2026-12-25)

Google Docs, one new test document in the user's account: renaming, typing with punctuation, Bold, Insert > Horizontal line and the Heading 1 style all worked with simulated clicks and keys.

- Docs takes keys through an `about:blank` embedded page. `executeScript` can't enter it, but the parent page's script can, through `contentDocument`, when both are the same site.
- Its `keypress` handler needs the character's code, and `keydown` the key's code. Using one for both turns a full stop into Delete.

## Phase 3 findings (2026-12-25, Safari 27.4)

- **Code can run in a page that forbids `eval`.** `executeScript` turns its function into text and runs that text, so a function whose `toString` returns Claude's code needs no `eval`. Confirmed in the test browser.
- **Safari slows the extension's timers to about 125 ms.** A quick page loads between two ticks, so use `tabs.onUpdated` as well. The test browser doesn't do this.
- **Claude reconnects by itself after Safari restarts**, with the app left running. All of `Tests/safari.py` passed 9 seconds after Safari was reopened.
- `PerformanceResourceTiming.responseStatus` isn't filled in for extensions in WebKit.
- `windows.update` resizes a window, and `Error`s and rejections can be recorded from the page's own world. Confirmed in Safari.
