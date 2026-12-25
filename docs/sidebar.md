# Sidebar

A Claude chat docked beside Safari, modelled on the Claude in Chrome side panel. It's in `Sources/Sidebar/`, is built into Safari Bridge.app, and opens with the toolbar button. [How it's connected](#how-its-connected) is below.

```
sidebar (window of Safari Bridge.app) ── stdio ── claude (the user's own) ── stdio ── safari-bridge ── socket ── app ── Safari
```

The sidebar never calls a Safari tool itself. Claude Code calls the normal helper, so the policy, approvals, Stop, tab list and activity log apply as they do to any other Claude client. The sidebar can only refuse more.

## Decisions

### What answers: the user's Claude Code

Confirmed by the user on 2026-12-25: no sign-in of our own, the installed Claude Code CLI is the back end. Tested with 2.1.358.

- We start the installed program unchanged, after checking Anthropic's signature on it (team `Q6L2SF6YDW`, about 1 s). We never read or store its sign-in.
- It gets no built-in tools, no user settings, plugins, hooks, memory or `CLAUDE.md`, and one MCP server: ours. If it still reports another tool, the sidebar closes it.
- Its environment is built from scratch, so an `ANTHROPIC_API_KEY` in the user's shell can't change who pays.
- Every tool call is put to the sidebar first (`--permission-prompt-tool stdio`).
- `--bare` can't be used: it ignores a subscription sign-in and needs an API key.

**Open before a public release.** Anthropic's [legal page](https://code.claude.com/docs/en/legal-and-compliance) (read 2026-12-25) points both ways. A user may sign in to the unmodified Claude Code with their own plan. But developers of products "should use API key authentication" and may not route requests through users' plans on their behalf. It names their sales team for questions. A personal build is the user running their own Claude Code. Ask Anthropic before publishing the sidebar.

### Where it lives: a window of the app

| Option | Result |
|---|---|
| **Window of the app, docked to Safari** | Chosen. Websites can't see, cover or click it. Needs no new permission: window numbers and positions are readable without one, and titles are never read. The user can type in it while Safari stays in front |
| Drawn inside the page | Rejected. Needs `web_accessible_resources`, which `scripts/check.sh` forbids, or puts the chat where the website can reach it. Also gone on every navigation |
| Extension page | Rejected. A tab can't sit beside another tab, a popup closes at the first click elsewhere, and answers would have to be polled from the app |

It never uses Accessibility, so it works without System & App Protection Override. It reads window positions from the macOS window list, and only the extension can resize a Safari window (`setWidth`).

It follows its Safari window, and hides when that window is minimised or on another desktop. With no room beside Safari it asks the extension to narrow the window (`setWidth`), gives the width back on closing, and covers the window's right edge if that doesn't work.

## Behaviour compared with Chrome

Reference: Claude in Chrome 1.0.124 from the Chrome Web Store, publisher Anthropic, extension ID checked against the package. It was unpacked outside the project and never run. It's proprietary, so it was read for behaviour, colours and sizes only. No code, fonts, icons, prompts, keys or endpoints were copied, and this isn't a port.

| | Chrome | Here |
|---|---|---|
| Chat | Answers stream in, New chat, "Reply to Claude" | Same |
| Steps | Folded list with the newest step, screenshots inside | Same |
| Modes | Ask before acting, Act without asking | Same names. Ask covers every click, key, field, address and page code. Looking, scrolling and resizing Claude's own window need no question. For uploads the app asks in its own window every time, so the sidebar doesn't ask twice |
| Approval | Allow once, Allow for this chat, Deny | Same. Buttons wake after 0.7 s. Shows the action, and separately what the page calls the element |
| Stop | Button | Button, Esc or ⌘. From that moment every call is refused |
| Model | Menu by the message box | Same, listed by Claude Code. The choice is remembered |
| Look | Serif answers, clay accent, floating message box | Same layout and colours, with macOS fonts (New York, SF) |
| Toggle | Toolbar button, ⌘E | Toolbar button. In another Safari window it moves the sidebar there. Safari uses ⌘E for Find, so a key would have to be another one |
| Not built | Plans, saved chats, attachments, dictation, shortcuts and skills, recording, scheduled tasks, notifications | |

Return sends, Shift-Return starts a new line, ⌘N starts a new chat, ⌘W closes. Closing the sidebar stops Claude and keeps the chat until New chat or quitting.

Links in answers show their real address before opening. Pictures in answers are never loaded, because a page could use their address to leak data.

## What Claude Code writes to disk

| | Default | In the sidebar |
|---|---|---|
| Chat transcripts, `~/.claude/projects/` | Saved for 30 days | Off: `--no-session-persistence` and `CLAUDE_CODE_SKIP_PROMPT_HISTORY` |
| Text results over 50,000 characters | Written to a file there, removed at exit | Avoided: page text is capped at 45,000 characters and `MAX_MCP_OUTPUT_TOKENS` is raised |
| Connection log, `~/Library/Caches/claude-cli-nodejs/` | Kept. Holds tool names and **the text of failed calls** | Removed when the chat's process ends and before the app quits. If the Mac or app dies first, it stays until the next chat starts |
| Usage data, error reports | On | Off, by environment variables |
| `~/.claude.json` | An entry per folder | One entry, for our empty work folder. No chat content |

This covers the sidebar only. Claude Code or Claude Desktop used directly keep their own transcripts, including page text read through Safari Bridge. The user can turn that off for a session with `CLAUDE_CODE_SKIP_PROMPT_HISTORY=1`.

## Testing

| Command | What it does | Time |
|---|---|---|
| `Tests/sidebar/run.sh` | Stand-ins for Claude Code, docking to a window of its own, keys sent to its own panel, and pictures of each state in `build/sidebar-pictures/` | about 12 s |
| `Tests/sidebar/run.sh live` | Also the user's real Claude Code with a stand-in bridge. Uses a little of their plan (Haiku) | about 15 s |
| `Tests/sidebar/run.sh real` | The whole chain in real Safari with the built app and helper, on the test site | under a minute |
| `Tests/sidebar/run.sh demo ["build/Safari Bridge.app/Contents/Helpers/safari-bridge"]` | Opens the sidebar to try by hand. Without the helper it uses the stand-in | |

`scripts/check.sh` runs the first one. `scripts/check-the-checks.sh` removes three of the sidebar's protections and expects these tests to notice.

On 2026-12-25 `real` passed with the sidebar built into the app, but its docking part was skipped because Safari was on another desktop. `real` opens a sidebar of its own, not the app's.

**Confirmed by the user's screenshot (2026-12-25, Safari 27.4):** a click on the real toolbar button opens the sidebar, docked beside the Safari window at the same height.

**Not verified** on screen:

- the gear opening settings
- staying in front of Safari when switching apps
- a real Safari window narrowing to make room, and getting its width back
- the share row with a real tab of the user's
- full-screen Safari, several displays, VoiceOver

## How it's connected

Decided by the user on 2026-12-25: the toolbar button opens the sidebar, as in Chrome, and the sidebar's gear opens settings.

| From | To | How |
|---|---|---|
| Toolbar button | Sidebar | The extension sends the app a `sidebar` message. `BridgeService` passes it on only from Claude's profile, and `AppDelegate.toggleSidebar` creates the sidebar on the first click, then opens, moves or closes it. In any other profile, or when the app isn't running, the button opens settings |
| Gear | Settings page | The app sends the extension `settings`. The tab in front becomes the one settings can share |
| Sidebar, when there's no room | Safari's window | The app sends `room` with the window's position and its new width, and the extension resizes the window that is there. Closing the sidebar gives the width back, unless the user resized the window meanwhile |
| Tab in front | Share row | While the sidebar is open, the extension tells the app that another tab came to the front, and the app asks which site it is (`front`) |
| "Share this tab" | Claude's tabs | `BridgeService.share`. The extension refuses if another tab or site is in front by then |
| Stop in settings | Sidebar | `service.changed` stops the chat, and `isStopped` refuses every call until the user resumes |
| Quitting the app | Claude Code | `applicationWillTerminate` ends it and removes its log |

`settings`, `room`, `front` and `shareFront` come from the user's use of the sidebar. They aren't tools, so Claude can't call them.

**The share row shows the app the site of the tab in front**, never its title or full address. It stays in memory for that row only: Claude isn't told, and it isn't logged. Blocked sites and private windows aren't shown.

There's no keyboard shortcut. One would go in `commands` in `manifest.json`, with a key Safari doesn't use.

The app's own site question still appears in its floating window, also for calls from the sidebar. Showing it inside the sidebar would need the app to know which client a call came from.

The Claude logo comes from `Extension/icon.png` and is drawn in clay. Like the close match to Claude's design, it's fine for a personal build and must be settled before a public release: Anthropic's docs ask that products not look like its own.
