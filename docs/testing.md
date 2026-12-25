# Debugging loop

Edit, run `scripts/check.sh`, read the failures, fix, repeat. It needs no Safari, no permissions and no clicks.

| Command | What it does | Time |
|---|---|---|
| `scripts/check.sh` | Everything below that runs alone: six test browsers, the sidebar, Swift tests and socket checks, side by side | about 35 s, plus a rebuild if Swift changed |
| `scripts/check.sh links` | Only the groups whose name contains "links" | a few seconds |
| `scripts/check-the-checks.sh` | Removes protections in throwaway copies and confirms the checks fail | about 1-2 minutes, because Swift copies are rebuilt |
| `scripts/build.sh` | Builds and signs `build/<version>.noindex/Cablespan.app` | about 10 s |
| `python3 -I Tests/helper.py` | Talks MCP to the real signed helper and app, including an app restart. Doesn't change Safari | a few seconds |
| `python3 -I Tests/safari.py --share` | Everything in the user's real Safari, on the test site only. Needs [setup.md](setup.md) | about a minute |
| `python3 -I Tests/safari.py --idle` | That Claude keeps its tab while Safari stops the idle extension. Run nothing else in Cablespan meanwhile | 3 minutes |
| `python3 -I Tests/safari.py --ask` | Page code and uploads in real Safari. You click Allow Once three times | under a minute |
| `Tests/update.sh` | What the updater installs and refuses, on copies in a temporary folder. Part of `check.sh` | about 15 s |
| `scripts/install.sh` | Puts a build in Applications and opens it. Never touches Safari | a few seconds |

## How it works

- `Tests/harness/Browser.swift` is a small private browser that hosts the real `Extension/` through WebKit's `WKWebExtensionController`. It stores nothing.
- `Tests/harness/Suite.swift` connects it to the real `BridgeService` and holds the checks.
- `Tests/fixtures/server.mjs` is the test site. `127.0.0.1` and `localhost` act as two different sites.
- `Tests/BridgeCoreTests` holds Swift Testing tests for message framing and storage. `Package.swift` exists only for these.
- `Tests/connection.sh` signs small test programs under `org.safaribridge.test` and checks who may use the socket. Never sign a test program with the real identifiers: it would be able to approve things for the user.

Add a check with every change. If the change adds a protection, add its removal to `check-the-checks.sh`.
The number of checks printed varies, because one test tries every tab ID up to the current one.

## What it can't show

Same engine, different app. These need real Safari:

- Safari's own permission prompts, profiles and tab groups
- native messaging through the signed app extension (the harness replaces it)
- the timer waking an extension Safari stopped (`Tests/safari.py --idle`). The harness only checks that the timer is set and that a fresh script finds its tabs again
- surviving a Safari restart
- `dispatchMessage` reaching the extension, and the real extension reaching the socket
- the approval window on screen

Run these with the screen on and unlocked. While it is locked, macOS 27.4 reports new windows at 0.9 of their size, and the docking checks fail.
