# Sidebar

A Claude chat docked beside Safari, modelled on the Claude in Chrome side panel. It's in `Sources/Sidebar/`, is built into Cablespan.app, and opens with the toolbar button. [How it's connected](#how-its-connected) is below.

```
sidebar (window of Cablespan.app) ── stdio ── claude (the user's own) ── stdio ── safari-bridge ── socket ── app ── Safari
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

**Decided for the public version.** Anthropic's [legal page](https://code.claude.com/docs/en/legal-and-compliance) (read 2026-12-25) points both ways. A user may sign in to the unmodified Claude Code with their own plan. But developers of products "should use API key authentication" and may not route requests through users' plans on their behalf. It names their sales team for questions. A personal build is the user running their own Claude Code. Anthropic can't be asked, so the README and website recommend an API account (`claude auth login --console`) and nothing advertises the sidebar for paid plans.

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

This covers the sidebar only. Claude Code or Claude Desktop used directly keep their own transcripts, including page text read through Cablespan. The user can turn that off for a session with `CLAUDE_CODE_SKIP_PROMPT_HISTORY=1`.

## Testing

| Command | What it does | Time |
|---|---|---|
| `Tests/sidebar/run.sh` | Stand-ins for Claude Code, docking to a window of its own, keys sent to its own panel, and pictures of each state in `build/sidebar-pictures/` | about 12 s |
| `Tests/sidebar/run.sh live` | Also the user's real Claude Code with a stand-in bridge. Uses a little of their plan (Haiku) | about 15 s |
| `Tests/sidebar/run.sh real` | The whole chain in real Safari with the built app and helper, on the test site | under a minute |
| `Tests/sidebar/run.sh demo ["/Applications/Cablespan.app/Contents/Helpers/safari-bridge"]` | Opens the sidebar to try by hand. Without the helper it uses the stand-in | |

`scripts/check.sh` runs the first one. `scripts/check-the-checks.sh` removes three of the sidebar's protections and expects these tests to notice.

On 2026-12-25 `real` passed with the sidebar built into the app, but its docking part was skipped because Safari was on another desktop. `real` opens a sidebar of its own, not the app's.

**Confirmed by the user's screenshot (2026-12-25, Safari 27.4):** a click on the real toolbar button opens the sidebar, docked beside the Safari window at the same height.

**Confirmed by the user (2026-12-25):** Claude in the sidebar finds the Google Doc they have open.

**Not verified** on screen:

- the gear opening settings
- staying in front of Safari when switching apps
- a real Safari window narrowing to make room, and getting its width back
- the sidebar taking an empty tab the user opened
- full-screen Safari, several displays, VoiceOver

## How it's connected

Decided by the user on 2026-12-25: the toolbar button opens the sidebar, as in Chrome, and the sidebar's gear opens settings.

| From | To | How |
|---|---|---|
| Toolbar button | Sidebar | The extension sends the app a `sidebar` message. `BridgeService` passes it on only from Claude's profile, and `AppDelegate.toggleSidebar` creates the sidebar on the first click, then opens, moves or closes it. In any other profile, or when the app isn't running, the button opens settings |
| Gear | Settings page | The app sends the extension `settings`. The tab in front becomes the one settings can share |
| Sidebar, when there's no room | Safari's window | The app sends `room` with the window's position and its new width, and the extension resizes the window that is there. Closing the sidebar gives the width back, unless the user resized the window meanwhile |
| Claude in the sidebar | The user's open tabs | See [Open tabs](#open-tabs). `Caller.isSidebar` marks its calls, `tabs` lists, `take` gives access to one tab, `drop` ends it |
| Stop in settings | Sidebar | `service.changed` stops the chat, and `isStopped` refuses every call until the user resumes |
| Quitting the app | Claude Code | `applicationWillTerminate` ends it and removes its log |

`settings` and `room` come from the user's use of the sidebar. They aren't tools, so Claude can't call them.

## Open tabs

Decided by the user on 2026-12-25: Claude in the sidebar sees the tabs that are open, without sharing each one, and uses empty tabs instead of opening a window. This changes security invariant 3 in `AGENTS.md` ("other tabs are invisible until the user shares one") **for the sidebar only**. Claude Code and other apps still see only shared tabs and their own.

- **Listed:** title, address without what follows `?` or `#`, and which tab is in front. Only in the chosen profile. Private windows and blocked sites are left out, and a site set to "ask" shows its name only. Listing runs nothing in the pages.
- **Used:** a tab becomes one of Claude's allowed tabs the first time Claude uses it, and only if it's still on the site it was listed with. No extra question is asked for reading. Clicking, typing and opening addresses still ask, unless the user chose "Act without asking".
- **Ends:** when the sidebar closes.
- **Who counts as the sidebar:** a helper that the app itself started, through Claude Code. The app asks macOS who started the caller (`Trust.isStartedByUs`), so another program can't claim it.
- **New tabs:** `tabs_create` uses an empty tab if one is open, the front one first. Otherwise it opens a tab in the window the user is using. Safari reports its start page as `favorites://`, and the tab keeps its ID when it goes to a website (Safari 27.4). A tab without any address may be a page Safari hides, so it's never treated as empty.

**The risk:** a hostile page could try to talk Claude into reading another open tab. The prompt tells Claude to read only what the request is about, and sending anything out needs an address, click or typing, which asks first by default. With "Act without asking" that last protection is gone. Blocking a site hides it from Claude completely.

There's no keyboard shortcut. One would go in `commands` in `manifest.json`, with a key Safari doesn't use.

The app's own site question still appears in its floating window, also for calls from the sidebar. Showing it inside the sidebar would need the app to know which client a call came from.

The look depends on the version (`Theme.isPersonal`). The public one has the bridge logo, a grey accent and the system font. The personal one keeps the Claude logo, clay and serif answers. See [releases.md](releases.md).

**Full screen.** The extension tells the app that Safari is in full screen, because resizing such a window would end full screen. The sidebar then floats over the page at the right and can be dragged by its background. It docks again when full screen ends.
